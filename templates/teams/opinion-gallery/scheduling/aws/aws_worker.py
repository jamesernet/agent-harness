"""One private AWS morning cycle: stable inputs, durable checkpoints, no third-party delivery."""

from __future__ import annotations

import copy
import hashlib
import json
import os
import tempfile
import time
from dataclasses import asdict
from datetime import date, datetime, timezone
from pathlib import Path
from typing import Any, Callable
from zoneinfo import ZoneInfo

from opinion_gallery import feeds
from opinion_gallery.contract import Contract, load_contract
from opinion_gallery.ledger import Ledger
from opinion_gallery.llm import LLMError, build_llm
from opinion_gallery.run import format_report, preflight, run_cycle
from opinion_gallery.state import VERSION, State


class StoreError(RuntimeError):
    """A durable store could not be read or checkpointed safely."""


class StoreConflict(StoreError):
    """A conditional write lost: the object exists, or changed since it was read."""


class StoreInvalid(StoreError):
    """An object was read, and it is not something this worker could have written."""


class DynamoLease:
    """One writer until the invocation's hard deadline, plus a recovery margin."""

    def __init__(self, client: Any, table: str, owner: str, remaining_ms: int) -> None:
        self.client, self.table, self.owner = client, table, owner
        self.expiry = int(time.time()) + (remaining_ms + 999) // 1000 + 60

    def __enter__(self):
        try:
            self.client.put_item(
                TableName=self.table,
                Item={"lease_id":{"S":"morning"}, "owner":{"S":self.owner}, "expires_at":{"N":str(self.expiry)}},
                ConditionExpression="attribute_not_exists(lease_id) OR expires_at < :now",
                ExpressionAttributeValues={":now":{"N":str(int(time.time()))}},
            )
        except Exception as e:
            code = getattr(e, "response", {}).get("Error", {}).get("Code")
            if code == "ConditionalCheckFailedException":
                raise StoreError("another morning worker owns the lease; retry after it finishes or expires") from e
            raise StoreError(f"cannot acquire worker lease: {type(e).__name__}") from e
        return self

    def __exit__(self, exc_type, exc, traceback):
        try:
            self.client.delete_item(
                TableName=self.table, Key={"lease_id":{"S":"morning"}},
                ConditionExpression="#owner = :owner",
                ExpressionAttributeNames={"#owner":"owner"},
                ExpressionAttributeValues={":owner":{"S":self.owner}},
            )
        except Exception as e:
            raise StoreError(f"cannot release owned worker lease: {type(e).__name__}") from e


class S3Store:
    def __init__(self, client: Any, bucket: str, owner: str) -> None:
        self.client, self.bucket, self.owner = client, bucket, owner

    def get_json(self, key: str) -> tuple[dict, str] | None:
        try:
            response = self.client.get_object(Bucket=self.bucket, Key=key, ExpectedBucketOwner=self.owner)
        except Exception as e:
            code = getattr(e, "response", {}).get("Error", {}).get("Code")
            if code in {"NoSuchKey", "404"}:
                return None
            raise StoreError(f"cannot read {key}: {type(e).__name__}") from e
        try:
            data = json.loads(response["Body"].read())
            if not isinstance(data, dict):
                raise ValueError("expected an object")
            return data, response["ETag"]
        except (KeyError, TypeError, ValueError) as e:
            raise StoreInvalid(f"invalid {key}; restore a known-good version") from e

    def put_json(self, key: str, data: dict, *, create: bool = False, etag: str | None = None) -> str:
        args = {"IfNoneMatch": "*"} if create else ({"IfMatch": etag} if etag else {})
        try:
            response = self.client.put_object(
                Bucket=self.bucket, Key=key, ExpectedBucketOwner=self.owner,
                Body=(json.dumps(data, sort_keys=True, indent=2) + "\n").encode(),
                ContentType="application/json", **args,
            )
            return response["ETag"]
        except Exception as e:
            code = getattr(e, "response", {}).get("Error", {}).get("Code")
            if code in {"PreconditionFailed", "ConditionalRequestConflict"}:
                raise StoreConflict(f"cannot checkpoint {key}: it exists or changed") from e
            raise StoreError(f"cannot checkpoint {key}: {type(e).__name__}") from e

    def list_keys(self, prefix: str) -> list[str]:
        keys, more = [], {}
        try:
            while True:
                page = self.client.list_objects_v2(
                    Bucket=self.bucket, Prefix=prefix, ExpectedBucketOwner=self.owner, **more,
                )
                keys += [item["Key"] for item in page.get("Contents", [])]
                if not page.get("IsTruncated"):
                    return sorted(keys)
                more = {"ContinuationToken": page["NextContinuationToken"]}
        except Exception as e:
            raise StoreError(f"cannot list {prefix}: {type(e).__name__}") from e

    def put_markdown(self, key: str, text: str) -> None:
        self.client.put_object(
            Bucket=self.bucket, Key=key, ExpectedBucketOwner=self.owner,
            Body=text.encode(), ContentType="text/markdown; charset=utf-8",
        )


