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
