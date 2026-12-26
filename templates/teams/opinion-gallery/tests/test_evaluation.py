import json

import pytest

from opinion_gallery import cli, evaluation
from opinion_gallery.llm import FakeLLM, LLMError


def case(story, expected, rationale="Human decision; never model input."):
    return evaluation.Case(story, expected, rationale)


def reply(story, stance, section="SCIENCE"):
    return {"id": story.id, "section": section, "stance": stance, "reason": "Source fact and principle."}


def test_evaluation_counts_unnecessary_comments_and_misses_before_daily_cap(contract, stories):
    contract.config.personas.draft_threshold = 5
    contract.config.personas.max_drafts_per_persona = 1
    cases = [case(s, {"skeptic": wanted}) for s, wanted in zip(stories[:4], [True, False, True, False])]
    fake = FakeLLM({"triage:skeptic": [json.dumps({"stories": [
        reply(stories[0], 5), reply(stories[1], 5), reply(stories[2], 4), reply(stories[3], 0),
    ]})]})
    report = evaluation.evaluate(fake, contract, cases)
    assert [report[k] for k in ("true_positive", "false_positive", "false_negative", "true_negative", "error")] == [1, 1, 1, 1, 0]
    assert report["precision"] == report["recall"] == 0.5
    assert not report["passed"]
    assert len(fake.calls) == 1
    assert all(c.rationale not in fake.calls[0].user for c in cases)
    assert '"expected"' not in fake.calls[0].user


def test_missing_rating_is_an_error_even_when_human_expected_silence(contract, stories):
    report = evaluation.evaluate(FakeLLM({"triage": ['{"stories": []}']}), contract, [case(stories[0], {"skeptic": False})])
    assert report["error"] == 1 and report["true_negative"] == 0
    assert report["rows"][0]["actual"] is None and not report["passed"]


def test_provider_failure_does_not_count_as_a_quiet_day(contract, stories):
    def fail(system, user):
        raise LLMError("provider unavailable")

    report = evaluation.evaluate(FakeLLM(fail), contract, [case(stories[0], {"skeptic": False})])
    assert report["error"] == 1 and not report["passed"]
    assert "provider unavailable" in evaluation.format_evaluation(report)


def test_no_comments_has_undefined_precision_and_a_miss_is_visible(contract, stories):
    fake = FakeLLM({"triage": [json.dumps({"stories": [reply(stories[0], 0)]})]})
    report = evaluation.evaluate(fake, contract, [case(stories[0], {"skeptic": True})])
    assert report["precision"] is None and report["recall"] == 0
    assert report["false_negative"] == 1 and not report["passed"]


def _write_cases(path, stories):
    from opinion_gallery.feeds import to_dict

    raw = [{"story": to_dict(s), "expected": {"skeptic": False}, "rationale": "Routine."} for s in stories]
    path.write_text(json.dumps(raw))
    return raw


@pytest.mark.parametrize("defect", ["empty", "duplicate", "incomplete", "unknown", "non_boolean", "no_rationale", "bad_story"])
def test_bad_labels_are_refused_before_a_model_call(tmp_path, contract, stories, defect):
    path = tmp_path / "cases.json"
    raw = _write_cases(path, stories[:2])
    if defect == "empty":
        raw = []
    elif defect == "duplicate":
        raw[1]["story"]["id"] = raw[0]["story"]["id"]
    elif defect == "incomplete":
        raw[1]["expected"]["operator"] = False
    elif defect == "unknown":
        raw[0]["expected"] = {"absent": False}
    elif defect == "non_boolean":
        raw[0]["expected"]["skeptic"] = "false"
    elif defect == "no_rationale":
        raw[0]["rationale"] = ""
    else:
        raw[0]["story"]["id"] = None
    path.write_text(json.dumps(raw))
    with pytest.raises(evaluation.EvaluationError):
        evaluation.load_cases(path, contract)


def test_evaluate_cli_is_read_only_and_returns_failure_on_an_unnecessary_comment(tmp_path, contract, stories, monkeypatch, capsys):
    path = tmp_path / "cases.json"
    _write_cases(path, stories[:1])
    fake = FakeLLM({"triage": [json.dumps({"stories": [reply(stories[0], 5)]})]})
    monkeypatch.setattr(cli, "_llm", lambda *args: fake)
    monkeypatch.setattr(cli.feeds, "http_fetch", lambda *args: pytest.fail("evaluation must not fetch"))
    before = set(tmp_path.rglob("*"))
    code = cli.main(["evaluate", "--contract", str(contract.path), "--cases", str(path), "--json"])
    report = json.loads(capsys.readouterr().out)
    assert code == 1 and report["false_positive"] == 1
    assert set(tmp_path.rglob("*")) == before
    assert len(fake.calls) == 1 and "task=triage" in fake.calls[0].system


