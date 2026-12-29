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
        self.objects, self.writes, self.page_size = {}, [], 1000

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

    def list_objects_v2(self, **kwargs):
        assert kwargs["ExpectedBucketOwner"] == "123456789012"
        keys = sorted(k for k in self.objects if k.startswith(kwargs["Prefix"]))
        start = int(kwargs.get("ContinuationToken", 0))
        end = start + self.page_size
        page = {"IsTruncated": end < len(keys)}
        if keys[start:end]:  # S3 leaves Contents out of an empty page
            page["Contents"] = [{"Key": k} for k in keys[start:end]]
        if end < len(keys):
            page["NextContinuationToken"] = str(end)
        return page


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


def test_abandoning_newest_unfinished_day_allows_older_manual_recovery_without_lowering_floor(
    store, private_contract, fake_replies, monkeypatch,
):
    leave_unfinished(store, private_contract, fake_replies, monkeypatch)
    store.put_json("snapshots/2026-11-04.json", {
        "version": 1, "captured_at": (NOW + timedelta(days=1)).isoformat(),
        "contract_sha256": aws_worker.contract_digest(private_contract),
        "artifact_sha256": "local", "stories": [],
    }, create=True)
    cycles = aws_worker.CycleStatus(store)
    cycles.start("2026-11-04")

    def no_work(*args):
        pytest.fail("an ordinary reversal must stop before feed or model work")

    with pytest.raises(StoreError, match="unfinished cycle 2026-11-04"):
        cloud_cycle(private_contract, store, request_id="older-ordinary", now=NOW,
                    fetch=no_work, llm_factory=no_work)

    aws_worker.abandon_day(private_contract, store, day="2026-11-04", request_id="give-up")
    with pytest.raises(StoreError, match="2026-11-03.*2026-11-04"):
        cloud_cycle(private_contract, store, request_id="older-ordinary-after-abandon", now=NOW,
                    fetch=no_work, llm_factory=no_work)

    cached = FakeLLM({})
    recovered = cloud_cycle(private_contract, store, request_id="older-manual", now=NOW + timedelta(days=1),
                            resume_day="2026-11-03", llm_factory=lambda *args:cached)
    status, _ = store.get_json("snapshots/cycle-status.json")

    assert recovered["status"] == "ok" and recovered["day"] == "2026-11-03"
    assert not cached.calls
    assert status["latest_day"] == "2026-11-04"
    assert status["unfinished"] == []
    with pytest.raises(StoreError, match="2026-11-03.*2026-11-04"):
        cloud_cycle(private_contract, store, request_id="older-ordinary-after-manual", now=NOW,
                    fetch=no_work, llm_factory=no_work)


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


def test_the_run_report_says_which_way_each_opinion_points(store, private_contract, fake_replies):
    cloud_cycle(private_contract, store, request_id="first", now=NOW,
                fetch=file_fetch, llm_factory=lambda *args:model(fake_replies))
    rows = json.loads(store.client.objects["runs/2026-11-03/first.json"])["triages"]
    assert len(rows) == 6 and all("direction" in row for row in rows)
    assert sorted((row["stance"], row["direction"]) for row in rows if row["stance"] >= 4) == [
        (4, "objects"), (5, "agrees")]
    assert all(row["direction"] is None for row in rows if row["stance"] < 4)
    assert "| skeptic | 5 | agrees |" in store.client.objects["runs/2026-11-03/first.md"].decode()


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


def test_a_story_filed_before_the_move_to_aws_does_not_take_a_capped_slot(store, private_contract, fake_replies):
    """#655: a state seeded from a local gallery (`deploy.py --seed-state`) can hold
    issue records. The worker never files, but a story filed on an earlier day must
    still be kept out before the cap, or it takes the slot and the runner-up is lost."""
    cfg = private_contract.config.feed
    stories, _ = feeds.fetch_all(cfg.sources, fetch=file_fetch, summary_chars=cfg.summary_chars)
    newest, runner_up = feeds.select(stories, now=NOW, lookback_hours=cfg.lookback_hours, seen={},
                                     skip_seen_days=cfg.skip_seen_days, max_stories=2)
    filed_key = f"issue-{newest.id}-single-skeptic-2026-10-01"
    store.put_json("state.json", {
        "version": 1, "seen": {newest.id: "2026-10-01"},
        "keys": {filed_key: {"v": 1, "day": "2026-10-01", "external": True,
                             "value": {"number": 7, "url": "https://github.com/example/repo/issues/7"}}},
    }, create=True)
    cfg.max_stories = 1
    llm = model(fake_replies)

    result = cloud_cycle(private_contract, store, request_id="seeded", now=NOW,
                         fetch=file_fetch, llm_factory=lambda *args:llm)

    assert saved_ids(store, "2026-11-03") == {runner_up.id}
    assert (result["status"], result["stories"]) == ("ok", 1)
    assert not any(newest.title in call.user for call in llm.calls), "the filed story causes no model work"
    assert filed_key in json.loads(store.client.objects["state.json"])["keys"], "the imported record is kept"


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


def leave_unfinished(store, contract, fake_replies, monkeypatch, *, failing="drafts/", artifact_sha="local"):
    """Run NOW's cycle so its model calls are paid and a write under `failing` stops it."""
    put = store.client.put_object

    def interrupted(**kwargs):
        if kwargs["Key"].startswith(failing):
            raise OSError("upload interrupted")
        return put(**kwargs)

    monkeypatch.setattr(store.client, "put_object", interrupted)
    with pytest.raises((OSError, StoreError)):  # the store wraps a failed JSON write
        cloud_cycle(contract, store, request_id="interrupted", now=NOW, artifact_sha=artifact_sha,
                    fetch=file_fetch, llm_factory=lambda *args:model(fake_replies))
    monkeypatch.setattr(store.client, "put_object", put)


