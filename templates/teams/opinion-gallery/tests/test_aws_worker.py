import hashlib
import io
import json
import sys
from datetime import datetime, timedelta, timezone
from zoneinfo import ZoneInfo
from pathlib import Path

import pytest
from conftest import NOW, file_fetch

from opinion_gallery import feeds
from opinion_gallery.llm import FakeLLM, LLMError

# The worker is the AWS scheduler's adapter and lives beside it, not in the package.
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scheduling" / "aws"))
import aws_worker  # noqa: E402
from aws_worker import S3State, S3Store, StoreError, cloud_cycle  # noqa: E402


class S3Error(Exception):
    def __init__(self, code):
        self.response = {"Error": {"Code": code}}


class S3:
    def __init__(self):
        self.objects, self.writes = {}, []

    def get_object(self, **kwargs):
        assert kwargs["ExpectedBucketOwner"] == "123456789012"
        if kwargs["Key"] not in self.objects:
            raise S3Error("NoSuchKey")
        body = self.objects[kwargs["Key"]]
        return {"Body": io.BytesIO(body), "ETag": hashlib.sha256(body).hexdigest()}

    def put_object(self, **kwargs):
        assert kwargs["ExpectedBucketOwner"] == "123456789012"
        key, body = kwargs["Key"], kwargs["Body"]
        current = self.objects.get(key)
        if kwargs.get("IfNoneMatch") == "*" and current is not None:
            raise S3Error("PreconditionFailed")
        if "IfMatch" in kwargs and (current is None or hashlib.sha256(current).hexdigest() != kwargs["IfMatch"]):
            raise S3Error("PreconditionFailed")
        self.objects[key] = body
        self.writes.append(key)
        return {"ETag": hashlib.sha256(body).hexdigest()}


@pytest.fixture
def store():
    return S3Store(S3(), "private-pilot", "123456789012")


@pytest.fixture
def private_contract(contract):
    cfg = contract.config
    cfg.provider.kind, cfg.provider.region, cfg.provider.profile = "bedrock", "us-west-2", ""
    cfg.personas.enabled = ["skeptic"]
    cfg.personas.draft_threshold, cfg.personas.editorial_gate = 5, True
    cfg.personas.max_drafts_per_persona = 1
    cfg.output.github.repo, cfg.debate.enabled = "", False
    return contract


def model(fake_replies, *, veto=False):
    fake = FakeLLM({**fake_replies, "qualify": [json.dumps({
        "in_lane": not veto, "material": True, "supported": True,
        "adds_value": True, "reason": "Source fact and professional principle.",
    })]})
    fake.usage = []
    return fake


def test_checkpoint_reopens_and_stale_writer_is_refused(store):
    first, stale = S3State(store), S3State(store)
    first.keys["paid-step"] = {"answer": "saved"}
    first.save()
    assert S3State(store).keys == first.keys
    with pytest.raises(StoreError, match="checkpoint"):
        stale.save()
    first.keys["next"] = "saved"
    first.save()
    assert S3State(store).keys["next"] == "saved"


@pytest.mark.parametrize("raw", [b"truncated", b"[]", b'{"version":99}', b'{"version":1,"seen":{"x":"bad-date"},"keys":{}}'])
def test_bad_cloud_state_never_becomes_a_fresh_empty_cache(store, raw):
    store.client.objects["state.json"] = raw
    with pytest.raises(StoreError):
        S3State(store)


def test_store_permission_error_is_not_treated_as_first_run(store, monkeypatch):
    def denied(**kwargs):
        raise S3Error("AccessDenied")

    monkeypatch.setattr(store.client, "get_object", denied)
    with pytest.raises(StoreError, match="cannot read"):
        S3State(store)


def test_positive_cycle_has_durable_queue_and_zero_call_replay(store, private_contract, fake_replies, monkeypatch):
    from opinion_gallery import delivery

    monkeypatch.setenv("OPINION_GALLERY_GITHUB_REPO", "example/public")
    monkeypatch.setattr(delivery, "subprocess_runner", lambda *args:pytest.fail("cloud delivery must remain private"))
    first_model = model(fake_replies)
    first = cloud_cycle(private_contract, store, request_id="first", now=NOW,
                        fetch=file_fetch, llm_factory=lambda *args:first_model)
    assert first["status"] == "ok" and len(first["drafts"]) == 1
    assert len(first_model.calls) == 3
    assert "state.json" in store.client.objects
    assert first["drafts"][0].startswith("drafts/")
    assert len([k for k in store.client.objects if k.startswith("snapshots/") and k != "snapshots/cycle-status.json"]) == 1
    fresh = FakeLLM({})

    def no_fetch(url):
        pytest.fail("a retry must reuse its saved morning inputs")

    replay = cloud_cycle(private_contract, store, request_id="replay", now=NOW,
                         fetch=no_fetch, llm_factory=lambda *args:fresh)
    assert replay["drafts"] == first["drafts"] and not fresh.calls
    assert replay["stories"] == first["stories"]
    assert json.loads(store.client.objects["runs/2026-11-03/replay.json"])["status"] == "ok"


