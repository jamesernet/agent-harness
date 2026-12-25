"""What a rerun may and may not repeat.

Three rules, one per defect in #60. A step that only costs tokens may be redone.
An effect the world can see may not. A record the loader cannot read is redone
rather than raised.
"""

import json
from datetime import timedelta

from conftest import NOW, file_fetch

from opinion_gallery.llm import FakeLLM
from opinion_gallery.run import run_cycle

ENV: dict[str, str] = {}
CALLS_PER_CYCLE = 13  # 3 triage + 5 drafts + 4 debate replies + 1 merge, on the fixture set


def _gh():
    seen = []

    def runner(argv):
        seen.append(argv)
        return f"https://github.com/example/repo/issues/{len(seen)}\n"

    runner.seen = seen
    return runner


def test_force_regenerates_the_content_but_never_files_a_second_issue(contract, fake_replies, tmp_path):
    """--force means redo the thinking, not duplicate the paperwork."""
    gh = _gh()
    first = run_cycle(contract, FakeLLM(fake_replies), env=ENV, now=NOW, fetch=file_fetch, gh_runner=gh)
    filed = {r.story.id: r.issue.url for r in first.results if r.issue}
    assert len(filed) == 3 and len(gh.seen) == 3

    llm = FakeLLM(fake_replies)
    forced = run_cycle(contract, llm, env=ENV, now=NOW, fetch=file_fetch, gh_runner=gh, force=True)

    assert len(llm.calls) == CALLS_PER_CYCLE, "force must redo every model call"
    assert len(gh.seen) == 3, "force must not file a second issue for a story it already filed"
    assert {r.story.id: r.issue.url for r in forced.results if r.issue} == filed


def test_report_only_sees_exactly_what_a_real_run_would_see(contract, fake_replies, tmp_path):
    """A preview that reports stories a real run would skip cannot be used to tune a persona."""
    run_cycle(contract, FakeLLM(fake_replies), env=ENV, now=NOW, fetch=file_fetch, gh_runner=_gh())

    llm = FakeLLM(fake_replies)
    preview = run_cycle(
        contract, llm, env=ENV, now=NOW + timedelta(days=1), fetch=file_fetch, gh_runner=_gh(), report_only=True
    )

    assert preview.stories == [], "every story was seen yesterday, inside skip_seen_days"
    assert llm.calls == [], "a preview of nothing must cost nothing"


def test_a_story_judged_again_after_its_seen_date_expired_is_kept_out_for_the_window(contract, fake_replies, tmp_path):
    """#621: a judged story is kept out for skip_seen_days from the latest day it
    was judged, not from the first, so an expired date does not let it back in daily."""
    run_cycle(contract, FakeLLM(fake_replies), env=ENV, now=NOW, fetch=file_fetch, gh_runner=_gh())
    path = tmp_path / "state.json"
    data = json.loads(path.read_text())
    expired = (NOW - timedelta(days=30)).date().isoformat()
    data["seen"] = dict.fromkeys(data["seen"], expired)
    path.write_text(json.dumps(data))

    run_cycle(contract, FakeLLM(fake_replies), env=ENV, now=NOW, fetch=file_fetch, gh_runner=_gh())
    assert set(json.loads(path.read_text())["seen"].values()) == {NOW.date().isoformat()}

    llm = FakeLLM(fake_replies)
    preview = run_cycle(
        contract, llm, env=ENV, now=NOW + timedelta(days=1), fetch=file_fetch, gh_runner=_gh(), report_only=True
    )
    assert preview.stories == [], "every story was judged again yesterday, inside skip_seen_days"
    assert llm.calls == []


def _expire_seen(tmp_path):
    path = tmp_path / "state.json"
    data = json.loads(path.read_text())
    data["seen"] = dict.fromkeys(data["seen"], (NOW - timedelta(days=30)).date().isoformat())
    path.write_text(json.dumps(data))