def unfinished_days(store):
    return json.loads(store.client.objects["snapshots/cycle-status.json"])["unfinished"]


@pytest.fixture
def no_new_work(monkeypatch):
    """Listing and abandoning are given no fetcher and no model; this fails any they reach for."""
    monkeypatch.setattr(feeds, "http_fetch", lambda url:pytest.fail("no feed may be fetched"))
    monkeypatch.setattr(aws_worker, "build_llm", lambda *args:pytest.fail("no model may be built"))


def test_store_lists_every_key_under_a_prefix_across_pages(store):
    for name in ("b", "a", "c"):
        store.put_markdown(f"drafts/2026-11-03/{name}.md", "draft")
    store.put_markdown("drafts/2026-11-04/d.md", "draft")
    store.client.page_size = 2
    assert store.list_keys("drafts/2026-11-03/") == [f"drafts/2026-11-03/{name}.md" for name in "abc"]
    assert store.list_keys("drafts/2026-11-05/") == []


@pytest.mark.parametrize("failing,drafts", [("drafts/", 0), ("runs/", 1)])
def test_the_listing_shows_every_unfinished_day_and_what_it_holds(
    store, private_contract, fake_replies, monkeypatch, no_new_work, failing, drafts,
):
    assert aws_worker.list_unfinished(private_contract, store) == {"status": "listed", "unfinished": []}
    assert not store.client.writes
    leave_unfinished(store, private_contract, fake_replies, monkeypatch, failing=failing)
    status, etag = store.get_json("snapshots/cycle-status.json")
    store.put_json("snapshots/cycle-status.json", {**status, "unfinished": ["2026-11-01", "2026-11-03"]}, etag=etag)
    for folder in ("2026-11-030", "2026-11-03-b", "2026-11-04"):  # none of these is the day's own folder
        store.put_markdown(f"drafts/{folder}/decoy.md", "another day's draft")
    written = list(store.client.writes)

    listed = aws_worker.list_unfinished(private_contract, store)

    assert store.client.writes == written
    assert listed["status"] == "listed"
    earlier, day = listed["unfinished"]
    assert earlier == {"day": "2026-11-01", "snapshot": "missing", "stories": None, "paid_steps": [], "drafts": []}
    assert (day["day"], day["snapshot"], day["stories"]) == ("2026-11-03", "current", 6)
    assert len(day["paid_steps"]) == 3 and all(step.endswith("2026-11-03") for step in day["paid_steps"])
    assert len(day["drafts"]) == drafts
    assert all(key.startswith("drafts/2026-11-03/") and not key.endswith("README.md") for key in day["drafts"])


def test_the_listing_says_when_a_days_snapshot_is_not_this_contract_and_release(
    store, private_contract, fake_replies, monkeypatch,
):
    leave_unfinished(store, private_contract, fake_replies, monkeypatch, artifact_sha="release-1")

    def listed(artifact_sha):
        day = aws_worker.list_unfinished(private_contract, store, artifact_sha=artifact_sha)["unfinished"][0]
        return day["snapshot"], day["stories"]

    assert listed("release-1") == ("current", 6)
    assert listed("release-2") == ("other contract or release", 6)
    snapshot, etag = store.get_json("snapshots/2026-11-03.json")
    store.put_json("snapshots/2026-11-03.json", {**snapshot, "version": 2}, etag=etag)
    assert listed("release-1") == ("other contract or release", 6)  # a shape recovery would refuse
    snapshot, etag = store.get_json("snapshots/2026-11-03.json")
    store.put_json("snapshots/2026-11-03.json", {**snapshot, "version": 1}, etag=etag)
    private_contract.config.personas.draft_threshold = 4
    assert listed("release-1") == ("other contract or release", 6)


@pytest.mark.parametrize("raw", [b"truncated", b"[]", b'{"version":1}', b'{"version":1,"stories":[{"title":"no id"}]}'])
def test_the_listing_reports_an_unreadable_snapshot_for_its_day_and_still_lists(
    store, private_contract, fake_replies, monkeypatch, raw,
):
    leave_unfinished(store, private_contract, fake_replies, monkeypatch)
    store.client.objects["snapshots/2026-11-03.json"] = raw
    day = aws_worker.list_unfinished(private_contract, store)["unfinished"][0]
    assert (day["snapshot"], day["stories"]) == ("unreadable", None)
    assert len(day["paid_steps"]) == 3


def test_abandoning_a_day_another_release_left_unfinished_lets_the_next_cycle_run(
    store, private_contract, fake_replies, monkeypatch, no_new_work,
):
    leave_unfinished(store, private_contract, fake_replies, monkeypatch, artifact_sha="release-1")
    tomorrow, idle = NOW + timedelta(days=1), FakeLLM({})

    def next_cycle(**kwargs):
        return cloud_cycle(private_contract, store, now=tomorrow, artifact_sha="release-2",
                           fetch=file_fetch, llm_factory=lambda *args:idle, **kwargs)

    with pytest.raises(StoreError, match="unfinished cycle 2026-11-03"):
        next_cycle(request_id="blocked")
    with pytest.raises(StoreError, match="different contract or release"):
        next_cycle(request_id="resume", resume_day="2026-11-03")
    before = aws_worker.list_unfinished(private_contract, store, artifact_sha="release-2")["unfinished"][0]
    state_before, state_writes = store.client.objects["state.json"], store.client.writes.count("state.json")

    result = aws_worker.abandon_day(private_contract, store, day="2026-11-03",
                                    request_id="give-up", artifact_sha="release-2")

    assert result == {"status": "abandoned", "request_id": "give-up", **before, "artifact_sha256": "release-2",
                      "contract_sha256": aws_worker.contract_digest(private_contract)}
    assert result["stories"] == 6 and len(result["paid_steps"]) == 3
    assert result["snapshot"] == "other contract or release"
    assert json.loads(store.client.objects["runs/2026-11-03/give-up.json"]) == result
    assert unfinished_days(store) == []
    # The failed run had already recorded its stories as seen, so nothing is left to record
    # and the state is not written at all.
    assert store.client.objects["state.json"] == state_before
    assert store.client.writes.count("state.json") == state_writes
    # A cycle later on the abandoned day does not run it under the new release, and does not block the next day.
    with pytest.raises(StoreError, match="different contract or release"):
        cloud_cycle(private_contract, store, request_id="same-day", now=NOW + timedelta(hours=1), artifact_sha="release-2",
                    fetch=file_fetch, llm_factory=lambda *args:idle)
    assert unfinished_days(store) == []
    following = next_cycle(request_id="next")
    assert (following["status"], following["day"], following["stories"]) == ("ok", "2026-11-04", 0)
    assert not idle.calls