def test_completed_newer_day_refuses_an_ordinary_older_cycle_before_work(
    store, private_contract, fake_replies,
):
    cloud_cycle(private_contract, store, request_id="newer", now=NOW + timedelta(days=1),
                fetch=file_fetch, llm_factory=lambda *args:model(fake_replies))
    before = dict(store.client.objects)

    def no_work(*args):
        pytest.fail("an older ordinary cycle must stop before feed or model work")

    with pytest.raises(StoreError, match="2026-11-03.*2026-11-04"):
        cloud_cycle(private_contract, store, request_id="older", now=NOW,
                    fetch=no_work, llm_factory=no_work)
    assert store.client.objects == before


def test_manual_older_snapshot_recovery_does_not_lower_the_day_floor(
    store, private_contract, fake_replies,
):
    older = cloud_cycle(private_contract, store, request_id="older", now=NOW,
                        fetch=file_fetch, llm_factory=lambda *args:model(fake_replies))
    cloud_cycle(private_contract, store, request_id="newer", now=NOW + timedelta(days=1),
                fetch=file_fetch, llm_factory=lambda *args:model(fake_replies))

    recovered = cloud_cycle(private_contract, store, request_id="manual-recovery", now=NOW + timedelta(days=1),
                            resume_day=older["day"], llm_factory=lambda *args:model(fake_replies))
    status, _ = store.get_json("snapshots/cycle-status.json")
    assert recovered["status"] == "ok"
    assert status["latest_day"] == "2026-11-04"
    with pytest.raises(StoreError, match="2026-11-03.*2026-11-04"):
        cloud_cycle(private_contract, store, request_id="ordinary-older", now=NOW)


def test_feed_failure_records_latest_day_without_an_unfinished_marker_and_retries(
    store, private_contract, fake_replies,
):
    def feed_failure(url):
        raise OSError("feed unavailable")

    with pytest.raises(RuntimeError, match="feed snapshot incomplete"):
        cloud_cycle(private_contract, store, request_id="feed-failure", now=NOW + timedelta(days=1),
                    fetch=feed_failure, llm_factory=lambda *args:pytest.fail("feed failure must precede model work"))
    status, _ = store.get_json("snapshots/cycle-status.json")
    assert status["latest_day"] == "2026-11-04" and status["unfinished"] == []
    assert "snapshots/2026-11-04.json" not in store.client.objects

    retried = cloud_cycle(private_contract, store, request_id="feed-retry", now=NOW + timedelta(days=1),
                          fetch=file_fetch, llm_factory=lambda *args:model(fake_replies))
    assert retried["status"] == "ok" and retried["day"] == "2026-11-04"


def test_veto_is_a_successful_quiet_cycle(store, private_contract, fake_replies):
    fake = model(fake_replies, veto=True)
    result = cloud_cycle(private_contract, store, request_id="veto", now=NOW,
                         fetch=file_fetch, llm_factory=lambda *args:fake)
    assert result["status"] == "ok" and result["drafts"] == []
    assert result["flags"] > 0 and result["admitted"] == 0
    report = json.loads(store.client.objects["runs/2026-11-03/veto.json"])
    assert report["flags"] == result["flags"] and report["admitted"] == 0
    assert any(t["outcome"] == "declined" and t["flagged"] for t in report["triages"])
    assert len(fake.calls) == 2


def test_failed_draft_upload_recovers_without_repeating_paid_steps(store, private_contract, fake_replies, monkeypatch):
    put = store.client.put_object
    def interrupted(**kwargs):
        if kwargs["Key"].startswith("drafts/"):
            raise OSError("upload interrupted")
        return put(**kwargs)

    monkeypatch.setattr(store.client, "put_object", interrupted)
    with pytest.raises(OSError, match="interrupted"):
        cloud_cycle(private_contract, store, request_id="interrupted", now=NOW,
                    fetch=file_fetch, llm_factory=lambda *args:model(fake_replies))
    monkeypatch.setattr(store.client, "put_object", put)
    resumed = FakeLLM({})
    result = cloud_cycle(private_contract, store, request_id="recovered", now=NOW,
                         llm_factory=lambda *args:resumed)
    assert result["status"] == "ok" and len(result["drafts"]) == 1 and not resumed.calls


def test_a_later_retry_reads_the_saved_stories_and_delivers_the_paid_draft(store, private_contract, fake_replies, monkeypatch):
    # 01:00 and 17:00 on 2026-11-04: by the evening every saved story is older than the 36-hour lookback.
    morning, evening = NOW + timedelta(hours=19), NOW + timedelta(hours=35)
    put = store.client.put_object
    def interrupted(**kwargs):
        if kwargs["Key"].startswith("drafts/"):
            raise OSError("upload interrupted")
        return put(**kwargs)

    monkeypatch.setattr(store.client, "put_object", interrupted)
    paid = model(fake_replies)
    with pytest.raises(OSError, match="interrupted"):
        cloud_cycle(private_contract, store, request_id="interrupted", now=morning,
                    fetch=file_fetch, llm_factory=lambda *args:paid)
    assert len(paid.calls) == 3
    monkeypatch.setattr(store.client, "put_object", put)
    resumed = FakeLLM({})
    resumed.usage = []
    result = cloud_cycle(private_contract, store, request_id="recovered", now=evening,
                         llm_factory=lambda *args:resumed)
    assert not resumed.calls
    assert (result["status"], result["day"], result["stories"], len(result["drafts"])) == ("ok", "2026-11-04", 6, 1)


