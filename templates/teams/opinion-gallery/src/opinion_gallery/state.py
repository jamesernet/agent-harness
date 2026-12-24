"""The state file: idempotency keys and seen stories."""

from __future__ import annotations

import json
import os
import tempfile
from dataclasses import dataclass, field
from datetime import date
from pathlib import Path
from typing import Any

VERSION = 1


@dataclass
class State:
    path: Path | None
    seen: dict[str, str] = field(default_factory=dict)
    keys: dict[str, Any] = field(default_factory=dict)

    @classmethod
    def load(cls, path: Path | None) -> "State":
        """A file this version does not recognise is treated as absent, so an
        unreadable store costs a repeat rather than the whole run."""
        if path is None or not Path(path).is_file():
            return cls(path=Path(path) if path else None)
        try:
            data = json.loads(Path(path).read_text(encoding="utf-8"))
        except json.JSONDecodeError:
            return cls(path=Path(path))
        if not isinstance(data, dict) or data.get("version") != VERSION:
            return cls(path=Path(path))
        return cls(path=Path(path), seen=dict(data.get("seen", {})), keys=dict(data.get("keys", {})))

    def save(self) -> None:
        if self.path is None:
            return
        self.path.parent.mkdir(parents=True, exist_ok=True)
        payload = {"version": VERSION, "seen": self.seen, "keys": self.keys}
        text = json.dumps(payload, indent=2, sort_keys=True) + "\n"
        # A killed scheduled run must not truncate the cache that prevents repeats.
        tmp = tempfile.NamedTemporaryFile(mode="w", encoding="utf-8", dir=self.path.parent, delete=False)
        temp_path = Path(tmp.name)
        try:
            with tmp:
                tmp.write(text)
                tmp.flush()
                os.fsync(tmp.fileno())
            os.replace(temp_path, self.path)
        finally:
            temp_path.unlink(missing_ok=True)

    def get(self, key: str) -> Any:
        return self.keys.get(key)

    def set(self, key: str, value: Any) -> None:
        self.keys[key] = value

    def mark_seen(self, ids: list[str], today: date) -> None:
        """Record the latest day each story was judged (#621). A date only moves
        forward: a recovery of an older day never moves a later one back."""
        for i in ids:
            recorded = self.seen.get(i)
            # An empty value reads as unseen, as the seen rule reads it, so it is
            # replaced rather than parsed.
            if not recorded or date.fromisoformat(recorded) < today:
                self.seen[i] = today.isoformat()