def test_an_abandoned_day_that_never_judged_its_stories_does_not_hand_them_to_the_next_day(
    store, private_contract, no_new_work,
):
    down = FakeLLM({})  # no reply for any step, as when the provider is unavailable
    down.usage = []
    with pytest.raises(RuntimeError, match="cycle failed"):
        cloud_cycle(private_contract, store, request_id="down", now=NOW, artifact_sha="release-1",
                    fetch=file_fetch, llm_factory=lambda *args:down)
    assert not json.loads(store.client.objects["state.json"])["seen"]

    # Given up under a later release: its stories are recorded as seen all the same.
    result = aws_worker.abandon_day(private_contract, store, day="2026-11-03",
                                    request_id="give-up", artifact_sha="release-2")

    assert (result["snapshot"], result["stories"], result["paid_steps"], result["drafts"]) == (
        "other contract or release", 6, [], [])
    assert set(json.loads(store.client.objects["state.json"])["seen"].values()) == {"2026-11-03"}
    following = cloud_cycle(private_contract, store, request_id="next", now=NOW + timedelta(days=1),
                            artifact_sha="release-2", fetch=file_fetch, llm_factory=lambda *args:down)
    assert (following["status"], following["day"], following["stories"]) == ("ok", "2026-11-04", 0)
    assert not down.calls


def saved_ids(store, day):
    return {row["id"] for row in json.loads(store.client.objects[f"snapshots/{day}.json"])["stories"]}


def test_abandoning_refreshes_a_seen_date_that_had_expired_so_the_story_stays_out_of_the_next_day(
    store, private_contract, fake_replies,
):
    # Every story in the feed was first seen a month ago, so the seen rule lets it through again.
    stories, _ = feeds.fetch_all(private_contract.config.feed.sources, fetch=file_fetch,
                                 summary_chars=private_contract.config.feed.summary_chars)
    store.put_json("state.json", {"version": 1, "seen": {s.id: "2026-10-01" for s in stories}, "keys": {}}, create=True)
    down = FakeLLM({})
    down.usage = []
    with pytest.raises(RuntimeError, match="cycle failed"):
        cloud_cycle(private_contract, store, request_id="down", now=NOW, fetch=file_fetch, llm_factory=lambda *args:down)
    abandoned = saved_ids(store, "2026-11-03")
    assert len(abandoned) == 6

    aws_worker.abandon_day(private_contract, store, day="2026-11-03", request_id="give-up")

    seen = json.loads(store.client.objects["state.json"])["seen"]
    assert {seen[i] for i in abandoned} == {"2026-11-03"}
    assert {date for i, date in seen.items() if i not in abandoned} == {"2026-10-01"}  # not this day's to touch
    try:
        cloud_cycle(private_contract, store, request_id="next", now=NOW + timedelta(days=1),
                    fetch=file_fetch, llm_factory=lambda *args:model(fake_replies, veto=True))
    except RuntimeError:
        pass  # whatever the next day makes of its own stories is not the point here
    assert not saved_ids(store, "2026-11-04") & abandoned


def test_abandoning_moves_only_a_seen_date_that_has_expired(store, private_contract, fake_replies, monkeypatch):
    leave_unfinished(store, private_contract, fake_replies, monkeypatch)
    state, etag = store.get_json("state.json")
    later, long_ago, just_expired, in_window, compact, old_compact, *_ = sorted(saved_ids(store, "2026-11-03"))
    # skip_seen_days is 3: a date three days back no longer keeps a story out, two days back still does.
    assert private_contract.config.feed.skip_seen_days == 3
    # The compact form is one the state loader accepts, so abandon has to read it as the loader does.
    # As text a compact date sorts after every dashed one, so the expired one fails a comparison of text.
    state["seen"].update({later: "2026-11-05", long_ago: "2026-10-01", just_expired: "2026-10-31",
                          in_window: "2026-11-01", compact: "20261101", old_compact: "20261001"})
    store.put_json("state.json", state, etag=etag)
    aws_worker.abandon_day(private_contract, store, day="2026-11-03", request_id="give-up")
    seen = json.loads(store.client.objects["state.json"])["seen"]
    assert [seen[i] for i in (later, long_ago, just_expired, in_window, compact, old_compact)] == [
        "2026-11-05", "2026-11-03", "2026-11-03", "2026-11-01", "20261101", "2026-11-03"]


