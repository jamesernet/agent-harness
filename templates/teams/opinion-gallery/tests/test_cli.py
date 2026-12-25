import json

import pytest
from conftest import FIXTURES, STARTER, write_contract

from opinion_gallery import cli


def test_check_on_unfilled_starter_exits_2(capsys):
    with pytest.raises(SystemExit) as e:
        raise SystemExit(cli.main(["check", "--contract", str(STARTER)]))
    assert e.value.code == 2
    out = capsys.readouterr().out
    assert "blank: feed.sources[0].url" in out and "not ready to run" in out


def test_check_on_filled_contract_exits_0(tmp_path, capsys, monkeypatch):
    monkeypatch.setattr(cli.shutil, "which", lambda name: "/usr/bin/gh")
    c = write_contract(tmp_path)
    assert cli.main(["check", "--contract", str(c)]) == 0
    assert "ready" in capsys.readouterr().out


def test_check_reports_missing_gh(tmp_path, capsys, monkeypatch):
    monkeypatch.setattr(cli.shutil, "which", lambda name: None)
    assert cli.main(["check", "--contract", str(write_contract(tmp_path))]) == 2
    assert "`gh` is not on PATH" in capsys.readouterr().out


def test_run_report_only_with_fake_provider(tmp_path, capsys, monkeypatch):
    import opinion_gallery.run as run_mod
    from conftest import file_fetch

    monkeypatch.setattr(run_mod.feeds, "http_fetch", file_fetch)
    c = write_contract(tmp_path)
    code = cli.main(["run", "--contract", str(c), "--report-only", "--date", "2026-11-03", "--fake-replies", str(FIXTURES / "fake_replies.json")])
    out = capsys.readouterr().out
    assert code == 0 and "(report only)" in out and "Pieces: 3" in out
    assert not (tmp_path / "drafts").exists()


def test_run_refuses_unfilled_contract(capsys):
    assert cli.main(["run", "--contract", str(STARTER), "--report-only"]) == 2
    assert "problem:" in capsys.readouterr().err


def test_bench_against_fixture_stories(tmp_path, capsys):
    c = write_contract(tmp_path)
    code = cli.main(["bench", "--contract", str(c), "--persona", "skeptic", "--stories", str(FIXTURES / "stories.json"), "--fake-replies", str(FIXTURES / "fake_replies.json"), "--draft"])
    out = capsys.readouterr().out
    assert code == 0 and out.startswith("5  agrees   SCIENCE") and "# The claim, the evidence" in out
    # Below an opinion the direction is unknown, and the line says so with a dash, not a gap.
    assert "2  -        BUSINESS" in out


def test_bench_unknown_persona(tmp_path):
    with pytest.raises(SystemExit) as e:
        cli.main(["bench", "--contract", str(write_contract(tmp_path)), "--persona", "ghost"])
    assert e.value.code == 2


def test_bad_subcommand_exits_2():
    with pytest.raises(SystemExit) as e:
        cli.main(["nope"])
    assert e.value.code == 2


def test_missing_contract_dir_exits_2(tmp_path):
    with pytest.raises(SystemExit) as e:
        cli.main(["check", "--contract", str(tmp_path / "missing")])
    assert e.value.code == 2


def test_provider_override_lets_bench_run_offline(tmp_path, capsys):
    c = write_contract(tmp_path, overrides={"provider": {"kind": "openai", "model": "m", "api_key_env": "UNSET_KEY"}})
    code = cli.main(["bench", "--contract", str(c), "--persona", "operator", "--stories", str(FIXTURES / "stories.json"), "--fake-replies", str(FIXTURES / "fake_replies.json"), "--provider", "fake"])
    assert code == 0 and "4  objects  BUSINESS" in capsys.readouterr().out


def test_dotenv_is_read_without_overriding(tmp_path, monkeypatch):
    monkeypatch.chdir(tmp_path)
    monkeypatch.setenv("ALREADY", "kept")
    monkeypatch.delenv("FROM_DOTENV", raising=False)
    (tmp_path / ".env").write_text("# comment\nFROM_DOTENV=secret\nALREADY=overwritten\nEMPTY=\nQUOTED='q'\n")
    cli.load_dotenv()
    import os

    assert os.environ["FROM_DOTENV"] == "secret" and os.environ["ALREADY"] == "kept" and os.environ["QUOTED"] == "q"
    assert "EMPTY" not in os.environ


def test_check_names_the_credential_source_when_no_variable_is_given(tmp_path, capsys, monkeypatch):
    monkeypatch.setattr(cli.shutil, "which", lambda name: "/usr/bin/gh")
    c = write_contract(tmp_path, overrides={"provider": {"kind": "anthropic", "model": "claude-opus-5", "api_key_env": ""}})
    assert cli.main(["check", "--contract", str(c)]) == 0
    assert "ant auth login" in capsys.readouterr().out