def put_run_report(store: S3Store, stem: str, report: dict) -> str:
    """Write a run report under a key no earlier attempt holds, and return its stem.

    Lambda retries a failed asynchronous invocation with the same request id. A
    retry that finishes the work must still record its own report, not fail on
    the one the failed attempt left, so a retry writes `<stem>-attempt<n>`.
    """
    for attempt in range(1, 11):
        key = stem if attempt == 1 else f"{stem}-attempt{attempt}"
        try:
            store.put_json(f"{key}.json", report, create=True)
            return key
        except StoreConflict:
            continue
    raise StoreError(f"too many run reports under {stem}")


class S3State(State):
    """The existing ledger checkpoints to S3 after each completed step."""

    def __init__(self, store: S3Store) -> None:
        super().__init__(path=None)
        self.store, self.etag = store, None
        existing = store.get_json("state.json")
        if existing is None:
            return
        data, self.etag = existing
        if data.get("version") != VERSION or not isinstance(data.get("seen"), dict) or not isinstance(data.get("keys"), dict):
            raise StoreError("unrecognised state.json; restore or migrate it before running")
        try:
            if not all(isinstance(k, str) and isinstance(v, str) for k, v in data["seen"].items()):
                raise ValueError("invalid seen dates")
            for value in data["seen"].values():
                date.fromisoformat(value)  # the parser the seen rule reads each date with
        except ValueError as e:
            raise StoreError("invalid state.json seen dates; restore a known-good version") from e
        self.seen, self.keys = data["seen"], data["keys"]

    def save(self) -> None:
        self.etag = self.store.put_json(
            "state.json", {"version": VERSION, "seen": self.seen, "keys": self.keys},
            create=self.etag is None, etag=self.etag,
        )


def cycle_day(value: str) -> str:
    """Accept only an ISO calendar day, including its zero-padded spelling."""
    try:
        if not isinstance(value, str) or date.fromisoformat(value).isoformat() != value:
            raise ValueError("expected YYYY-MM-DD")
    except ValueError as e:
        raise ValueError("cycle day must be an ISO date (YYYY-MM-DD)") from e
    return value


class CycleStatus:
    """Track undelivered cycles independently of the existing paid-step ledger."""

    def __init__(self, store: S3Store) -> None:
        self.store, self.etag, self.unfinished, self.latest_day = store, None, set(), None
        existing = store.get_json("snapshots/cycle-status.json")
        if existing is None:
            return
        data, self.etag = existing
        try:
            days = data["unfinished"]
            if data.get("version") != 1 or not isinstance(days, list):
                raise ValueError("unknown cycle status")
            self.unfinished = {cycle_day(day) for day in days}
            latest = data.get("latest_day")
            self.latest_day = cycle_day(latest) if latest is not None else max(self.unfinished, default=None)
        except (KeyError, TypeError, ValueError) as e:
            raise StoreError("invalid snapshots/cycle-status.json; restore a known-good version") from e

    def save(self) -> None:
        self.etag = self.store.put_json(
            "snapshots/cycle-status.json", {
                "version": 1, "unfinished": sorted(self.unfinished), "latest_day": self.latest_day,
            },
            create=self.etag is None, etag=self.etag,
        )

    def record_day(self, day: str) -> None:
        if self.latest_day is None or day > self.latest_day:
            self.latest_day = day
            self.save()

    def start(self, day: str) -> None:
        if self.latest_day is None or day > self.latest_day:
            self.latest_day = day
        self.unfinished.add(day)
        self.save()

    def complete(self, day: str) -> None:
        self.unfinished.remove(day)
        self.save()


