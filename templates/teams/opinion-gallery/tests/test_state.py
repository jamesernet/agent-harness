import pytest

from opinion_gallery import state


def test_failed_atomic_replace_preserves_previous_state(tmp_path, monkeypatch):
    path = tmp_path / "state.json"
    store = state.State(path=path, keys={"already delivered": {"issue": 7}})
    store.save()
    before = path.read_bytes()
    store.keys["new step"] = "result"

    def fail_replace(source, destination):
        # The previous file remains intact right up to the atomic replacement.
        assert path.read_bytes() == before
        raise OSError("replacement failed")

    monkeypatch.setattr(state.os, "replace", fail_replace)
    with pytest.raises(OSError, match="replacement failed"):
        store.save()
    assert path.read_bytes() == before
    assert set(tmp_path.iterdir()) == {path}


def test_atomic_save_round_trips_complete_state(tmp_path):
    path = tmp_path / "nested" / "state.json"
    store = state.State(path=path, seen={"story": "2026-11-19"}, keys={"step": {"result": 1}})
    store.save()
    restored = state.State.load(path)
    assert restored.keys == store.keys and restored.seen == store.seen
    assert set(path.parent.iterdir()) == {path}


def test_marking_seen_records_the_latest_judged_day_and_never_moves_a_date_back():
    """#621: the seen record holds the latest day a story was judged, so an
    expired date moves up to today, while a later date (a recovery of an older
    day, or a clock behind the state) and a same-day date stay as they are."""
    from datetime import date

    store = state.State(path=None, seen={"expired": "2026-10-01", "later": "2026-11-10", "today": "2026-11-03"})
    store.mark_seen(["expired", "later", "today", "new"], date(2026, 11, 3))
    assert store.seen == {
        "expired": "2026-11-03", "later": "2026-11-10", "today": "2026-11-03", "new": "2026-11-03",
    }


def test_marking_seen_replaces_an_empty_value_instead_of_raising():
    """The seen rule reads an empty value as unseen and selects the story. Marking
    it seen must not raise after the run's paid work and before the save."""
    from datetime import date

    store = state.State(path=None, seen={"blank": "", "null": None})
    store.mark_seen(["blank", "null"], date(2026, 11, 3))
    assert store.seen == {"blank": "2026-11-03", "null": "2026-11-03"}
