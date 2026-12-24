import hashlib
import io
import json
import sys
from datetime import timedelta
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
    assert len([k for k in store.client.objects if k.startswith("snapshots/")]) == 1
    fresh = FakeLLM({})

    def no_fetch(url):
        pytest.fail("a retry must reuse its saved morning inputs")

    replay = cloud_cycle(private_contract, store, request_id="replay", now=NOW,
                         fetch=no_fetch, llm_factory=lambda *args:fresh)
    assert replay["drafts"] == first["drafts"] and not fresh.calls
    assert replay["stories"] == first["stories"]
    assert json.loads(store.client.objects["runs/2026-11-03/replay.json"])["status"] == "ok"


def test_veto_is_a_successful_quiet_cycle(store, private_contract, fake_replies):
    fake = model(fake_replies, veto=True)
    result = cloud_cycle(private_contract, store, request_id="veto", now=NOW,
                         fetch=file_fetch, llm_factory=lambda *args:fake)
    assert result["status"] == "ok" and result["drafts"] == []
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


def test_a_saved_story_judged_on_an_earlier_day_is_not_drafted_again(store, private_contract, fake_replies):
    # A day's snapshot is saved by a run that fails; a cycle for the day before then completes.
    midnight = NOW + timedelta(hours=18)  # 00:00 on 2026-11-04
    down = FakeLLM({})
    down.usage = []
    with pytest.raises(RuntimeError, match="cycle failed"):
        cloud_cycle(private_contract, store, request_id="down", now=midnight + timedelta(minutes=10),
                    fetch=file_fetch, llm_factory=lambda *args:down)
    cloud_cycle(private_contract, store, request_id="late", now=midnight - timedelta(minutes=1),
                fetch=file_fetch, llm_factory=lambda *args:model(fake_replies))
    retried = model(fake_replies)
    result = cloud_cycle(private_contract, store, request_id="retry", now=midnight + timedelta(minutes=30),
                         llm_factory=lambda *args:retried)
    assert (result["status"], result["day"], result["stories"]) == ("ok", "2026-11-04", 0) and not retried.calls
    assert len([k for k in store.client.objects if k.startswith("drafts/") and not k.endswith("README.md")]) == 1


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
    assert store.client.objects == {}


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


def test_normal_lambda_handler_holds_lease_around_the_whole_cycle(private_contract, monkeypatch):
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
        return {"status":"ok","day":"2026-11-20","stories":0,"flags":0,"drafts":[],"model_responses":0}
    monkeypatch.setattr(aws_worker, "cloud_cycle", cycle)
    result = aws_worker.handler({}, SimpleNamespace(aws_request_id="invocation", get_remaining_time_in_millis=lambda:900000))
    assert result["status"] == "ok" and locks.item is None