def saved_stories(snapshot: dict, day: str, zone: str, *, recovering: bool) -> tuple[list[feeds.Story], datetime | None]:
    """The stories a day's snapshot saved, and for a recovery its capture time.

    Raises KeyError, TypeError or ValueError for a snapshot a cycle must not
    run from. The cycle and the listing both read through here, so the listing
    cannot call a snapshot sound that recovery would refuse.
    """
    captured = None
    if recovering:
        captured = datetime.fromisoformat(snapshot["captured_at"])
        try:
            local = captured.tzinfo and captured.astimezone(ZoneInfo(zone)).date().isoformat()
        except OverflowError as e:  # a time at the edge of the date range has no day in this zone
            raise ValueError("snapshot capture is out of range") from e
        if local != day:
            raise ValueError("snapshot capture does not match its cycle day")
    rows = snapshot["stories"]
    if not isinstance(rows, list) or any(
        not isinstance(row, dict) or any(
            not isinstance(row.get(field), str)
            for field in ("id", "title", "link", "canonical_link", "summary", "source")
        ) for row in rows
    ):
        raise ValueError("invalid saved stories")
    for row in rows:
        published = row["published"]
        if published is not None and (not isinstance(published, str) or not published):
            raise ValueError("invalid saved publication date")
    stories = [feeds.from_dict(s) for s in rows]
    if any(story.published is not None and story.published.tzinfo is None for story in stories):
        raise ValueError("saved publication dates must include a timezone")
    return stories, captured


def unfinished_day(
    contract: Contract, store: S3Store, state: S3State, day: str, digest: str, artifact_sha: str,
) -> tuple[dict, list[str]]:
    """What an unfinished day holds, and the ids of its saved stories. It reads and never writes.

    A snapshot that is missing or damaged is reported for its day, so one
    damaged day does not hide the others. A read the store fails is raised: it
    says nothing about the snapshot, and an abandon that took it for damage
    would give the day up without recording its stories as seen.

    `unreadable` is any snapshot recovery would refuse for its shape. The ids
    are still returned wherever every row has one, so an abandon can record
    the stories of a day it cannot recover.
    """
    ids = None
    try:
        existing = store.get_json(f"snapshots/{day}.json")
    except StoreInvalid:
        snapshot = "unreadable"
    else:
        if existing is None:
            snapshot = "missing"
        else:
            saved, _ = existing
            rows = saved.get("stories")
            if isinstance(rows, list) and all(isinstance(r, dict) and isinstance(r.get("id"), str) for r in rows):
                ids = [row["id"] for row in rows]
            try:
                saved_stories(saved, day, contract.config.run.timezone, recovering=True)
            except (KeyError, TypeError, ValueError):
                snapshot = "unreadable"
            else:
                current = (saved.get("version"), saved.get("contract_sha256"), saved.get("artifact_sha256")) == (1, digest, artifact_sha)
                snapshot = "current" if current else "other contract or release"
    return {
        "day": day, "snapshot": snapshot, "stories": None if ids is None else len(ids),
        "paid_steps": sorted(k for k, record in state.keys.items() if isinstance(record, dict) and record.get("day") == day),
        "drafts": [k for k in store.list_keys(f"drafts/{day}/") if not k.endswith("/README.md")],
    }, ids or []


def list_unfinished(contract: Contract, store: S3Store, *, artifact_sha: str = "local") -> dict:
    """Every unfinished day and what it holds, so an operator can look before resuming or abandoning one."""
    state, cycles, digest = S3State(store), CycleStatus(store), contract_digest(contract)
    return {
        "status": "listed",
        "unfinished": [
            unfinished_day(contract, store, state, day, digest, artifact_sha)[0] for day in sorted(cycles.unfinished)
        ],
    }