def test_an_unfinished_snapshot_blocks_a_delayed_prior_day_cycle(store, private_contract, fake_replies):
    midnight = NOW + timedelta(hours=18)
    with pytest.raises(RuntimeError, match="cycle failed"):
        cloud_cycle(private_contract, store, request_id="down", now=midnight + timedelta(minutes=10),
                    fetch=file_fetch, llm_factory=lambda *args:FakeLLM({}))
    with pytest.raises(StoreError, match="unfinished.*2026-11-04"):
        cloud_cycle(private_contract, store, request_id="late", now=midnight - timedelta(minutes=1),
                    fetch=file_fetch, llm_factory=lambda *args:model(fake_replies))
    result = cloud_cycle(private_contract, store, request_id="retry", now=midnight + timedelta(minutes=30),
                         llm_factory=lambda *args:model(fake_replies))
    assert (result["status"], result["day"], len(result["drafts"])) == ("ok", "2026-11-04", 1)


def test_a_same_day_retry_goes_by_the_contracts_day_not_the_utc_date(store, private_contract, fake_replies, monkeypatch):
    # 22:00 and 23:30 on 2026-11-02 in Los Angeles, where it is already 2026-11-03 in UTC.
    private_contract.config.run.timezone = "America/Los_Angeles"
    put = store.client.put_object
    def interrupted(**kwargs):
        if kwargs["Key"].startswith("drafts/"):
            raise OSError("upload interrupted")
        return put(**kwargs)

    monkeypatch.setattr(store.client, "put_object", interrupted)
    with pytest.raises(OSError, match="interrupted"):
        cloud_cycle(private_contract, store, request_id="interrupted", now=NOW,
                    fetch=file_fetch, llm_factory=lambda *args:model(fake_replies))
    monkeypatch.setattr(store.client, "put_object", put)
    resumed = FakeLLM({})
    resumed.usage = []
    result = cloud_cycle(private_contract, store, request_id="recovered", now=NOW + timedelta(minutes=90),
                         llm_factory=lambda *args:resumed)
    assert not resumed.calls
    assert (result["status"], result["day"], result["stories"], len(result["drafts"])) == ("ok", "2026-11-02", 6, 1)


def test_the_snapshot_and_the_cycle_keep_to_the_story_cap(store, private_contract, fake_replies):
    private_contract.config.feed.max_stories = 2
    result = cloud_cycle(private_contract, store, request_id="capped", now=NOW,
                         fetch=file_fetch, llm_factory=lambda *args:model(fake_replies))
    saved = json.loads(store.client.objects["snapshots/2026-11-03.json"])["stories"]
    assert (result["status"], result["stories"], len(saved)) == ("ok", 2, 2)


def test_next_day_remembers_stories_seen_yesterday(store, private_contract, fake_replies):
    cloud_cycle(private_contract, store, request_id="first-day", now=NOW,
                fetch=file_fetch, llm_factory=lambda *args:model(fake_replies))
    fresh = FakeLLM({})
    next_day = cloud_cycle(private_contract, store, request_id="next-day", now=NOW+timedelta(days=1),
                           fetch=file_fetch, llm_factory=lambda *args:fresh)
    assert next_day["status"] == "ok" and next_day["stories"] == 0 and not fresh.calls


def test_partial_model_failure_resumes_completed_steps(store, private_contract, fake_replies):
    broken = FakeLLM({"triage:skeptic": fake_replies["triage:skeptic"]})
    with pytest.raises(RuntimeError, match="cycle failed"):
        cloud_cycle(private_contract, store, request_id="failed", now=NOW,
                    fetch=file_fetch, llm_factory=lambda *args:broken)
    report = json.loads(store.client.objects["runs/2026-11-03/failed.json"])
    assert report["status"] == "failed" and report["failures"]
    resumed = model(fake_replies)
    result = cloud_cycle(private_contract, store, request_id="resumed", now=NOW,
                         llm_factory=lambda *args:resumed)
    assert result["status"] == "ok" and len(result["drafts"]) == 1
    assert len(resumed.calls) == 2  # the completed triage was checkpointed


def test_a_retry_with_the_same_request_id_records_its_own_report(store, private_contract, fake_replies):
    # Lambda retries a failed asynchronous invocation with the same request id.
    broken = FakeLLM({"triage:skeptic": fake_replies["triage:skeptic"]})
    with pytest.raises(RuntimeError, match="cycle failed"):
        cloud_cycle(private_contract, store, request_id="same", now=NOW,
                    fetch=file_fetch, llm_factory=lambda *args:broken)
    retry = model(fake_replies)
    result = cloud_cycle(private_contract, store, request_id="same", now=NOW,
                         llm_factory=lambda *args:retry)
    assert result["status"] == "ok" and len(result["drafts"]) == 1
    first = json.loads(store.client.objects["runs/2026-11-03/same.json"])
    second = json.loads(store.client.objects["runs/2026-11-03/same-attempt2.json"])
    assert first["status"] == "failed" and second["status"] == "ok"
    assert "runs/2026-11-03/same-attempt2.md" in store.client.objects


def test_a_report_the_store_refuses_is_not_retried_under_another_name(store, monkeypatch):
    def denied(**kwargs):
        raise S3Error("AccessDenied")

    monkeypatch.setattr(store.client, "put_object", denied)
    with pytest.raises(StoreError, match="cannot checkpoint") as refused:
        aws_worker.put_run_report(store, "runs/2026-11-03/x", {"status": "ok"})
    assert not isinstance(refused.value, aws_worker.StoreConflict)


