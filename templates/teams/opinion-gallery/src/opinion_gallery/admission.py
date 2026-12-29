"""Decide which personas draft which stories, before any drafting or debate."""

from __future__ import annotations

from dataclasses import dataclass, replace
from typing import Any, Callable

from . import prompts
from .contract import Contract, Persona
from .feeds import Story
from .llm import LLM, LLMError, LLMJsonError, complete_json


@dataclass
class Triage:
    persona: str
    story_id: str
    section: str
    stance: int
    reason: str
    weight: int = 0
    flagged: bool = False
    outcome: str | None = None  # drafts | over_cap | declined | check_failed
    admission_reason: str | None = None
    error: str | None = None
    direction: str | None = None  # agrees | objects | mixed; None is unknown, or a stance below an opinion


@dataclass
class Qualification:
    in_lane: bool
    material: bool
    supported: bool
    adds_value: bool
    reason: str

    @property
    def admitted(self) -> bool:
        return self.in_lane and self.material and self.supported and self.adds_value and bool(self.reason.strip())


@dataclass
class Admission:
    triages: list[Triage]
    candidates: list[Triage]
    complete: bool = True  # every supplied persona completed triage


def admit(
    llm: LLM, contract: Contract, personas: list[Persona], stories: list[Story], *,
    cap: int | None, once: Callable[..., Any] | None = None,
) -> Admission:
    """Threshold, cap, then check; declines never backfill the cap.

    Candidates are stable strongest-first (stance, then section weight), including
    across personas. No cap checks every flag in story order. The optional ledger-shaped hook
    owns persistence and triage failures; without it triage errors propagate.
    """
    call = once or (lambda kind, *parts, produce, **kwargs: produce())
    by_id = {s.id: s for s in stories}
    result = Admission([], [])
    for persona in personas:
        triages = call(
            "triage", persona.name,
            produce=lambda p=persona: _triage_persona(llm, contract, p, stories),
            decode=lambda rows: _cached_triages(rows, by_id),
            encode=lambda ts: [t.__dict__ for t in ts],
        )
        if triages is None:
            result.complete = False
            continue
        # Outcomes belong to this decision, never to a cached threshold rating.
        triages = [replace(t, outcome=None, admission_reason=None, error=None) for t in triages]
        result.triages.extend(triages)
        flags = sorted((t for t in triages if t.flagged), key=lambda t: (t.stance, t.weight), reverse=True)
        kept = [t for t in triages if t.flagged] if cap is None else flags[:cap]
        for flag in flags:
            flag.outcome = "drafts" if flag in kept else "over_cap"
        for flag in kept:
            if contract.config.personas.editorial_gate:
                try:
                    check = call(
                        "qualify", persona.name, flag.story_id,
                        produce=lambda p=persona, f=flag: _qualify_candidate(llm, contract, p, by_id[f.story_id]),
                        decode=lambda value: Qualification(**value),
                        encode=lambda value: value.__dict__,
                    )
                except LLMError as e:
                    check = None
                    flag.error = str(e)
                if check is None:
                    flag.outcome = "check_failed"
                    flag.error = flag.error or "editorial check failed; no draft"
                    continue
                flag.admission_reason = check.reason
                if not check.admitted:
                    flag.outcome = "declined"
                    continue
            result.candidates.append(flag)
    result.candidates.sort(key=lambda t: (t.stance, t.weight), reverse=True)
    return result


def prompt_text(contract: Contract, persona: Persona, stories: list[Story]) -> str:
    """Potential decision prompts, including checks only when the gate is on.

    Checks depend on triage results at runtime. Include every possible check here
    so fingerprints do not depend on model answers or the caller's draft cap.
    """
    parts = [prompts.system_prompt(contract, persona, "triage"),
             prompts.triage_user(stories, contract.config.feed.sections, persona)]
    if contract.config.personas.editorial_gate:
        parts += [prompts.system_prompt(contract, persona, "qualify")]
        parts += [prompts.qualification_user(story) for story in stories]
    return "\n\n".join(parts)


def _cached_triages(rows: list[dict], by_id: dict[str, Story]) -> list[Triage]:
    triages = [Triage(**row) for row in rows if row["story_id"] in by_id]
    # Older releases filled omitted answers with a silent "not rated" row.
    if (len(triages) != len(by_id) or {t.story_id for t in triages} != set(by_id)
            or any(t.reason == "not rated" for t in triages)):
        raise ValueError("cached triage is incomplete")
    return triages


def _triage_persona(llm: LLM, contract: Contract, persona: Persona, stories: list[Story]) -> list[Triage]:
    """One call: every story judged by one persona, with the runtime's rules applied."""
    cfg = contract.config
    by_id = {s.id: s for s in stories}

    def every_story_rated(data: dict) -> None:
        # An omission is asked about again in the same call, not filled in as silence.
        answered = {row.get("id") for row in data["stories"] if isinstance(row, dict)}
        missing = len(set(by_id) - answered)
        if missing:
            raise LLMJsonError(f"triage omitted {missing} of {len(by_id)} supplied stories; rate every one")

    data = complete_json(
        llm,
        prompts.system_prompt(contract, persona, "triage"),
        prompts.triage_user(stories, cfg.feed.sections, persona),
        prompts.TRIAGE_SCHEMA,
        max_tokens=cfg.provider.max_tokens.get("triage", 2048),
        check=every_story_rated,
    )
    threshold = persona.threshold(cfg.personas.draft_threshold)
    out: dict[str, Triage] = {}
    for row in data["stories"]:
        if row["id"] not in by_id or row["id"] in out:
            continue
        section = str(row["section"]).upper()
        if section not in cfg.feed.sections:
            section = cfg.feed.sections[0]
        weight = persona.weight(section)
        stance = int(row["stance"])
        if weight == 0:
            stance = min(stance, 2)
        # After the weight cap, so a stance the runtime lowered carries no direction either.
        # A missing or unrecognised word is unknown; a label never fails a persona's triage.
        direction = row.get("direction") if stance >= prompts.OPINION_STANCE else None
        # Compared without case, as a precaution: Anthropic's structured-outputs documentation says
        # enum capitalisation is not kept on every model.
        direction = direction.strip().lower() if isinstance(direction, str) else None
        if direction not in prompts.DIRECTIONS:
            direction = None
        out[row["id"]] = Triage(
            persona=persona.name,
            story_id=row["id"],
            section=section,
            stance=stance,
            reason=str(row["reason"]).strip(),
            weight=weight,
            flagged=stance >= threshold,
            direction=direction,
        )
    if len(out) != len(by_id):
        raise LLMError(f"triage omitted {len(by_id) - len(out)} of {len(by_id)} supplied stories")
    return [out[s.id] for s in stories]


def _qualify_candidate(llm: LLM, contract: Contract, persona: Persona, story: Story) -> Qualification:
    data = complete_json(
        llm,
        prompts.system_prompt(contract, persona, "qualify"),
        prompts.qualification_user(story),
        prompts.QUALIFICATION_SCHEMA,
        max_tokens=contract.config.provider.max_tokens.get("qualify", 12000),
    )
    return Qualification(**{key: data[key] for key in prompts.QUALIFICATION_SCHEMA["required"]})
