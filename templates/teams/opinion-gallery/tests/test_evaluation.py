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
        'operator': '720d1deb9883368dd37a4deaca1dcecc0ef287cc4dd413ef4f74db26448c28af',
        'skeptic': 'fa8b012bc0f627c6664125747984ca419831e327cdc5e59b4f41e50736c3a7ab',
        'builder': '093cbf489261ee94c1a09a985bc1e2ec3dd7052af407cb3ac643073a677b110b',
        'advocate': 'b5388f60a0ab0627b50fa2786b4134f3a2161464600f20af6a1f1eeef001a740',
        'strategist': 'ccf8e9dea7a9b56aeefe2bc498e51b2a6a69e7fbbae90e3688943884ceea875a',
    }),
    ('emergentlabs', {
        'operator': 'fa33635b710a998f3b91ba50003261913e04fd09447248c9196815eb718d31b0',
        'skeptic': '98f40d3ca01997dd9d885291b395ca701343644dab436f4d7fa3fe1f428579b9',
        'builder': '4067af3cbc9563fb34efbf28418794ed8ace7069727db603dd27145e8451ddb4',
        'strategist': '0c6f965d568d68a452030bea4e9dde391b5cb0cac48be33a3ed255d1ca41ac0c',
    }),
])
def test_shipped_contract_prompt_fingerprints_survive_admission_extraction(contract_name, expected):
    import hashlib
    from conftest import FIXTURES, ROOT
    from opinion_gallery import admission
    from opinion_gallery.contract import load_contract
    from opinion_gallery.feeds import from_dict

    # Captured from evaluation's original prompt assembly before extraction.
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