@pytest.mark.parametrize("change", ["threshold", "gate", "delivery", "local_profile"])
def test_private_contract_checks_happen_before_io(store, private_contract, change):
    cfg = private_contract.config
    if change == "threshold":
        cfg.personas.draft_threshold = 4
    elif change == "gate":
        cfg.personas.editorial_gate = False
    elif change == "delivery":
        cfg.output.github.repo = "example/public"
    else:
        cfg.provider.profile = "local-user"
    with pytest.raises(ValueError):
        cloud_cycle(private_contract, store, request_id="bad", now=NOW)
    assert store.client.objects == {}


def test_incomplete_feed_snapshot_starts_no_paid_work(store, private_contract):
    def unavailable(url):
        raise OSError("feed unavailable")

    def no_model(*args):
        pytest.fail("incomplete snapshot must stop before model work")

    with pytest.raises(RuntimeError, match="snapshot incomplete"):
        cloud_cycle(private_contract, store, request_id="bad-feed", now=NOW,
                    fetch=unavailable, llm_factory=no_model)
    status, _ = store.get_json("snapshots/cycle-status.json")
    assert status == {"version": 1, "unfinished": [], "latest_day": "2026-11-03"}
    assert set(store.client.objects) == {"snapshots/cycle-status.json"}


def test_same_day_contract_or_release_change_is_not_silently_reused(store, private_contract, fake_replies):
    cloud_cycle(private_contract, store, request_id="first", now=NOW,
                fetch=file_fetch, llm_factory=lambda *args:model(fake_replies))
    private_contract.shared += "\nNew position."
    with pytest.raises(StoreError, match="different contract or release"):
        cloud_cycle(private_contract, store, request_id="changed", now=NOW)


def test_deadline_stops_before_starting_an_unfinishable_model_request():
    class AlmostExpired:
        def get_remaining_time_in_millis(self):
            return 1000

    fake = FakeLLM({})
    bounded = aws_worker.DeadlineLLM(fake, AlmostExpired(), 120)
    with pytest.raises(LLMError, match="invocation time"):
        bounded.complete("system", "news")
    assert not fake.calls


def test_bad_feed_response_is_an_error_but_valid_empty_rss_is_not():
    source = [type("Source", (), {"url":"https://example.org/feed", "name":"Source"})()]
    stories, errors = feeds.fetch_all(source, fetch=lambda url:b"<html>Maintenance</html>")
    assert not stories and len(errors) == 1
    stories, errors = feeds.fetch_all(source, fetch=lambda url:b'<rss version="2.0"><channel><title>Empty</title></channel></rss>')
    assert not stories and not errors


@pytest.mark.parametrize("event", [
    {"kind":"daily", "force":True},
    {"kind":"daily", "model":"override"},
    {"kind":"unknown"},
    {"kind":"daily", "resume_day":"2026-11-03"},
    {"kind":"probe", "resume_day":"2026-11-03"},
    {"kind":"manual", "resume_day":None},
    {"kind":"manual", "resume_day":"20261103"},
    {"kind":"manual", "resume_day":"2026-11-31"},
    {"kind":"daily", "scheduled_at":"2000-01-01T00:00:00Z"},
])
def test_event_cannot_override_work_or_replay_a_stale_schedule(event):
    with pytest.raises(ValueError):
        aws_worker.handler(event, None)


def test_probe_tests_model_access_without_snapshot_or_queue_writes(private_contract, monkeypatch):
    import boto3

    fake = FakeLLM(lambda system, user:"OK")
    fake.usage = [{"inputTokens":8, "outputTokens":1}]
    monkeypatch.setattr(aws_worker, "load_contract", lambda path:private_contract)
    monkeypatch.setattr(aws_worker, "build_llm", lambda *args:fake)
    monkeypatch.setattr(boto3, "client", lambda *args:pytest.fail("probe must not touch the review store"))
    monkeypatch.setenv("AWS_REGION", "us-west-2")
    monkeypatch.setenv("MODEL_ID", "model")
    result = aws_worker.handler({"kind":"probe"}, None)
    assert result["status"] == "ok" and result["usage"] == fake.usage
    assert len(fake.calls) == 1


class Locks:
    def __init__(self):
        self.item = None

    def put_item(self, **kwargs):
        now = int(kwargs["ExpressionAttributeValues"][":now"]["N"])
        if self.item and int(self.item["expires_at"]["N"]) >= now:
            raise S3Error("ConditionalCheckFailedException")
        self.item = kwargs["Item"]

    def delete_item(self, **kwargs):
        if not self.item or self.item["owner"] != kwargs["ExpressionAttributeValues"][":owner"]:
            raise S3Error("ConditionalCheckFailedException")
        self.item = None


def test_lease_rejects_overlap_and_releases_even_after_a_model_failure(monkeypatch):
    monkeypatch.setattr(aws_worker.time, "time", lambda:1000)
    locks = Locks()
    with pytest.raises(LLMError):
        with aws_worker.DynamoLease(locks, "table", "first", 900000):
            assert locks.item["expires_at"]["N"] == "1960"
            with pytest.raises(StoreError, match="owns the lease"):
                with aws_worker.DynamoLease(locks, "table", "second", 900000):
                    pytest.fail("overlapping worker entered")
            raise LLMError("provider unavailable")
    assert locks.item is None


