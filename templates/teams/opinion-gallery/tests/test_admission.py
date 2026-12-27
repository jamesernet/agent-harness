import json

import pytest

from opinion_gallery import admission
from opinion_gallery.llm import FakeLLM


def test_triage_applies_runtime_rules(contract, stories):
    skeptic = contract.personas["skeptic"]
    a, b, c = stories[0], stories[1], stories[2]
    reply = json.dumps(
        {
            "stories": [
                {"id": a.id, "section": "science", "stance": 5, "reason": "r"},
                {"id": b.id, "section": "LOCAL", "stance": 5, "reason": "weight 0 section"},
                {"id": "nope", "section": "SCIENCE", "stance": 5, "reason": "unknown id"},
                {"id": a.id, "section": "SCIENCE", "stance": 1, "reason": "duplicate id ignored"},
                {"id": c.id, "section": "MARKETS", "stance": 3, "reason": "unknown section"},
            ]
        }
    )
    fake = FakeLLM({"triage": [reply]})
    out = admission.admit(fake, contract, [skeptic], stories[:3], cap=0).triages
    by_id = {t.story_id: t for t in out}
    assert by_id[a.id].stance == 5 and by_id[a.id].section == "SCIENCE" and by_id[a.id].flagged
    assert by_id[b.id].stance == 2 and not by_id[b.id].flagged  # capped by weight 0
    assert by_id[c.id].section == "BUSINESS"  # unknown section -> first declared
    assert len(out) == 3 and "nope" not in by_id
    assert fake.calls[0].system.startswith("<!-- opinion_gallery:task=triage persona=skeptic -->")
    assert "<<<ITEM" in fake.calls[0].user and "ITEM>>>" in fake.calls[0].user


def test_persona_threshold_override(contract, stories):
    strategist = contract.personas["strategist"]
    strategist.draft_threshold = 5
    reply = json.dumps({"stories": [{"id": stories[0].id, "section": "POLICY", "stance": 4, "reason": "r"}]})
    out = admission.admit(FakeLLM({"triage": [reply]}), contract, [strategist], stories[:1], cap=0).triages
    assert not out[0].flagged



def test_cap_orders_by_stance_then_weight_and_leaves_over_cap_flags(contract, stories):
    persona = contract.personas['skeptic']
    persona.sections = {'SCIENCE': 3, 'BUSINESS': 1}
    rows = [
        {'id': story.id, 'section': section, 'stance': stance, 'reason': 'Concrete fact.'}
        for story, section, stance in zip(stories[:4], ['BUSINESS', 'BUSINESS', 'SCIENCE', 'SCIENCE'], [4, 5, 4, 3])
    ]
    result = admission.admit(FakeLLM({'triage': [json.dumps({'stories': rows})]}), contract, [persona], stories[:4], cap=2)
    assert [t.story_id for t in result.candidates] == [stories[1].id, stories[2].id]
    assert [t.outcome for t in result.triages] == ['over_cap', 'drafts', 'drafts', None]
    assert [t.flagged for t in result.triages] == [True, True, True, False]


@pytest.mark.parametrize("change", [{"in_lane": False}, {"material": False}, {"supported": False}, {"adds_value": False}, {"reason": " "}, {}])
def test_editorial_check_decides_admission_without_erasing_threshold_flags(contract, stories, change):
    contract.config.personas.editorial_gate = True
    rows = [{"id": s.id, "section": "SCIENCE", "stance": 5, "reason": "Strong opinion."} for s in stories[:2]]
    check = {"in_lane": True, "material": True, "supported": True, "adds_value": True, "reason": "Concrete claim and source fact."}
    check.update(change)
    fake = FakeLLM({"triage": [json.dumps({"stories": rows})], "qualify": [json.dumps(check)]})
    result = admission.admit(fake, contract, [contract.personas["skeptic"]], stories[:2], cap=1)
    expected = "declined" if change else "drafts"
    assert [t.outcome for t in result.triages] == [expected, "over_cap"]
    assert all(t.flagged for t in result.triages)
    assert len(result.candidates) == (0 if change else 1)
    assert result.triages[0].admission_reason == check["reason"]
    assert len(fake.calls) == 2  # cap before check; a decline never backfills
    assert "stance" not in fake.calls[1].user and "<<<ITEM" in fake.calls[1].user