def abandon_day(contract: Contract, store: S3Store, *, day: str, request_id: str, artifact_sha: str = "local") -> dict:
    """Give up one unfinished day, on the record, so later cycles can run.

    The day's saved stories are recorded as seen under that day, so a day that
    failed before judging them does not hand them to the next one. An earlier
    date that had expired is moved up to the day: the story was selected again
    because of it, and left alone it would be selected again tomorrow. An
    earlier date the seen rule still counts is kept, because it was written
    after the snapshot and recovery refuses the day for it; moving it would
    let that recovery run. A later date is kept. Recording is also why the
    newest unfinished day goes first, as it does in recovery: stories recorded
    as seen on an older day would shut a newer day that saved them out of
    recovery. Where state.json is missing nothing is recorded: a new one would
    hold no ledger, and recovery, which refuses a day whose ledger is gone,
    would then run and pay again. The day's ledger, snapshot and drafts are
    left as they are. The marker is cleared last: a day is never given up
    without its report.
    """
    day = cycle_day(day)
    state, cycles, digest = S3State(store), CycleStatus(store), contract_digest(contract)
    if day not in cycles.unfinished:
        raise StoreError(f"{day} is not an unfinished cycle; nothing was abandoned")
    if max(cycles.unfinished) != day:
        raise StoreError(f"unfinished cycle {max(cycles.unfinished)} is newer than {day}; resume or abandon it first")
    held, ids = unfinished_day(contract, store, state, day, digest, artifact_sha)
    today, window = date.fromisoformat(day), max(contract.config.feed.skip_seen_days, 1)
    stale = [
        i for i in ids
        if i not in state.seen or (today - date.fromisoformat(state.seen[i])).days >= window
    ]
    if stale and state.etag is not None:
        state.seen.update(dict.fromkeys(stale, day))
        state.save()
    result = {
        "status": "abandoned", "request_id": request_id, **held,
        "contract_sha256": digest, "artifact_sha256": artifact_sha,
    }
    put_run_report(store, f"runs/{day}/{request_id}", result)
    cycles.complete(day)
    return result


def contract_digest(contract: Contract) -> str:
    cfg = asdict(contract.config)
    cfg["output"].pop("drafts_dir")
    cfg["run"].pop("state_file")
    cfg["provider"].pop("profile")
    material = {
        "config": cfg, "guardrails": contract.guardrails, "shared": contract.shared,
        "personas": {p.name: asdict(p) for p in contract.enabled_personas()},
    }
    return hashlib.sha256(json.dumps(material, sort_keys=True).encode()).hexdigest()


def validate_private_contract(contract: Contract) -> None:
    cfg = contract.config
    # This contract runs on AWS compute under the worker's task role, which is
    # what an empty bedrock profile means; preflight refuses one anywhere else.
    # Packaging validates it on a workstation, so the context is declared here
    # rather than read from the local environment.
    problems = preflight(contract, {"AWS_EXECUTION_ENV": "opinion-gallery-aws-worker"})
    if cfg.provider.kind != "bedrock" or cfg.provider.profile:
        problems.append("AWS worker requires bedrock with an empty profile; it uses its task role")
    if cfg.output.github.repo:
        problems.append("AWS worker requires an empty output.github.repo")
    if not cfg.personas.editorial_gate or any(p.threshold(cfg.personas.draft_threshold) != 5 for p in contract.enabled_personas()):
        problems.append("AWS worker requires threshold 5 and the editorial gate")
    if problems:
        raise ValueError("; ".join(problems))


class DeadlineLLM:
    def __init__(self, model: Any, context: Any, timeout_s: int) -> None:
        self.model, self.context = model, context
        self.reserve_ms = (3 * (timeout_s + 10) + 60) * 1000

    @property
    def usage(self) -> list[dict]:
        return getattr(self.model, "usage", [])

    def complete(self, *args, **kwargs) -> str:
        if self.context and self.context.get_remaining_time_in_millis() < self.reserve_ms:
            raise LLMError("insufficient invocation time; resume from checkpoints on retry")
        return self.model.complete(*args, **kwargs)