def test_expired_lease_can_be_reclaimed_and_stale_owner_cannot_release_it(monkeypatch):
    clock = [1000]
    monkeypatch.setattr(aws_worker.time, "time", lambda:clock[0])
    locks = Locks()
    old = aws_worker.DynamoLease(locks, "table", "old", 1000)
    old.__enter__()
    clock[0] = 1062
    new = aws_worker.DynamoLease(locks, "table", "new", 900000)
    new.__enter__()
    with pytest.raises(StoreError, match="release owned"):
        old.__exit__(None, None, None)
    assert locks.item["owner"]["S"] == "new"
    new.__exit__(None, None, None)


@pytest.mark.parametrize("event,resume_day", [
    ({}, None),
    ({"kind": "manual", "resume_day": "2026-11-03"}, "2026-11-03"),
])
def test_normal_lambda_handler_holds_lease_around_the_whole_cycle(private_contract, monkeypatch, event, resume_day):
    import boto3
    from types import SimpleNamespace
    locks = Locks()
    monkeypatch.setattr(aws_worker, "load_contract", lambda path:private_contract)
    monkeypatch.setattr(boto3, "client", lambda service:locks if service == "dynamodb" else object())
    for name, value in {"AWS_REGION":"us-west-2","MODEL_ID":"model","PRIVATE_BUCKET":"bucket",
                        "EXPECTED_ACCOUNT_ID":"123456789012","LEASE_TABLE":"lease","ARTIFACT_SHA256":"release"}.items():
        monkeypatch.setenv(name,value)
    def cycle(*args, **kwargs):
        assert locks.item["owner"]["S"] == "invocation"
        assert kwargs.get("resume_day") == resume_day
        return {"status":"ok","day":"2026-11-20","stories":0,"flags":0,"admitted":0,"drafts":[],"model_responses":0}
    monkeypatch.setattr(aws_worker, "cloud_cycle", cycle)
    result = aws_worker.handler(event, SimpleNamespace(aws_request_id="invocation", get_remaining_time_in_millis=lambda:900000))
    assert result["status"] == "ok" and locks.item is None


@pytest.mark.parametrize("zone", ["UTC", "America/Los_Angeles"])
def test_next_day_stops_before_new_work_when_a_paid_draft_is_undelivered(
    store, private_contract, fake_replies, monkeypatch, zone,
):
    private_contract.config.run.timezone = zone
    before_midnight = datetime(2026, 11, 3, 23, 59, tzinfo=ZoneInfo(zone))
    after_midnight = before_midnight + timedelta(minutes=2)
    put = store.client.put_object

    def interrupted(**kwargs):
        if kwargs["Key"].startswith("drafts/"):
            raise OSError("upload interrupted")
        return put(**kwargs)

    monkeypatch.setattr(store.client, "put_object", interrupted)
    paid = model(fake_replies)
    with pytest.raises(OSError, match="interrupted"):
        cloud_cycle(private_contract, store, request_id="interrupted", now=before_midnight.astimezone(timezone.utc),
                    fetch=file_fetch, llm_factory=lambda *args:paid)
    assert len(paid.calls) == 3
    monkeypatch.setattr(store.client, "put_object", put)

    def no_new_work(*args):
        pytest.fail("an unfinished earlier cycle must stop before new feed or model work")

    with pytest.raises(StoreError, match="unfinished.*2026-11-03"):
        cloud_cycle(private_contract, store, request_id="next-day", now=after_midnight.astimezone(timezone.utc),
                    fetch=no_new_work, llm_factory=no_new_work)
    assert "snapshots/2026-11-04.json" not in store.client.objects


@pytest.mark.parametrize("zone", ["UTC", "America/Los_Angeles"])
def test_explicit_recovery_reuses_paid_work_and_original_day_after_midnight(
    store, private_contract, fake_replies, monkeypatch, zone,
):
    private_contract.config.run.timezone = zone
    original = datetime(2026, 11, 3, 23, 59, tzinfo=ZoneInfo(zone))
    put = store.client.put_object

    def interrupted(**kwargs):
        if kwargs["Key"].startswith("drafts/"):
            raise OSError("upload interrupted")
        return put(**kwargs)

    monkeypatch.setattr(store.client, "put_object", interrupted)
    paid = model(fake_replies)
    with pytest.raises(OSError, match="interrupted"):
        cloud_cycle(private_contract, store, request_id="interrupted", now=original.astimezone(timezone.utc),
                    fetch=file_fetch, llm_factory=lambda *args:paid)
    assert len(paid.calls) == 3
    cached = FakeLLM({})
    with pytest.raises(OSError, match="interrupted"):
        cloud_cycle(private_contract, store, request_id="interrupted-recovery", now=original + timedelta(days=1),
                    resume_day="2026-11-03", llm_factory=lambda *args:cached)
    assert not cached.calls
    monkeypatch.setattr(store.client, "put_object", put)

    def no_fetch(url):
        pytest.fail("manual recovery must use its original snapshot")

    for _ in range(2):
        result = cloud_cycle(private_contract, store, request_id="recover", now=original + timedelta(days=2),
                             resume_day="2026-11-03", fetch=no_fetch, llm_factory=lambda *args:cached)
        assert (result["status"], result["day"], len(result["drafts"])) == ("ok", "2026-11-03", 1)
        assert all(key.startswith("drafts/2026-11-03/") for key in result["drafts"])
        assert not cached.calls
    assert len([k for k in store.client.objects if k.startswith("snapshots/") and k != "snapshots/cycle-status.json"]) == 1
    assert "runs/2026-11-03/recover-attempt2.json" in store.client.objects
    next_day = cloud_cycle(private_contract, store, request_id="next", now=original + timedelta(days=1),
                           fetch=file_fetch, llm_factory=lambda *args:cached)
    assert next_day["status"] == "ok" and not cached.calls