@pytest.mark.parametrize("skip_seen_days, dates", [
    # The window is the contract's, not the default of 3.
    (5, {"2026-10-31": "2026-10-31", "2026-10-29": "2026-11-03", "2026-11-10": "2026-11-10"}),
    # A window of one day or less keeps no story out, so any earlier date has expired.
    (1, {"2026-11-02": "2026-11-03", "2026-11-10": "2026-11-10"}),
    (0, {"2026-11-02": "2026-11-03", "2026-11-04": "2026-11-04"}),
    # The contract loader takes a negative window as written; a later date is still never moved back.
    (-1, {"2026-11-02": "2026-11-03", "2026-11-04": "2026-11-04", "2026-11-10": "2026-11-10"}),
])
def test_abandoning_takes_the_seen_window_from_the_contract_and_never_moves_a_later_date(
    store, private_contract, fake_replies, monkeypatch, skip_seen_days, dates,
):
    private_contract.config.feed.skip_seen_days = skip_seen_days
    leave_unfinished(store, private_contract, fake_replies, monkeypatch)
    state, etag = store.get_json("state.json")
    ids = dict(zip(sorted(saved_ids(store, "2026-11-03")), dates))
    state["seen"].update(ids)
    store.put_json("state.json", state, etag=etag)
    aws_worker.abandon_day(private_contract, store, day="2026-11-03", request_id="give-up")
    seen = json.loads(store.client.objects["state.json"])["seen"]
    assert {before: seen[i] for i, before in ids.items()} == dates


@pytest.mark.parametrize("skip_seen_days", [0, -1])
def test_abandoning_does_not_write_a_state_whose_dates_are_all_the_abandoned_day(
    store, private_contract, fake_replies, monkeypatch, skip_seen_days,
):
    private_contract.config.feed.skip_seen_days = skip_seen_days
    leave_unfinished(store, private_contract, fake_replies, monkeypatch)
    seen = json.loads(store.client.objects["state.json"])["seen"]
    assert {seen[i] for i in saved_ids(store, "2026-11-03")} == {"2026-11-03"}
    writes = store.client.writes.count("state.json")
    aws_worker.abandon_day(private_contract, store, day="2026-11-03", request_id="give-up")
    assert store.client.writes.count("state.json") == writes


def test_abandoning_a_day_whose_state_is_missing_does_not_create_one_for_recovery_to_pay_again(
    store, private_contract, fake_replies, monkeypatch, no_new_work,
):
    leave_unfinished(store, private_contract, fake_replies, monkeypatch)
    del store.client.objects["state.json"]  # the ledger of the day's paid steps goes with it

    def recover():
        return cloud_cycle(private_contract, store, request_id="resume", now=NOW + timedelta(days=1), resume_day="2026-11-03",
                           llm_factory=lambda *args:pytest.fail("a recovery without its ledger must not reach the model"))

    with pytest.raises(StoreError, match="missing state.json for 2026-11-03"):
        recover()
    result = aws_worker.abandon_day(private_contract, store, day="2026-11-03", request_id="give-up")
    assert (result["status"], result["stories"], result["paid_steps"]) == ("abandoned", 6, [])
    assert json.loads(store.client.objects["runs/2026-11-03/give-up.json"]) == result
    assert unfinished_days(store) == []
    assert "state.json" not in store.client.objects
    with pytest.raises(StoreError, match="missing state.json for 2026-11-03"):
        recover()


@pytest.mark.parametrize("value", ["2026-11-2", "2026-9-3"])
def test_a_seen_date_the_seen_rule_cannot_read_is_refused_when_the_state_loads(
    store, private_contract, fake_replies, monkeypatch, no_new_work, value,
):
    leave_unfinished(store, private_contract, fake_replies, monkeypatch)
    state, etag = store.get_json("state.json")
    state["seen"][sorted(saved_ids(store, "2026-11-03"))[0]] = value
    store.put_json("state.json", state, etag=etag)
    refused = pytest.raises(StoreError, match="invalid state.json seen dates; restore a known-good version")
    with refused:
        cloud_cycle(private_contract, store, request_id="resume", now=NOW + timedelta(days=1), resume_day="2026-11-03",
                    llm_factory=lambda *args:pytest.fail("an unreadable state must not reach the model"))
    with refused:
        aws_worker.list_unfinished(private_contract, store)
    with refused:
        aws_worker.abandon_day(private_contract, store, day="2026-11-03", request_id="give-up")
    assert unfinished_days(store) == ["2026-11-03"]


def test_a_seen_date_the_seen_rule_cannot_read_stops_a_normal_cycle_before_it_fetches(store, private_contract, fake_replies):
    cloud_cycle(private_contract, store, request_id="one", now=NOW, fetch=file_fetch,
                llm_factory=lambda *args:model(fake_replies))
    state, etag = store.get_json("state.json")
    state["seen"][sorted(state["seen"])[0]] = "2026-11-2"
    store.put_json("state.json", state, etag=etag)
    with pytest.raises(StoreError, match="invalid state.json seen dates; restore a known-good version"):
        cloud_cycle(private_contract, store, request_id="two", now=NOW + timedelta(days=1),
                    fetch=lambda url:pytest.fail("an unreadable state must stop the cycle before it fetches"),
                    llm_factory=lambda *args:pytest.fail("an unreadable state must not reach the model"))


def test_a_same_day_cycle_runs_an_abandoned_day_again_when_its_snapshot_is_missing(
    store, private_contract, fake_replies, monkeypatch,
):
    leave_unfinished(store, private_contract, fake_replies, monkeypatch, artifact_sha="release-1")
    del store.client.objects["snapshots/2026-11-03.json"]
    result = aws_worker.abandon_day(private_contract, store, day="2026-11-03", request_id="give-up", artifact_sha="release-2")
    assert result["snapshot"] == "missing"
    cached, fetched = FakeLLM({}), []

    def fetch(url):
        fetched.append(url)
        return file_fetch(url)

    # No saved snapshot ties the day to a release, so the new release fetches it and runs it again.
    again = cloud_cycle(private_contract, store, request_id="same-day", now=NOW + timedelta(hours=1),
                        artifact_sha="release-2", fetch=fetch, llm_factory=lambda *args:cached)
    assert (again["status"], again["day"], again["stories"], len(again["drafts"])) == ("ok", "2026-11-03", 6, 1)
    assert fetched and not cached.calls  # the ledger still holds the day's paid steps


