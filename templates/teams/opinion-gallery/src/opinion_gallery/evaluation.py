"""Replay human-labelled stories through the real triage gate, without delivery or state."""

from __future__ import annotations

import hashlib
import json
import time
from dataclasses import dataclass
from datetime import datetime, timezone
from pathlib import Path

from . import pipeline, prompts
from .contract import Contract
from .feeds import Story, from_dict, to_dict
from .llm import LLM, LLMError


class EvaluationError(ValueError):
    """The case set cannot measure the configured personas."""


@dataclass
class Case:
    story: Story
    expected: dict[str, bool]
    rationale: str


def load_cases(path: Path, contract: Contract) -> list[Case]:
    try:
        raw = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError) as e:
        raise EvaluationError(f"cannot read cases: {e}") from None
    if not isinstance(raw, list) or not raw:
        raise EvaluationError("cases must be a non-empty JSON array")
    enabled = {p.name for p in contract.enabled_personas()}
    cases: list[Case] = []
    ids: set[str] = set()
    names: set[str] | None = None
    for i, row in enumerate(raw):
        if not isinstance(row, dict):
            raise EvaluationError(f"case {i}: expected an object")
        expected = row.get("expected")
        if not isinstance(expected, dict) or not expected or any(type(v) is not bool for v in expected.values()):
            raise EvaluationError(f"case {i}: expected must map persona names to booleans")
        if not set(expected) <= enabled:
            raise EvaluationError(f"case {i}: expected names a disabled or unknown persona")
        if names is not None and set(expected) != names:
            raise EvaluationError(f"case {i}: every case must label the same personas")
        names = set(expected)
        rationale = row.get("rationale")
        if not isinstance(rationale, str) or not rationale.strip():
            raise EvaluationError(f"case {i}: a human rationale is required")
        try:
            story = from_dict(row["story"])
            if not all(isinstance(v, str) and v.strip() for v in (story.id, story.title, story.summary, story.source)):
                raise ValueError("id, title, summary and source must be non-empty strings")
            if not isinstance(story.link, str) or not isinstance(story.canonical_link, str):
                raise ValueError("links must be strings")
        except (KeyError, TypeError, ValueError, AttributeError) as e:
            raise EvaluationError(f"case {i}: invalid story: {e}") from None
        if story.id in ids:
            raise EvaluationError(f"case {i}: duplicate story id {story.id}")
        ids.add(story.id)
        cases.append(Case(story, expected, rationale.strip()))
    return cases


def evaluate(llm: LLM, contract: Contract, cases: list[Case]) -> dict:
    """Labels never reach the model. Measure qualification before the daily draft cap."""
    started = time.monotonic()
    stories = [c.story for c in cases]
    rows: list[dict] = []
    for name in cases[0].expected:
        failure = ""
        try:
            triages = pipeline.triage_persona(llm, contract, contract.personas[name], stories)
        except LLMError as e:
            triages = []
            failure = str(e)
        by_id = {t.story_id: t for t in triages}
        for case in cases:
            t = by_id.get(case.story.id)
            error = failure or ("story not rated" if t is None or t.reason == "not rated" else "")
            actual = t.flagged if t is not None and not error else None
            admission = None
            if actual and contract.config.personas.editorial_gate:
                try:
                    admission = pipeline.qualify_candidate(llm, contract, contract.personas[name], case.story)
                    actual = admission.admitted
                except LLMError as e:
                    error, actual = str(e), None
            expected = case.expected[name]
            verdict = "error" if error else (
                "true_positive" if actual and expected else
                "false_positive" if actual else
                "false_negative" if expected else "true_negative"
            )
            rows.append({
                "persona": name, "story_id": case.story.id, "title": case.story.title,
                "expected": expected, "actual": actual, "verdict": verdict,
                "stance": t.stance if t else None, "reason": error or (admission.reason if admission else t.reason),
                "rationale": case.rationale,
            })
    counts = {key: sum(r["verdict"] == key for r in rows) for key in (
        "true_positive", "false_positive", "true_negative", "false_negative", "error",
    )}
    positive = counts["true_positive"] + counts["false_positive"]
    expected_positive = sum(r["expected"] for r in rows)
    fingerprints = {}
    for name in cases[0].expected:
        persona = contract.personas[name]
        parts = [prompts.system_prompt(contract, persona, "triage"), prompts.triage_user(stories, contract.config.feed.sections, persona)]
        if contract.config.personas.editorial_gate:
            parts += [prompts.system_prompt(contract, persona, "qualify")]
            parts += [prompts.qualification_user(story) for story in stories]
        fingerprints[name] = hashlib.sha256("\n\n".join(parts).encode()).hexdigest()
    return {
        "provider": contract.config.provider.kind,
        "model": contract.config.provider.model,
        "evaluated_at": datetime.now(timezone.utc).isoformat(),
        "elapsed_seconds": round(time.monotonic() - started, 3),
        "cases_sha256": hashlib.sha256(json.dumps([
            {"story": to_dict(c.story), "expected": c.expected, "rationale": c.rationale} for c in cases
        ], sort_keys=True).encode()).hexdigest(),
        "prompt_sha256": fingerprints,
        "usage": getattr(llm, "usage", None),
        "thresholds": {n: contract.personas[n].threshold(contract.config.personas.draft_threshold) for n in cases[0].expected},
        "editorial_gate": contract.config.personas.editorial_gate,
        "decisions": len(rows), **counts,
        "precision": counts["true_positive"] / positive if positive else None,
        "recall": counts["true_positive"] / expected_positive if expected_positive else None,
        "passed": not any(counts[k] for k in ("false_positive", "false_negative", "error")),
        "rows": rows,
    }


def format_evaluation(report: dict) -> str:
    lines = [
        f"Evaluation ({report['provider']} {report['model']}): {report['decisions']} persona/story decisions.",
        f"Unnecessary comments: {report['false_positive']}. Missed important stories: {report['false_negative']}. Errors: {report['error']}.",
        f"Correct comments: {report['true_positive']}. Correct silences: {report['true_negative']}.",
    ]
    for row in report["rows"]:
        if row["verdict"] in {"false_positive", "false_negative", "error"}:
            lines.append(f"{row['verdict']}: {row['persona']} / {row['title']}\n  model: {row['reason']}\n  expected: {row['rationale']}")
    lines.append("PASS" if report["passed"] else "FAIL")
    return "\n".join(lines) + "\n"