@pytest.mark.parametrize("damage", [
    "missing", "invalid-json", "stories-object", "stories-null", "row-null", "title-number",
    "captured-missing", "captured-naive", "captured-wrong-day", "contract", "release", "ledger-missing",
])
def test_recovery_refuses_unusable_saved_inputs_before_any_model_work(
    store, private_contract, fake_replies, damage,
):
    cloud_cycle(private_contract, store, request_id="first", now=NOW,
                fetch=file_fetch, llm_factory=lambda *args:model(fake_replies))
    key = "snapshots/2026-11-03.json"
    snapshot = json.loads(store.client.objects[key])
    if damage == "missing":
        del store.client.objects[key]
    elif damage == "invalid-json":
        store.client.objects[key] = b"truncated"
    elif damage == "ledger-missing":
        del store.client.objects["state.json"]
    else:
        if damage == "stories-object":
            snapshot["stories"] = {}
        elif damage == "stories-null":
            snapshot["stories"] = None
        elif damage == "row-null":
            snapshot["stories"] = [None]
        elif damage == "title-number":
            snapshot["stories"][0]["title"] = 42
        elif damage == "captured-missing":
            del snapshot["captured_at"]
        elif damage == "captured-naive":
            snapshot["captured_at"] = "2026-11-03T06:00:00"
        elif damage == "captured-wrong-day":
            snapshot["captured_at"] = "2026-11-04T06:00:00+00:00"
        elif damage == "contract":
            private_contract.shared += "Changed position."
        elif damage == "release":
            snapshot["artifact_sha256"] = "old-release"
        store.client.objects[key] = json.dumps(snapshot).encode()

    def no_work(*args):
        pytest.fail("unusable recovery inputs must stop before feed or model work")

    with pytest.raises(StoreError):
        cloud_cycle(private_contract, store, request_id="bad-recovery", now=NOW + timedelta(days=1),
                    resume_day="2026-11-03", fetch=no_work, llm_factory=no_work)


@pytest.mark.parametrize("phase", ["start", "draft", "report-json", "report-md", "complete"])
def test_cycle_status_stays_unfinished_until_all_delivery_is_durable(
    store, private_contract, fake_replies, monkeypatch, phase,
):
    put = store.client.put_object

    def interrupted(**kwargs):
        key = kwargs["Key"]
        fail = (
            (phase == "start" and key == "snapshots/cycle-status.json" and "IfNoneMatch" in kwargs)
            or (
                phase == "complete" and key == "snapshots/cycle-status.json"
                and "IfMatch" in kwargs and not json.loads(kwargs["Body"])["unfinished"]
            )
            or (phase == "draft" and key.startswith("drafts/") and not key.endswith("README.md"))
            or (phase == "report-json" and key.startswith("runs/") and key.endswith(".json"))
            or (phase == "report-md" and key.startswith("runs/") and key.endswith(".md"))
        )
        if fail:
            raise S3Error("AccessDenied")
        return put(**kwargs)

    monkeypatch.setattr(store.client, "put_object", interrupted)
    paid = model(fake_replies)

    def start_model(*args):
        # Even a hard stop in the first model request must leave the day discoverable.
        assert json.loads(store.client.objects["snapshots/cycle-status.json"])["unfinished"] == ["2026-11-03"]
        return paid

    with pytest.raises((StoreError, S3Error)):
        cloud_cycle(private_contract, store, request_id="interrupted", now=NOW,
                    fetch=file_fetch, llm_factory=start_model)
    assert len(paid.calls) == (0 if phase == "start" else 3)
    monkeypatch.setattr(store.client, "put_object", put)
    cached = FakeLLM({})
    if phase == "start":
        assert "snapshots/cycle-status.json" not in store.client.objects
        return
    with pytest.raises(StoreError, match="unfinished.*2026-11-03"):
        cloud_cycle(private_contract, store, request_id="next", now=NOW + timedelta(days=1),
                    fetch=file_fetch, llm_factory=lambda *args:cached)
    result = cloud_cycle(private_contract, store, request_id="recovered", now=NOW + timedelta(days=1),
                         resume_day="2026-11-03", llm_factory=lambda *args:cached)
    assert result["status"] == "ok" and len(result["drafts"]) == 1 and not cached.calls


@pytest.mark.parametrize("quiet", ["veto", "empty"])
def test_quiet_days_complete_and_do_not_block_the_next_day(store, private_contract, fake_replies, quiet):
    fetch = file_fetch if quiet == "veto" else lambda url:b'<rss version="2.0"><channel><title>Empty</title></channel></rss>'
    first = cloud_cycle(private_contract, store, request_id="quiet", now=NOW, fetch=fetch,
                        llm_factory=lambda *args:model(fake_replies, veto=True))
    assert first["status"] == "ok" and not first["drafts"]
    cached = FakeLLM({})
    replay = cloud_cycle(private_contract, store, request_id="recovery", now=NOW + timedelta(days=1),
                         resume_day="2026-11-03", llm_factory=lambda *args:cached)
    next_day = cloud_cycle(private_contract, store, request_id="next", now=NOW + timedelta(days=1),
                           fetch=fetch, llm_factory=lambda *args:cached)
    assert replay["status"] == next_day["status"] == "ok" and not cached.calls