def test_a_story_filed_on_an_earlier_day_is_never_judged_or_filed_again(contract, fake_replies, tmp_path):
    """#643: one issue per story, ever. Once its seen date has expired, a story
    that already has an issue stays out of selection, so it costs no model call
    and files no second issue. The stories never filed come back as before."""
    gh = _gh()
    first = run_cycle(contract, FakeLLM(fake_replies), env=ENV, now=NOW, fetch=file_fetch, gh_runner=gh)
    filed = {r.story.id for r in first.results if r.issue}
    assert len(filed) == 3 and len(gh.seen) == 3
    _expire_seen(tmp_path)

    later = run_cycle(
        contract, FakeLLM(fake_replies), env=ENV, now=NOW + timedelta(days=1), fetch=file_fetch, gh_runner=gh
    )

    assert {s.id for s in later.stories} == {s.id for s in first.stories} - filed
    assert len(gh.seen) == 3, "a story already filed must not be filed again on a later day"


def test_a_story_a_scheduler_hands_in_is_kept_out_once_filed_on_an_earlier_day(contract, fake_replies, tmp_path):
    """#643: saved stories a scheduler hands back are held to the same rule."""
    first = run_cycle(contract, FakeLLM(fake_replies), env=ENV, now=NOW, fetch=file_fetch, gh_runner=_gh())
    filed = {r.story.id for r in first.results if r.issue}
    _expire_seen(tmp_path)

    later = run_cycle(
        contract, FakeLLM(fake_replies), env=ENV, now=NOW + timedelta(days=1), fetch=file_fetch,
        gh_runner=_gh(), input_stories=first.stories, report_only=True,
    )

    assert filed and {s.id for s in later.stories} == {s.id for s in first.stories} - filed


def test_a_story_drafted_with_issues_off_comes_back_after_its_seen_window(contract, fake_replies, tmp_path):
    """#643: only a filed issue keeps a story out. A piece written to disk alone
    leaves the story under the ordinary seen window."""
    first = run_cycle(contract, FakeLLM(fake_replies), env=ENV, now=NOW, fetch=file_fetch, issues=False)
    assert first.results and not any(r.issue for r in first.results)
    _expire_seen(tmp_path)

    later = run_cycle(
        contract, FakeLLM(fake_replies), env=ENV, now=NOW + timedelta(days=1), fetch=file_fetch, report_only=True
    )

    assert {s.id for s in later.stories} == {s.id for s in first.stories}


def test_a_record_the_loader_cannot_read_is_redone_not_raised(contract, fake_replies, tmp_path):
    """A state file written by an older shape of this package must not stop a run."""
    run_cycle(contract, FakeLLM(fake_replies), env=ENV, now=NOW, fetch=file_fetch, gh_runner=_gh())

    path = tmp_path / "state.json"
    data = json.loads(path.read_text())
    rewritten = 0
    for key, record in list(data["keys"].items()):
        if "triage" in key:
            data["keys"][key] = {"written_by": "a shape this version does not know"}
            rewritten += 1
    assert rewritten, "expected triage records to rewrite"
    path.write_text(json.dumps(data))

    llm = FakeLLM(fake_replies)
    report = run_cycle(contract, llm, env=ENV, now=NOW, fetch=file_fetch, gh_runner=_gh())

    assert report.failures == []
    assert len(llm.calls) >= rewritten, "the unreadable records must be redone"
    assert report.results, "the run must still produce its pieces"


def test_same_local_day_reuses_work_when_utc_date_is_different(contract, fake_replies):
    contract.config.run.timezone = "America/Los_Angeles"
    first = run_cycle(contract, FakeLLM(fake_replies), env=ENV, now=NOW, fetch=file_fetch, issues=False)
    assert first.day.isoformat() != NOW.date().isoformat()
    llm = FakeLLM({})  # any uncached step would fail
    second = run_cycle(contract, llm, env=ENV, now=NOW, fetch=file_fetch, issues=False)
    assert [s.id for s in second.stories] == [s.id for s in first.stories]
    assert len(second.results) == len(first.results) and not second.failures
    assert not llm.calls