def test_a_same_day_cycle_is_refused_after_an_abandon_that_kept_an_unexpired_seen_date(
    store, private_contract, fake_replies, monkeypatch,
):
    leave_unfinished(store, private_contract, fake_replies, monkeypatch)
    state, etag = store.get_json("state.json")
    state["seen"][sorted(saved_ids(store, "2026-11-03"))[0]] = "2026-11-02"
    store.put_json("state.json", state, etag=etag)
    aws_worker.abandon_day(private_contract, store, day="2026-11-03", request_id="give-up")
    with pytest.raises(StoreError, match="saved cycle 2026-11-03 has saved stories excluded by changed seen dates"):
        cloud_cycle(private_contract, store, request_id="same-day", now=NOW + timedelta(hours=1), fetch=file_fetch,
                    llm_factory=lambda *args:pytest.fail("a refused cycle must not reach the model"))


def test_abandoning_does_not_let_a_recovery_run_that_changed_seen_dates_had_refused(
    store, private_contract, fake_replies, monkeypatch,
):
    leave_unfinished(store, private_contract, fake_replies, monkeypatch)
    state, etag = store.get_json("state.json")
    one = sorted(saved_ids(store, "2026-11-03"))[0]
    state["seen"][one] = "2026-11-02"  # changed after the snapshot, and still inside the seen window
    store.put_json("state.json", state, etag=etag)

    def recover():
        return cloud_cycle(private_contract, store, request_id="resume", now=NOW + timedelta(days=1), resume_day="2026-11-03",
                           llm_factory=lambda *args:pytest.fail("a refused recovery must not reach the model"))

    with pytest.raises(StoreError, match="excluded by changed seen dates"):
        recover()
    aws_worker.abandon_day(private_contract, store, day="2026-11-03", request_id="give-up")
    assert json.loads(store.client.objects["state.json"])["seen"][one] == "2026-11-02"
    with pytest.raises(StoreError, match="excluded by changed seen dates"):
        recover()


def issue_record(day):
    """What the ledger holds for an issue a gallery filed on `day`. The worker files none itself."""
    return {"v": 1, "day": day, "external": True, "value": {"number": 1, "url": "u"}}


@pytest.mark.parametrize("how_many", ["one", "every"])
def test_a_saved_day_is_refused_when_a_saved_story_has_since_gained_an_issue_from_an_earlier_day(
    store, private_contract, fake_replies, monkeypatch, no_new_work, how_many,
):
    leave_unfinished(store, private_contract, fake_replies, monkeypatch)
    state, etag = store.get_json("state.json")
    ids = sorted(saved_ids(store, "2026-11-03"))
    # The run drops a story filed on an earlier day, so reusing the day would drop its paid work and report ok.
    for i in ids if how_many == "every" else ids[:1]:
        state["keys"][f"issue-{i}-2026-10-01"] = issue_record("2026-10-01")
    store.put_json("state.json", state, etag=etag)
    refusal = "cycle 2026-11-03 has saved stories excluded by an issue filed on an earlier day"

    def recover():
        return cloud_cycle(private_contract, store, request_id="resume", now=NOW + timedelta(days=1), resume_day="2026-11-03",
                           llm_factory=lambda *args:pytest.fail("a refused recovery must not reach the model"))

    with pytest.raises(StoreError, match="unfinished " + refusal):
        recover()
    # A normal cycle later that day is the path a retry of the failed morning takes.
    with pytest.raises(StoreError, match="unfinished " + refusal):
        cloud_cycle(private_contract, store, request_id="retry", now=NOW + timedelta(hours=1), fetch=file_fetch,
                    llm_factory=lambda *args:pytest.fail("a refused cycle must not reach the model"))
    assert unfinished_days(store) == ["2026-11-03"]
    # The listing still reads the day, and abandoning it does not let the recovery or a same-day cycle through.
    assert [d["day"] for d in aws_worker.list_unfinished(private_contract, store)["unfinished"]] == ["2026-11-03"]
    aws_worker.abandon_day(private_contract, store, day="2026-11-03", request_id="give-up")
    with pytest.raises(StoreError, match="saved " + refusal):
        recover()
    with pytest.raises(StoreError, match="saved " + refusal):
        cloud_cycle(private_contract, store, request_id="same-day", now=NOW + timedelta(hours=1), fetch=file_fetch,
                    llm_factory=lambda *args:pytest.fail("a refused cycle must not reach the model"))
    assert not [k for k in store.client.objects if k.startswith("drafts/") and not k.endswith("README.md")]


def test_an_issue_record_from_the_saved_day_itself_does_not_stop_its_recovery(
    store, private_contract, fake_replies, monkeypatch,
):
    leave_unfinished(store, private_contract, fake_replies, monkeypatch)
    state, etag = store.get_json("state.json")
    for i in saved_ids(store, "2026-11-03"):
        state["keys"][f"issue-{i}-2026-11-03"] = issue_record("2026-11-03")  # the filed rule leaves a day's own issues in
    store.put_json("state.json", state, etag=etag)
    cached = model({})
    result = cloud_cycle(private_contract, store, request_id="resume", now=NOW + timedelta(days=1),
                         resume_day="2026-11-03", llm_factory=lambda *args:cached)
    assert (result["status"], result["stories"], len(result["drafts"]), cached.calls) == ("ok", 6, 1, [])