def test_dotenv_ignores_lines_that_are_not_variables(tmp_path, monkeypatch):
    monkeypatch.chdir(tmp_path)
    for name in ("GOOD", "printf 'ANTHROPIC_API_KEY", "2BAD", "has space"):
        monkeypatch.delenv(name, raising=False)
    (tmp_path / ".env").write_text(
        "GOOD=yes\n"
        "# either: a key file, from the clipboard\n"
        "printf 'ANTHROPIC_API_KEY=%s\\n' \"$(pbpaste)\" > .env\n"
        "2BAD=no\n"
        "has space=no\n"
    )
    cli.load_dotenv()
    import os

    assert os.environ["GOOD"] == "yes"
    assert not any(k for k in os.environ if not cli.IDENTIFIER_RE.fullmatch(k))


def _exit_code(argv) -> int:
    try:
        return cli.main(argv)
    except SystemExit as e:
        return e.code if isinstance(e.code, int) else 1


def test_check_and_run_refuse_a_disclosure_typo_before_any_model_call(tmp_path, capsys, monkeypatch):
    import opinion_gallery.run as run_mod
    from conftest import file_fetch

    # Stubbed as in test_run_report_only_with_fake_provider, so a regression here fails on the exit code, not on the network.
    monkeypatch.setattr(run_mod.feeds, "http_fetch", file_fetch)
    c = write_contract(tmp_path, overrides={"output": {"disclosure": "AI-drafted by {display_name} for {client}."}})
    assert _exit_code(["check", "--contract", str(c)]) == 2
    assert "{client}" in capsys.readouterr().err
    code = _exit_code(["run", "--contract", str(c), "--report-only", "--date", "2026-11-03", "--fake-replies", str(FIXTURES / "fake_replies.json")])
    assert code == 2 and "{client}" in capsys.readouterr().err
    assert not (tmp_path / "drafts").exists()


def test_bench_and_run_choose_the_same_story_on_a_stance_tie(contract, stories, tmp_path, monkeypatch):
    import yaml
    from conftest import NOW
    from opinion_gallery.feeds import to_dict
    from opinion_gallery.llm import FakeLLM
    from opinion_gallery.run import run_cycle

    contract.config.personas.enabled = ['skeptic']
    contract.config.personas.max_drafts_per_persona = 1
    path = contract.path / 'config.yml'
    config = yaml.safe_load(path.read_text())
    config['personas'].update(enabled=['skeptic'], max_drafts_per_persona=1)
    path.write_text(yaml.safe_dump(config))
    selected = stories[:2]
    rows = [{'id': s.id, 'section': section, 'stance': 5, 'reason': 'Strong opinion.'}
            for s, section in zip(selected, ['BUSINESS', 'SCIENCE'])]
    replies = {'triage': [json.dumps({'stories': rows})], 'draft': ['A draft.']}
    run_fake, bench_fake = FakeLLM(replies), FakeLLM(replies)
    report = run_cycle(contract, run_fake, env={}, now=NOW, input_stories=selected, issues=False)
    story_file = tmp_path / 'stories.json'
    story_file.write_text(json.dumps([to_dict(s) for s in selected]))
    monkeypatch.setattr(cli, '_llm', lambda *args: bench_fake)
    assert cli.main(['bench', '--contract', str(contract.path), '--persona', 'skeptic', '--stories', str(story_file), '--draft']) == 0
    assert report.results[0].story.id == selected[1].id
    assert bench_fake.calls[-1].user == run_fake.calls[-1].user


def test_triage_only_bench_does_not_run_editorial_checks(tmp_path, fake_replies, monkeypatch):
    from opinion_gallery.llm import FakeLLM

    path = write_contract(tmp_path, personas=('skeptic',), overrides={'personas': {'editorial_gate': True}})
    fake = FakeLLM(fake_replies)
    monkeypatch.setattr(cli, '_llm', lambda *args: fake)
    assert cli.main(['bench', '--contract', str(path), '--persona', 'skeptic', '--stories', str(FIXTURES / 'stories.json')]) == 0
    assert len(fake.calls) == 1 and 'task=triage' in fake.calls[0].system


def test_triage_json_says_which_way_each_opinion_points(tmp_path, capsys, monkeypatch):
    import opinion_gallery.run as run_mod
    from conftest import file_fetch

    monkeypatch.setattr(run_mod.feeds, "http_fetch", file_fetch)
    c = write_contract(tmp_path)
    code = cli.main(["triage", "--contract", str(c), "--date", "2026-11-03", "--json", "--fake-replies", str(FIXTURES / "fake_replies.json")])
    rows = json.loads(capsys.readouterr().out)
    assert code == 0
    # Every row carries the key, so a script reading the output never has to guess at a missing one.
    assert all("direction" in row for row in rows)
    assert sorted(row["direction"] for row in rows if row["stance"] >= 4) == ["agrees", "agrees", "mixed", "objects", "objects"]
    assert all(row["direction"] is None for row in rows if row["stance"] < 4)