def test_evaluate_cli_returns_success_for_correct_silence(tmp_path, contract, stories, monkeypatch, capsys):
    path = tmp_path / "cases.json"
    _write_cases(path, stories[:1])
    fake = FakeLLM({"triage": [json.dumps({"stories": [reply(stories[0], 0)]})]})
    monkeypatch.setattr(cli, "_llm", lambda *args: fake)
    assert cli.main(["evaluate", "--contract", str(contract.path), "--cases", str(path)]) == 0
    assert "Correct silences: 1" in capsys.readouterr().out


def test_score_four_stays_out_of_the_review_queue_at_threshold_five(contract, stories, tmp_path):
    from conftest import NOW, file_fetch
    from opinion_gallery.run import run_cycle

    contract.config.personas.enabled = ["skeptic"]
    contract.config.personas.draft_threshold = 5
    fake = FakeLLM({"triage": [json.dumps({"stories": [reply(s, 4) for s in stories]})]})

    def no_issue(*args, **kwargs):
        pytest.fail("score 4 must not open an issue")

    report = run_cycle(contract, fake, env={}, now=NOW, fetch=file_fetch, gh_runner=no_issue)
    assert not report.results and not report.flagged and not report.failures
    assert len(fake.calls) == 1 and not (tmp_path / "drafts").exists()


@pytest.mark.parametrize('contract_name,expected', [
    ('starter', {
        'operator': '71b2a62b72d428b70be4bc7034ac6a6bcbc3e718c4e553115b82e25c5a6329b2',
        'skeptic': '4154934b56cfdff79171bea7b666364c1fc84dd6451c84e087488554004131c0',
        'builder': 'e7323cc6b7ddc481f56b8f1b0a2518433773e816c202acbbe75390ff961c9efd',
        'advocate': 'e4aaabc29b8e91c59dbd1e25fbef594627008868899f617da4b6046ed6d2f200',
        'strategist': '9f52c2e9f275465cabe580fbc1a0129f080178fbef64d66f88d92ea7441ce014',
    }),
    ('emergentlabs', {
        'operator': 'f0e28a8ae14179ee63e7d64d293090b124dc6ca0845ec230f31d3bb81b2d2d47',
        'skeptic': '31b6d7525d6c9249eefeb14f4068a35f5b74fb327235b228bb2b42bbde5caec6',
        'builder': '9e787643b4e3f023c2811f326415fc03efcafd7168f88b3bacd9682ea9c7959c',
        'strategist': 'f177b6bbf1bf40984ced5b802f954c3d97764ec8d9231059652e2d22a2431bd8',
    }),
])
def test_shipped_contract_prompt_fingerprints_survive_admission_extraction(contract_name, expected):
    import hashlib
    from conftest import FIXTURES, ROOT
    from opinion_gallery import admission
    from opinion_gallery.contract import load_contract
    from opinion_gallery.feeds import from_dict

    # Captured from evaluation's original prompt assembly before extraction.
    # Recaptured when the triage prompt began asking which way an opinion points (#640).
    contract = load_contract(ROOT / 'contracts' / contract_name)
    stories = [from_dict(d) for d in json.loads((FIXTURES / 'stories.json').read_text())]
    cases = [case(s, {name: False for name in expected}) for s in stories]
    report = evaluation.evaluate(FakeLLM({}), contract, cases)
    assert report['prompt_sha256'] == expected
    assert {p.name: hashlib.sha256(admission.prompt_text(contract, p, stories).encode()).hexdigest()
            for p in contract.enabled_personas()} == expected


def test_evaluation_checks_every_threshold_flag_without_daily_cap(contract, stories):
    contract.config.personas.editorial_gate = True
    contract.config.personas.max_drafts_per_persona = 1
    cases = [case(s, {'skeptic': True}) for s in stories[:3]]
    check = {'in_lane': True, 'material': True, 'supported': True, 'adds_value': True, 'reason': 'Concrete fact.'}
    fake = FakeLLM({'triage': [json.dumps({'stories': [reply(s, 5) for s in stories[:3]]})],
                    'qualify': [json.dumps(check)]})
    report = evaluation.evaluate(fake, contract, cases)
    assert report['true_positive'] == 3 and report['passed']
    assert len(fake.calls) == 4


def test_evaluation_replays_qualification_answers_in_original_case_order(contract, stories):
    contract.config.personas.editorial_gate = True
    contract.config.personas.draft_threshold = 4
    cases = [case(stories[0], {"skeptic": True}), case(stories[1], {"skeptic": False})]
    accepted = {"in_lane": True, "material": True, "supported": True, "adds_value": True, "reason": "Accepted."}
    declined = {**accepted, "in_lane": False, "reason": "Declined."}
    fake = FakeLLM({
        "triage": [json.dumps({"stories": [reply(stories[0], 4), reply(stories[1], 5)]})],
        "qualify": [json.dumps(accepted), json.dumps(declined)],
    })

    report = evaluation.evaluate(fake, contract, cases)

    assert [row["actual"] for row in report["rows"]] == [True, False]
    assert report["passed"]