def test_a_new_cycle_does_not_save_a_story_with_an_issue_from_an_earlier_day_so_its_recovery_is_not_refused(
    store, private_contract, fake_replies, monkeypatch,
):
    stories, errors = feeds.fetch_all(private_contract.config.feed.sources, fetch=file_fetch,
                                      summary_chars=private_contract.config.feed.summary_chars)
    filed = sorted(s.id for s in stories)[0]
    store.put_json("state.json", {"version": 1, "seen": {}, "keys": {f"issue-{filed}-2026-10-01": issue_record("2026-10-01")}},
                   create=True)
    leave_unfinished(store, private_contract, fake_replies, monkeypatch)
    # Selection keeps the filed story out of the snapshot, as it keeps out a seen one, so nothing saved is dropped later.
    saved = saved_ids(store, "2026-11-03")
    assert not errors and filed not in saved and len(saved) == 5
    cached = model({})
    result = cloud_cycle(private_contract, store, request_id="resume", now=NOW + timedelta(days=1),
                         resume_day="2026-11-03", llm_factory=lambda *args:cached)
    assert (result["status"], result["stories"], cached.calls) == ("ok", 5, [])


def test_a_same_day_retry_does_not_need_the_capture_time_a_recovery_checks(
    store, private_contract, fake_replies, monkeypatch,
):
    leave_unfinished(store, private_contract, fake_replies, monkeypatch)
    snapshot, etag = store.get_json("snapshots/2026-11-03.json")
    del snapshot["captured_at"]
    store.put_json("snapshots/2026-11-03.json", snapshot, etag=etag)
    with pytest.raises(StoreError, match="invalid feed snapshot"):
        cloud_cycle(private_contract, store, request_id="resume", now=NOW + timedelta(days=1), resume_day="2026-11-03",
                    llm_factory=lambda *args:pytest.fail("a refused recovery must not reach the model"))
    # A retry on the day itself goes by its own clock, so it runs from the same snapshot.
    cached = FakeLLM({})
    retried = cloud_cycle(private_contract, store, request_id="retry", now=NOW + timedelta(hours=1),
                          llm_factory=lambda *args:cached)
    assert (retried["status"], retried["day"], len(retried["drafts"])) == ("ok", "2026-11-03", 1) and not cached.calls


@pytest.mark.parametrize("damage", [
    "row-fields", "no-capture", "naive-capture", "capture-on-another-day", "publication-date",
    "capture-before-the-date-range", "capture-after-the-date-range",
])
def test_the_listing_marks_a_snapshot_recovery_would_refuse_and_still_lists_the_other_day(
    store, private_contract, fake_replies, monkeypatch, damage,
):
    leave_unfinished(store, private_contract, fake_replies, monkeypatch)
    snapshot, etag = store.get_json("snapshots/2026-11-03.json")
    # A second unfinished day with a sound snapshot of its own.
    store.put_json("snapshots/2026-11-04.json", {**snapshot, "captured_at": (NOW + timedelta(days=1)).isoformat()}, create=True)
    status, status_etag = store.get_json("snapshots/cycle-status.json")
    store.put_json("snapshots/cycle-status.json", {**status, "unfinished": ["2026-11-03", "2026-11-04"]}, etag=status_etag)
    if damage == "row-fields":
        snapshot["stories"] = [{"id": row["id"]} for row in snapshot["stories"]]
    elif damage == "no-capture":
        del snapshot["captured_at"]
    elif damage == "naive-capture":
        snapshot["captured_at"] = "2026-11-03T06:00:00"
    elif damage == "capture-on-another-day":
        snapshot["captured_at"] = "2026-11-02T06:00:00+00:00"
    elif damage == "capture-before-the-date-range":  # converting it to the contract's zone overflows
        snapshot["captured_at"] = "0001-01-01T00:00:00+14:00"
    elif damage == "capture-after-the-date-range":
        snapshot["captured_at"] = "9999-12-31T23:59:59-14:00"
    else:
        snapshot["stories"][0]["published"] = "2026-11-03T00:00:00"
    store.put_json("snapshots/2026-11-03.json", snapshot, etag=etag)

    damaged, sound = aws_worker.list_unfinished(private_contract, store)["unfinished"]

    # The ids can still be read, so the count stands and an abandon can still record them as seen.
    assert (damaged["day"], damaged["snapshot"], damaged["stories"]) == ("2026-11-03", "unreadable", 6)
    assert (sound["day"], sound["snapshot"], sound["stories"]) == ("2026-11-04", "current", 6)
    # With the newer day out of its way, recovery refuses the same snapshot the listing marked.
    status, status_etag = store.get_json("snapshots/cycle-status.json")
    store.put_json("snapshots/cycle-status.json", {**status, "unfinished": ["2026-11-03"]}, etag=status_etag)
    with pytest.raises(StoreError, match="invalid feed snapshot"):
        cloud_cycle(private_contract, store, request_id="resume", now=NOW + timedelta(days=2), resume_day="2026-11-03",
                    llm_factory=lambda *args:pytest.fail("recovery must refuse this snapshot before any model work"))
    # A day recovery refuses can still be given up.
    assert aws_worker.abandon_day(private_contract, store, day="2026-11-03", request_id="give-up")["status"] == "abandoned"


def test_an_abandoned_day_whose_snapshot_recovery_would_refuse_still_has_its_stories_recorded_as_seen(
    store, private_contract,
):
    down = FakeLLM({})
    down.usage = []
    with pytest.raises(RuntimeError, match="cycle failed"):
        cloud_cycle(private_contract, store, request_id="down", now=NOW, fetch=file_fetch, llm_factory=lambda *args:down)
    snapshot, etag = store.get_json("snapshots/2026-11-03.json")
    store.put_json("snapshots/2026-11-03.json", {**snapshot, "stories": [{"id": row["id"]} for row in snapshot["stories"]]}, etag=etag)
    result = aws_worker.abandon_day(private_contract, store, day="2026-11-03", request_id="give-up")
    assert (result["snapshot"], result["stories"]) == ("unreadable", 6)
    assert set(json.loads(store.client.objects["state.json"])["seen"].values()) == {"2026-11-03"}