@pytest.mark.parametrize("day", ["", "20261103", "2026-W45-2", "2026-11-31", 20261103])
def test_recovery_requires_an_iso_calendar_day_before_io(store, private_contract, day):
    with pytest.raises(ValueError, match="ISO date"):
        cloud_cycle(private_contract, store, request_id="bad-day", now=NOW, resume_day=day)
    assert not store.client.objects


@pytest.mark.parametrize("raw", [
    b"truncated", b'{"version":2,"unfinished":[]}', b'{"version":1,"unfinished":{}}',
    b'{"version":1,"unfinished":["bad-date"]}', b'{"version":1,"unfinished":[null]}',
    b'{"version":1,"unfinished":[],"latest_day":"bad-date"}',
])
def test_invalid_cycle_status_never_permits_fresh_work(store, private_contract, raw):
    store.client.objects["snapshots/cycle-status.json"] = raw
    with pytest.raises(StoreError, match="snapshots/cycle-status.json"):
        cloud_cycle(private_contract, store, request_id="bad-status", now=NOW)
    assert list(store.client.objects) == ["snapshots/cycle-status.json"]


def test_legacy_empty_cycle_status_has_unknown_history_until_a_day_is_recorded(
    store, private_contract, fake_replies,
):
    store.client.objects["snapshots/cycle-status.json"] = json.dumps({
        "version": 1, "unfinished": [],
    }).encode()
    assert aws_worker.CycleStatus(store).latest_day is None

    result = cloud_cycle(private_contract, store, request_id="new-bookkeeping", now=NOW,
                         fetch=file_fetch, llm_factory=lambda *args:model(fake_replies))
    status, _ = store.get_json("snapshots/cycle-status.json")
    assert result["status"] == "ok" and status["latest_day"] == "2026-11-03"


def test_old_state_without_cycle_status_loads_and_saved_day_can_be_recovered(
    store, private_contract, fake_replies,
):
    first = cloud_cycle(private_contract, store, request_id="old", now=NOW,
                        fetch=file_fetch, llm_factory=lambda *args:model(fake_replies))
    del store.client.objects["snapshots/cycle-status.json"]
    old_state = store.client.objects["state.json"]
    assert set(json.loads(old_state)) == {"version", "seen", "keys"}
    assert S3State(store).keys
    cached = FakeLLM({})
    recovered = cloud_cycle(private_contract, store, request_id="recovered", now=NOW + timedelta(days=1),
                            resume_day="2026-11-03", llm_factory=lambda *args:cached)
    assert recovered["drafts"] == first["drafts"] and not cached.calls
    assert store.client.objects["state.json"] == old_state


def test_stale_cycle_status_writer_cannot_clear_another_unfinished_day(
    store, private_contract, fake_replies, monkeypatch,
):
    put = store.client.put_object

    def competing_status(**kwargs):
        if kwargs["Key"].startswith("runs/") and kwargs["Key"].endswith(".md"):
            saved, etag = store.get_json("snapshots/cycle-status.json")
            saved["unfinished"].append("2026-11-02")
            store.put_json("snapshots/cycle-status.json", saved, etag=etag)
        return put(**kwargs)

    monkeypatch.setattr(store.client, "put_object", competing_status)
    with pytest.raises(aws_worker.StoreConflict, match="cycle-status.json"):
        cloud_cycle(private_contract, store, request_id="stale", now=NOW,
                    fetch=file_fetch, llm_factory=lambda *args:model(fake_replies))
    saved, _ = store.get_json("snapshots/cycle-status.json")
    assert sorted(saved["unfinished"]) == ["2026-11-02", "2026-11-03"]
    with pytest.raises(StoreError, match="unfinished.*2026-11-02"):
        cloud_cycle(private_contract, store, request_id="next", now=NOW + timedelta(days=1))


@pytest.mark.parametrize("zone", ["UTC", "America/Los_Angeles"])
@pytest.mark.parametrize("earlier_kind", ["normal", "manual"])
def test_a_reversed_cycle_cannot_hide_an_unfinished_paid_draft(
    store, private_contract, fake_replies, monkeypatch, zone, earlier_kind,
):
    private_contract.config.run.timezone = zone
    midnight = datetime(2026, 11, 4, tzinfo=ZoneInfo(zone))
    empty = lambda url:b'<rss version="2.0"><channel><title>Empty</title></channel></rss>'
    cloud_cycle(private_contract, store, request_id="earlier", now=midnight - timedelta(minutes=1),
                fetch=empty, llm_factory=lambda *args:FakeLLM({}))
    put = store.client.put_object

    def interrupted(**kwargs):
        result = put(**kwargs)
        if kwargs["Key"] == "state.json" and any(
            key.startswith("draft-") for key in json.loads(kwargs["Body"])["keys"]
        ):
            raise OSError("stopped after paid draft checkpoint")
        return result

    monkeypatch.setattr(store.client, "put_object", interrupted)
    paid = model(fake_replies)
    with pytest.raises(StoreError):
        cloud_cycle(private_contract, store, request_id="paid", now=midnight + timedelta(minutes=10),
                    fetch=file_fetch, llm_factory=lambda *args:paid)
    assert len(paid.calls) == 3
    monkeypatch.setattr(store.client, "put_object", put)
    assert not S3State(store).seen

    def no_work(*args):
        pytest.fail("a reversed day must stop before feed or model work")

    with pytest.raises(StoreError, match="unfinished.*2026-11-04"):
        cloud_cycle(private_contract, store, request_id="reversed", now=midnight - timedelta(minutes=1),
                    resume_day="2026-11-03" if earlier_kind == "manual" else None,
                    fetch=no_work, llm_factory=no_work)
    cached = FakeLLM({})
    result = cloud_cycle(private_contract, store, request_id="recovery", now=midnight + timedelta(minutes=20),
                         resume_day="2026-11-04", llm_factory=lambda *args:cached)
    assert result["status"] == "ok" and len(result["drafts"]) == 1 and not cached.calls