def test_run_reports_declines_and_over_cap_as_threshold_flags(contract, stories):
    from conftest import NOW
    from opinion_gallery.run import format_report, run_cycle

    contract.config.personas.enabled = ['skeptic']
    contract.config.personas.editorial_gate = True
    contract.config.personas.max_drafts_per_persona = 1
    rows = [{'id': s.id, 'section': 'SCIENCE', 'stance': 5, 'reason': 'Strong opinion.'} for s in stories[:2]]
    check = {'in_lane': False, 'material': True, 'supported': True, 'adds_value': True, 'reason': 'Outside lane.'}
    fake = FakeLLM({'triage': [json.dumps({'stories': rows})], 'qualify': [json.dumps(check)]})
    report = run_cycle(contract, fake, env={}, now=NOW, issues=False, input_stories=stories[:2])
    assert len(report.flagged) == 2 and not report.admitted
    assert [t.outcome for t in report.triages] == ['declined', 'over_cap']
    assert 'Threshold flags: 2. Admitted: 0.' in format_report(report, contract)
    assert not report.results and not report.failures


@pytest.mark.parametrize('response', [None, 'not json {', json.dumps({'in_lane': 'true'})])
def test_failed_or_malformed_editorial_check_keeps_the_flag_but_admits_nothing(contract, stories, response):
    contract.config.personas.editorial_gate = True
    rows = [{'id': stories[0].id, 'section': 'SCIENCE', 'stance': 5, 'reason': 'Strong opinion.'}]
    replies = {'triage': [json.dumps({'stories': rows})]}
    if response is not None:
        replies['qualify'] = [response]
    result = admission.admit(FakeLLM(replies), contract, [contract.personas['skeptic']], stories[:1], cap=1)
    assert result.triages[0].flagged and result.triages[0].outcome == 'check_failed'
    assert result.triages[0].error and not result.candidates


def test_candidates_are_ordered_across_personas_and_keep_input_order_on_equal_scores(contract, stories):
    personas = [contract.personas[n] for n in ['operator', 'skeptic', 'strategist']]
    for persona, weight in zip(personas, [1, 3, 3]):
        persona.sections = {'SCIENCE': weight}
    rows = [{'id': s.id, 'section': 'SCIENCE', 'stance': 5, 'reason': 'Strong opinion.'} for s in stories[:2]]
    result = admission.admit(FakeLLM({'triage': [json.dumps({'stories': rows})]}), contract, personas, stories[:2], cap=None)
    assert [(t.persona, t.story_id) for t in result.candidates] == [
        (p, s.id) for p in ['skeptic', 'strategist', 'operator'] for s in stories[:2]
    ]


def test_legacy_cached_triage_check_and_draft_replay_without_model_calls(contract, stories):
    from pathlib import Path
    from conftest import NOW
    from opinion_gallery.state import State
    from opinion_gallery.run import run_cycle

    contract.config.personas.enabled = ['skeptic']
    contract.config.personas.editorial_gate = True
    story = stories[0]
    # Literal pre-admission payloads: no outcome or editorial metadata fields.
    values = {
        'triage-skeptic': [{'persona': 'skeptic', 'story_id': story.id, 'section': 'SCIENCE',
                            'stance': 5, 'reason': 'Strong opinion.', 'weight': 3, 'flagged': True}],
        f'qualify-skeptic-{story.id}': {'in_lane': True, 'material': True, 'supported': True,
                                     'adds_value': True, 'reason': 'Concrete fact.'},
        f'draft-skeptic-{story.id}': {'persona': 'skeptic', 'story_id': story.id, 'section': 'SCIENCE',
                                   'stance': 5, 'reason': 'Strong opinion.', 'body': '# Cached draft'},
    }
    day = NOW.date().isoformat()
    state = State(path=Path(contract.config.run.state_file))
    for key, value in values.items():
        state.set(f'{key}-{day}', {'v': 1, 'day': day, 'external': False, 'value': value})
    state.save()
    fake = FakeLLM({})
    report = run_cycle(contract, fake, env={}, now=NOW, issues=False, input_stories=[story])
    assert len(report.results) == len(report.admitted) == 1
    assert report.results[0].outcome.drafts[0].body == '# Cached draft'
    assert not fake.calls and not report.failures