def cloud_cycle(
    contract: Contract, store: S3Store, *, request_id: str,
    now: datetime | None = None, artifact_sha: str = "local", resume_day: str | None = None,
    llm_factory: Callable = build_llm, fetch: feeds.Fetcher | None = None, context: Any = None,
) -> dict:
    contract = copy.deepcopy(contract)
    validate_private_contract(contract)
    now = now or datetime.now(timezone.utc)
    day = cycle_day(resume_day) if resume_day is not None else now.astimezone(ZoneInfo(contract.config.run.timezone)).date().isoformat()
    state = S3State(store)
    cycles = CycleStatus(store)
    blocked = sorted(d for d in cycles.unfinished if d != day and (resume_day is None or d > day))
    if blocked:
        raise StoreError(f"unfinished cycle {blocked[0]}; manually resume that saved day before starting {day}")
    if resume_day is None and cycles.latest_day is not None and day < cycles.latest_day:
        raise StoreError(f"cycle day {day} is older than latest started day {cycles.latest_day}")
    digest = contract_digest(contract)
    # The worker files no issue. A restored state can carry issue records, and the run drops a story
    # that has one from an earlier day.
    filed = Ledger(state=state, day=date.fromisoformat(day)).filed_on_an_earlier_day()
    snapshot_key = f"snapshots/{day}.json"
    existing = store.get_json(snapshot_key)
    if existing:
        snapshot, _ = existing
        if snapshot.get("version") != 1 or snapshot.get("contract_sha256") != digest or snapshot.get("artifact_sha256") != artifact_sha:
            raise StoreError(f"snapshot for {day} belongs to a different contract or release; do not silently redo it")
        try:
            stories, captured = saved_stories(
                snapshot, day, contract.config.run.timezone, recovering=resume_day is not None,
            )
        except (KeyError, TypeError, ValueError) as e:
            raise StoreError("invalid feed snapshot; restore a known-good version") from e
        now = captured or now
    else:
        if resume_day is not None:
            raise StoreError(f"missing snapshot for {day}; manual recovery cannot fetch new inputs")
        cycles.record_day(day)
        stories, errors = feeds.fetch_all(
            contract.config.feed.sources, fetch=fetch or feeds.http_fetch,
            summary_chars=contract.config.feed.summary_chars,
        )
        if errors:
            raise RuntimeError(f"feed snapshot incomplete ({len(errors)} failed sources); no model work started")
        stories = feeds.select(
            stories, now=now, seen=state.seen, selection_day=datetime.fromisoformat(day).date(),
            lookback_hours=contract.config.feed.lookback_hours,
            skip_seen_days=contract.config.feed.skip_seen_days, max_stories=contract.config.feed.max_stories,
            filed=filed,
        )
        store.put_json(snapshot_key, {
            "version": 1, "captured_at": now.isoformat(), "contract_sha256": digest,
            "artifact_sha256": artifact_sha, "stories": [feeds.to_dict(s) for s in stories],
        }, create=True)
    if resume_day is not None and stories and state.etag is None:
        raise StoreError(f"missing state.json for {day}; restore the saved ledger before recovery")
    kind = "unfinished" if day in cycles.unfinished else "saved"
    if any(
        feeds.seen_on_an_earlier_day(story, state.seen, date.fromisoformat(day), contract.config.feed.skip_seen_days)
        for story in stories
    ):
        raise StoreError(
            f"{kind} cycle {day} has saved stories excluded by changed seen dates; "
            "inspect the ledger and restore consistent state before recovery"
        )
    # Selection kept filed stories out of the snapshot, so one found here was filed in the state since.
    if any(story.id in filed for story in stories):
        raise StoreError(
            f"{kind} cycle {day} has saved stories excluded by an issue filed on an earlier day; "
            "inspect the ledger and restore consistent state before recovery"
        )
    cycles.start(day)
    model = DeadlineLLM(llm_factory(contract.config.provider, ""), context, contract.config.provider.timeout_s)
    with tempfile.TemporaryDirectory(prefix="opinion-gallery-") as folder:
        drafts_dir = Path(folder) / "drafts"
        contract.config.output.drafts_dir = str(drafts_dir)
        report = run_cycle(
            contract, model, env={}, now=now, issues=False, state_store=state, input_stories=stories,
        )
        draft_keys = []
        for path in sorted(drafts_dir.rglob("*.md")):
            key = "drafts/" + path.relative_to(drafts_dir).as_posix()
            store.put_markdown(key, path.read_text(encoding="utf-8"))
            if path.name != "README.md":
                draft_keys.append(key)
        result = {
            "status": "failed" if report.failures or report.feed_errors else "ok",
            "day": day, "stories": len(report.stories), "flags": len(report.flagged),
            "admitted": len(report.admitted),
            "drafts": draft_keys, "failures": report.failures + report.feed_errors,
            "model_responses": len(model.usage), "usage": model.usage,
            "contract_sha256": digest, "artifact_sha256": artifact_sha,
        }
        stem = put_run_report(store, f"runs/{day}/{request_id}", {
            **result, "triages": [asdict(t) for t in report.triages],
            "stories": [feeds.to_dict(s) for s in report.stories],
        })
        store.put_markdown(f"{stem}.md", format_report(report, contract))
    if result["status"] != "ok":
        raise RuntimeError("cycle failed; durable run report contains the step failures")
    cycles.complete(day)
    return result