@pytest.mark.parametrize("zone", ["UTC", "America/Los_Angeles"])
@pytest.mark.parametrize("manual", [False, True])
@pytest.mark.parametrize("marked", [False, True])
def test_prior_seen_changes_cannot_silently_complete_a_saved_paid_cycle(
    store, private_contract, fake_replies, monkeypatch, zone, manual, marked,
):
    private_contract.config.run.timezone = zone
    now = datetime(2026, 11, 4, 0, 10, tzinfo=ZoneInfo(zone))
    put = store.client.put_object

    def interrupted(**kwargs):
        result = put(**kwargs)
        if kwargs["Key"] == "state.json" and any(
            key.startswith("draft-") for key in json.loads(kwargs["Body"])["keys"]
        ):
            raise OSError("stopped after paid draft checkpoint")
        return result

    monkeypatch.setattr(store.client, "put_object", interrupted)
    with pytest.raises(StoreError):
        cloud_cycle(private_contract, store, request_id="paid", now=now,
                    fetch=file_fetch, llm_factory=lambda *args:model(fake_replies))
    monkeypatch.setattr(store.client, "put_object", put)
    # A previous worker or operator has since recorded these stories on an earlier day.
    state = S3State(store)
    snapshot, _ = store.get_json("snapshots/2026-11-04.json")
    state.seen.update({row["id"]: "2026-11-03" for row in snapshot["stories"]})
    state.save()
    if not marked:
        # Legacy checkpoints have the paid ledger and snapshot, but no status object.
        del store.client.objects["snapshots/cycle-status.json"]
    before_recovery = dict(store.client.objects)

    def no_model(*args):
        pytest.fail("filtered unfinished inputs must stop before model construction")

    for _ in range(2):
        with pytest.raises(StoreError, match="cycle.*2026-11-04"):
            cloud_cycle(private_contract, store, request_id="recovery", now=now,
                        resume_day="2026-11-04" if manual else None, llm_factory=no_model)
        assert store.client.objects == before_recovery
    assert not any(key.startswith("runs/2026-11-04/") for key in store.client.objects)
    state = S3State(store)
    state.seen = {}
    state.save()
    cached = FakeLLM({})
    for _ in range(2):
        result = cloud_cycle(private_contract, store, request_id="restored", now=now,
                             resume_day="2026-11-04", llm_factory=lambda *args:cached)
        assert result["status"] == "ok" and len(result["drafts"]) == 1 and not cached.calls


@pytest.mark.parametrize("published", [False, 0, [], {}, "", "2026-11-03T00:00:00"])
def test_recovery_refuses_malformed_publication_dates_before_model_construction(
    store, private_contract, fake_replies, published,
):
    cloud_cycle(private_contract, store, request_id="first", now=NOW,
                fetch=file_fetch, llm_factory=lambda *args:model(fake_replies))
    key = "snapshots/2026-11-03.json"
    snapshot, etag = store.get_json(key)
    snapshot["stories"][0]["published"] = published
    store.put_json(key, snapshot, etag=etag)
    state, etag = store.get_json("state.json")
    state["seen"], state["keys"] = {}, {}
    store.put_json("state.json", state, etag=etag)

    def no_model(*args):
        pytest.fail("malformed publication dates must stop before model construction")

    with pytest.raises(StoreError, match="invalid feed snapshot"):
        cloud_cycle(private_contract, store, request_id="bad-date", now=NOW,
                    resume_day="2026-11-03", llm_factory=no_model)


@pytest.mark.parametrize("published", [None, "2026-11-03T00:00:00+00:00", "2026-11-02T16:00:00-08:00"])
def test_recovery_accepts_legacy_null_or_aware_publication_dates(
    store, private_contract, fake_replies, published,
):
    cloud_cycle(private_contract, store, request_id="first", now=NOW,
                fetch=file_fetch, llm_factory=lambda *args:model(fake_replies))
    key = "snapshots/2026-11-03.json"
    snapshot, etag = store.get_json(key)
    snapshot["stories"][0]["published"] = published
    store.put_json(key, snapshot, etag=etag)
    cached = FakeLLM({})
    result = cloud_cycle(private_contract, store, request_id="recovery", now=NOW,
                         resume_day="2026-11-03", llm_factory=lambda *args:cached)
    assert result["status"] == "ok" and len(result["drafts"]) == 1 and not cached.calls