def test_triage_records_which_way_a_persona_feels(contract, stories):
    skeptic = contract.personas["skeptic"]
    a, b, c, d = stories[:4]
    rows = [
        {"id": a.id, "section": "SCIENCE", "stance": 5, "direction": "objects", "reason": "r"},
        {"id": b.id, "section": "SCIENCE", "stance": 4, "direction": "agrees", "reason": "r"},
        {"id": c.id, "section": "SCIENCE", "stance": 3, "direction": "mixed", "reason": "no settled opinion"},
        {"id": d.id, "section": "LOCAL", "stance": 5, "direction": "mixed", "reason": "weight 0 section"},
    ]
    fake = FakeLLM({"triage": [json.dumps({"stories": rows})]})
    out = admission.admit(fake, contract, [skeptic], stories[:4], cap=0).triages
    # Below stance 4 there is no opinion to point either way, including a stance the runtime capped.
    assert [t.direction for t in out] == ["objects", "agrees", None, None]
    # The prompt says what the word is measured against, and asks for nothing below an opinion.
    assert "agrees if you are for the action, decision or claim the item is about, objects if you are against it" in fake.calls[0].user
    assert "Below stance 4, leave `direction` out." in fake.calls[0].user


@pytest.mark.parametrize("threshold", [3, 5])
def test_a_direction_follows_the_stance_and_not_the_draft_threshold(contract, stories, threshold):
    # Both shipped contracts draft at 5. A stance of 4 is still an opinion there, and a 3 never is.
    contract.config.personas.draft_threshold = threshold
    skeptic = contract.personas["skeptic"]
    rows = [
        {"id": stories[0].id, "section": "SCIENCE", "stance": 4, "direction": "agrees", "reason": "r"},
        {"id": stories[1].id, "section": "SCIENCE", "stance": 3, "direction": "mixed", "reason": "r"},
    ]
    fake = FakeLLM({"triage": [json.dumps({"stories": rows})]})
    out = admission.admit(fake, contract, [skeptic], stories[:2], cap=0).triages
    assert [(t.stance, t.direction) for t in out] == [(4, "agrees"), (3, None)]


def test_a_missing_direction_is_unknown_and_never_fails_triage(contract, stories):
    skeptic = contract.personas["skeptic"]
    rows = [
        {"id": stories[0].id, "section": "SCIENCE", "stance": 5, "reason": "r"},
        {"id": stories[1].id, "section": "SCIENCE", "stance": 4, "direction": None, "reason": "r"},
    ]
    fake = FakeLLM({"triage": [json.dumps({"stories": rows})]})
    out = admission.admit(fake, contract, [skeptic], stories[:2], cap=0).triages
    assert [t.direction for t in out] == [None, None] and all(t.flagged for t in out)
    assert len(fake.calls) == 1


def test_a_direction_outside_the_three_words_reads_as_unknown(contract, stories):
    skeptic = contract.personas["skeptic"]
    rows = [
        {"id": stories[0].id, "section": "SCIENCE", "stance": 5, "direction": "furious", "reason": "r"},
        {"id": stories[1].id, "section": "SCIENCE", "stance": 5, "direction": 7, "reason": "r"},
        # A precaution: Anthropic's structured-outputs documentation says enum capitalisation is not kept on every model.
        {"id": stories[2].id, "section": "SCIENCE", "stance": 5, "direction": " Objects ", "reason": "r"},
    ]
    fake = FakeLLM({"triage": [json.dumps({"stories": rows})]})
    out = admission.admit(fake, contract, [skeptic], stories[:3], cap=0).triages
    assert [t.direction for t in out] == [None, None, "objects"]
    assert all(t.flagged for t in out) and len(fake.calls) == 1


def test_the_schema_declares_direction_as_a_nullable_enum_listed_last_and_not_required():
    from opinion_gallery import prompts

    # Anthropic's structured-outputs documentation gives `anyOf` with a null branch as the form for a nullable enum.
    # No call to the API was made to confirm it; this pins the form, not its acceptance.
    direction = prompts.TRIAGE_SCHEMA["properties"]["stories"]["items"]["properties"]["direction"]
    assert direction == {"anyOf": [{"type": "string", "enum": ["agrees", "objects", "mixed"]}, {"type": "null"}]}
    item = prompts.TRIAGE_SCHEMA["properties"]["stories"]["items"]
    assert "direction" not in item["required"]
    # The same documentation says to list an optional property after every required one.
    assert list(item["properties"])[-1] == "direction"


def test_a_cached_triage_from_before_direction_reads_as_unknown(stories):
    row = {"persona": "skeptic", "story_id": stories[0].id, "section": "SCIENCE", "stance": 5, "reason": "r", "weight": 3, "flagged": True}
    [t] = admission._cached_triages([row], {stories[0].id: stories[0]})
    assert t.direction is None and t.stance == 5