def handler(event: dict, context: Any) -> dict:
    import boto3

    recovery = [key for key in ("resume_day", "abandon_day", "list_unfinished") if key in event] if isinstance(event, dict) else []
    if not isinstance(event, dict) or set(event) - {"kind", "scheduled_at", *recovery} or event.get("kind", "manual") not in {"daily", "manual", "probe"}:
        raise ValueError("unsupported event; input cannot override contract, feeds, model or delivery")
    if recovery:
        if event.get("kind", "manual") != "manual" or len(recovery) > 1:
            raise ValueError("resume_day, abandon_day and list_unfinished are for manual events, one at a time")
        if recovery == ["list_unfinished"]:
            if event["list_unfinished"] is not True:
                raise ValueError("list_unfinished must be true")
        else:
            cycle_day(event[recovery[0]])
    now = datetime.now(timezone.utc)
    if event.get("scheduled_at"):
        scheduled = datetime.fromisoformat(event["scheduled_at"].replace("Z", "+00:00"))
        if scheduled.tzinfo is None or not -300 <= (now - scheduled).total_seconds() <= 3600:
            raise ValueError("scheduled event is stale or has an invalid timestamp")
        now = scheduled
    contract = load_contract(Path(os.environ.get("LAMBDA_TASK_ROOT", ".")) / "contract")
    contract.config.provider.profile = ""
    contract.config.provider.region = os.environ["AWS_REGION"]
    contract.config.provider.model = os.environ["MODEL_ID"]
    if event.get("kind") == "probe":
        validate_private_contract(contract)
        model = build_llm(contract.config.provider, "")
        model.complete("Reply with the single word OK.", "Connectivity check.", max_tokens=256)
        return {"status": "ok", "model": contract.config.provider.model, "usage": model.usage}
    store = S3Store(boto3.client("s3"), os.environ["PRIVATE_BUCKET"], os.environ["EXPECTED_ACCOUNT_ID"])
    # The listing holds the lease too, so a cycle still running is never shown as unfinished.
    with DynamoLease(boto3.client("dynamodb"), os.environ["LEASE_TABLE"],
                     context.aws_request_id, context.get_remaining_time_in_millis()):
        if "list_unfinished" in event:
            result = logged = list_unfinished(contract, store, artifact_sha=os.environ["ARTIFACT_SHA256"])
        elif "abandon_day" in event:
            result = logged = abandon_day(
                contract, store, day=event["abandon_day"], request_id=context.aws_request_id,
                artifact_sha=os.environ["ARTIFACT_SHA256"],
            )
        else:
            result = cloud_cycle(
                contract, store, request_id=context.aws_request_id, now=now, context=context,
                artifact_sha=os.environ["ARTIFACT_SHA256"], resume_day=event.get("resume_day"),
            )
            logged = {k: result[k] for k in ("status", "day", "stories", "flags", "admitted", "drafts", "model_responses")}
    print(json.dumps(logged))
    return result