def test_an_abandoned_day_can_still_be_recovered_by_name_while_its_release_stands(
    store, private_contract, fake_replies, monkeypatch,
):
    leave_unfinished(store, private_contract, fake_replies, monkeypatch)
    aws_worker.abandon_day(private_contract, store, day="2026-11-03", request_id="give-up")
    cached = FakeLLM({})
    undone = cloud_cycle(private_contract, store, request_id="undo", now=NOW + timedelta(days=1),
                         resume_day="2026-11-03", llm_factory=lambda *args:cached)
    # The abandon only removed the block; the paid draft was still there to deliver.
    assert (undone["status"], undone["day"], len(undone["drafts"])) == ("ok", "2026-11-03", 1)
    assert not cached.calls and unfinished_days(store) == []
    assert json.loads(store.client.objects["runs/2026-11-03/give-up.json"])["status"] == "abandoned"


@pytest.mark.parametrize("day", ["2026-11-02", "2026-11-03", "2026-11-04"])
def test_abandoning_a_day_that_is_not_unfinished_is_refused_with_nothing_written(
    store, private_contract, fake_replies, monkeypatch, day,
):
    if day == "2026-11-03":  # a finished day
        cloud_cycle(private_contract, store, request_id="first", now=NOW,
                    fetch=file_fetch, llm_factory=lambda *args:model(fake_replies))
    elif day == "2026-11-04":  # another day is unfinished, this one is not
        leave_unfinished(store, private_contract, fake_replies, monkeypatch)
    written = list(store.client.writes)
    with pytest.raises(StoreError, match=f"{day} is not an unfinished cycle"):
        aws_worker.abandon_day(private_contract, store, day=day, request_id="give-up")
    assert store.client.writes == written


def test_a_snapshot_the_store_fails_to_read_stops_the_listing_and_the_abandon(store, private_contract, monkeypatch):
    down = FakeLLM({})  # the day fails before judging its stories, so none is recorded as seen
    down.usage = []
    with pytest.raises(RuntimeError, match="cycle failed"):
        cloud_cycle(private_contract, store, request_id="down", now=NOW, fetch=file_fetch, llm_factory=lambda *args:down)
    get, written = store.client.get_object, list(store.client.writes)

    def throttled(**kwargs):
        if kwargs["Key"] == "snapshots/2026-11-03.json":
            raise S3Error("SlowDown")
        return get(**kwargs)

    monkeypatch.setattr(store.client, "get_object", throttled)
    # A failed read is not a damaged snapshot: giving the day up now would lose the
    # chance to record its stories as seen, and an abandon cannot be done twice.
    with pytest.raises(StoreError, match="cannot read snapshots/2026-11-03.json"):
        aws_worker.list_unfinished(private_contract, store)
    with pytest.raises(StoreError, match="cannot read snapshots/2026-11-03.json"):
        aws_worker.abandon_day(private_contract, store, day="2026-11-03", request_id="give-up")
    assert store.client.writes == written and unfinished_days(store) == ["2026-11-03"]
    monkeypatch.setattr(store.client, "get_object", get)
    aws_worker.abandon_day(private_contract, store, day="2026-11-03", request_id="give-up")
    assert len(json.loads(store.client.objects["state.json"])["seen"]) == 6 and unfinished_days(store) == []


def test_an_abandoned_day_with_a_damaged_snapshot_is_given_up_and_its_report_says_so(
    store, private_contract, fake_replies, monkeypatch,
):
    leave_unfinished(store, private_contract, fake_replies, monkeypatch)
    store.client.objects["snapshots/2026-11-03.json"] = b"truncated"
    state_before = store.client.objects["state.json"]
    result = aws_worker.abandon_day(private_contract, store, day="2026-11-03", request_id="give-up")
    assert (result["status"], result["snapshot"], result["stories"]) == ("abandoned", "unreadable", None)
    assert store.client.objects["state.json"] == state_before and unfinished_days(store) == []


def test_the_newest_unfinished_day_is_abandoned_first(store, private_contract, fake_replies, monkeypatch):
    leave_unfinished(store, private_contract, fake_replies, monkeypatch)
    status, etag = store.get_json("snapshots/cycle-status.json")
    store.put_json("snapshots/cycle-status.json", {**status, "unfinished": ["2026-11-03", "2026-11-04", "2026-11-05"]}, etag=etag)
    written = list(store.client.writes)
    # Recording an older day's stories as seen can shut a newer day out of recovery.
    for older in ("2026-11-03", "2026-11-04"):
        with pytest.raises(StoreError, match=f"unfinished cycle 2026-11-05 is newer than {older}"):
            aws_worker.abandon_day(private_contract, store, day=older, request_id="give-up")
    assert store.client.writes == written
    for day in ("2026-11-05", "2026-11-04", "2026-11-03"):
        aws_worker.abandon_day(private_contract, store, day=day, request_id="give-up")
    assert unfinished_days(store) == []


@pytest.mark.parametrize("day", ["", "20261103", "2026-11-31", None])
def test_abandoning_requires_an_iso_calendar_day_before_io(store, private_contract, day):
    with pytest.raises(ValueError, match="ISO date"):
        aws_worker.abandon_day(private_contract, store, day=day, request_id="give-up")
    assert not store.client.writes


@pytest.mark.parametrize("failing", ["report", "status"])
def test_a_day_stays_unfinished_until_its_abandon_report_and_status_are_stored(
    store, private_contract, fake_replies, monkeypatch, failing,
):
    leave_unfinished(store, private_contract, fake_replies, monkeypatch)
    put = store.client.put_object

    def refused(**kwargs):
        key = kwargs["Key"]
        if (failing == "report" and key.startswith("runs/")) or (failing == "status" and key == "snapshots/cycle-status.json"):
            raise S3Error("AccessDenied")
        return put(**kwargs)

    monkeypatch.setattr(store.client, "put_object", refused)
    with pytest.raises(StoreError, match="cannot checkpoint"):
        aws_worker.abandon_day(private_contract, store, day="2026-11-03", request_id="give-up")
    assert unfinished_days(store) == ["2026-11-03"]
    assert ("runs/2026-11-03/give-up.json" in store.client.objects) == (failing == "status")
    monkeypatch.setattr(store.client, "put_object", put)
    # Lambda retries with the same request id; the retry records its own report and finishes.
    retried = aws_worker.abandon_day(private_contract, store, day="2026-11-03", request_id="give-up")
    assert retried["status"] == "abandoned" and unfinished_days(store) == []
    assert ("runs/2026-11-03/give-up-attempt2.json" in store.client.objects) == (failing == "status")


def test_an_abandoned_day_can_no_longer_be_abandoned_and_its_saved_work_is_untouched(
    store, private_contract, fake_replies, monkeypatch,
):
    leave_unfinished(store, private_contract, fake_replies, monkeypatch, failing="runs/")
    kept = {key: body for key, body in store.client.objects.items()
            if key.startswith(("drafts/", "snapshots/2026")) or key == "state.json"}
    aws_worker.abandon_day(private_contract, store, day="2026-11-03", request_id="give-up")
    assert {key: store.client.objects[key] for key in kept} == kept
    with pytest.raises(StoreError, match="is not an unfinished cycle"):
        aws_worker.abandon_day(private_contract, store, day="2026-11-03", request_id="again")


@pytest.mark.parametrize("event,reason", [
    ({"kind":"daily", "abandon_day":"2026-11-03"}, "manual events, one at a time"),
    ({"kind":"probe", "abandon_day":"2026-11-03"}, "manual events, one at a time"),
    ({"kind":"daily", "list_unfinished":True}, "manual events, one at a time"),
    ({"kind":"probe", "list_unfinished":True}, "manual events, one at a time"),
    ({"kind":"manual", "list_unfinished":True, "abandon_day":"2026-11-03"}, "manual events, one at a time"),
    ({"kind":"manual", "resume_day":"2026-11-03", "abandon_day":"2026-11-03"}, "manual events, one at a time"),
    ({"kind":"manual", "resume_day":"2026-11-03", "list_unfinished":True}, "manual events, one at a time"),
    ({"kind":"manual", "list_unfinished":"yes"}, "list_unfinished must be true"),
    ({"kind":"manual", "list_unfinished":False}, "list_unfinished must be true"),
    ({"kind":"manual", "abandon_day":"20261103"}, "ISO date"),
    ({"kind":"manual", "abandon_day":None}, "ISO date"),
])
def test_the_handler_refuses_a_listing_or_abandon_event_before_it_reads_anything(monkeypatch, event, reason):
    import boto3

    # Matching the refusal's own words matters: a handler that let the event
    # through would still raise some ValueError further on.
    monkeypatch.setattr(boto3, "client", lambda *args:pytest.fail("a refused event must not reach the store"))
    monkeypatch.setattr(aws_worker, "load_contract", lambda path:pytest.fail("a refused event must not load the contract"))
    with pytest.raises(ValueError, match=reason):
        aws_worker.handler(event, None)


@pytest.mark.parametrize("event,called", [
    ({"kind": "manual", "list_unfinished": True}, "list"),
    ({"kind": "manual", "abandon_day": "2026-11-03"}, "abandon"),
])
def test_the_handler_lists_and_abandons_under_the_lease_without_a_cycle_or_a_model(
    private_contract, monkeypatch, capsys, event, called,
):
    import boto3
    from types import SimpleNamespace
    locks = Locks()
    monkeypatch.setattr(aws_worker, "load_contract", lambda path:private_contract)
    monkeypatch.setattr(boto3, "client", lambda service:locks if service == "dynamodb" else object())
    for name, value in {"AWS_REGION":"us-west-2","MODEL_ID":"model","PRIVATE_BUCKET":"bucket",
                        "EXPECTED_ACCOUNT_ID":"123456789012","LEASE_TABLE":"lease","ARTIFACT_SHA256":"release"}.items():
        monkeypatch.setenv(name,value)
    monkeypatch.setattr(aws_worker, "cloud_cycle", lambda *args, **kwargs:pytest.fail("no cycle may run"))
    monkeypatch.setattr(aws_worker, "build_llm", lambda *args:pytest.fail("no model may be built"))

    def listing(contract, store, **kwargs):
        assert locks.item["owner"]["S"] == "invocation" and kwargs == {"artifact_sha": "release"}
        return {"status": "listed", "unfinished": []}

    def abandon(contract, store, **kwargs):
        assert locks.item["owner"]["S"] == "invocation"
        assert kwargs == {"day": "2026-11-03", "request_id": "invocation", "artifact_sha": "release"}
        return {"status": "abandoned", "day": "2026-11-03"}

    monkeypatch.setattr(aws_worker, "list_unfinished", listing if called == "list" else lambda *a, **k:pytest.fail("wrong event"))
    monkeypatch.setattr(aws_worker, "abandon_day", abandon if called == "abandon" else lambda *a, **k:pytest.fail("wrong event"))
    result = aws_worker.handler(event, SimpleNamespace(aws_request_id="invocation", get_remaining_time_in_millis=lambda:900000))
    assert result["status"] == ("listed" if called == "list" else "abandoned") and locks.item is None
    assert json.loads(capsys.readouterr().out) == result
