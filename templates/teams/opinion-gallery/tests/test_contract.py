import os
import shutil
import subprocess

import pytest
from conftest import ROOT, STARTER, write_contract

from opinion_gallery.config import ConfigError, parse_config
from opinion_gallery.contract import ContractError, load_contract, shipped_guardrails


def test_starter_contract_loads_and_reports_its_blanks():
    c = load_contract(STARTER)
    assert set(c.personas) == {"operator", "skeptic", "builder", "advocate", "strategist"}
    assert c.guardrails_match_shipped
    assert "feed.sources[0].url" in c.config.blanks()
    assert "review.reviewers[0]" in c.config.blanks()
    assert len(c.persona_blanks()) == 5


def test_starter_guardrails_is_the_shipped_copy():
    assert (STARTER / "guardrails.md").read_text() == shipped_guardrails()


def test_filled_contract(contract):
    assert [p.name for p in contract.enabled_personas()] == ["skeptic", "strategist", "operator"]
    assert contract.persona_blanks() == [] and contract.config.blanks() == []
    skeptic = contract.personas["skeptic"]
    assert skeptic.weight("SCIENCE") == 3 and skeptic.weight("LOCAL") == 0 and skeptic.threshold(4) == 4


def test_knowledge_files_are_read_with_the_file_each_came_from(tmp_path):
    c = write_contract(tmp_path)
    k = c / "personas" / "skeptic" / "knowledge"
    k.mkdir()
    (k / "b.md").write_text("second")
    (k / "a.md").write_text("first")
    assert list(load_contract(c).personas["skeptic"].knowledge.items()) == [("knowledge/a.md", "first"), ("knowledge/b.md", "second")]



@pytest.mark.parametrize("layout", ["templates/teams/opinion-gallery", "opinion-gallery"])
def test_local_knowledge_is_ignored_but_still_loaded_in_a_copied_pack(tmp_path, layout):
    # Both the harness layout and an org's copy rely on the pack's own rules.
    # Ambient Git settings must not supply an ignore rule that hides a regression.
    env = {key: value for key, value in os.environ.items() if not key.startswith("GIT_")}
    env.update(HOME=str(tmp_path), GIT_CONFIG_GLOBAL=os.devnull, GIT_CONFIG_NOSYSTEM="1")
    repo = tmp_path / "repo"
    subprocess.run(["git", "init", "--quiet", "--template=", str(repo)], env=env, check=True)
    pack = repo / layout
    pack.mkdir(parents=True)
    shutil.copy(ROOT / ".gitignore", pack / ".gitignore")
    contract = pack / "contracts" / "starter"
    shutil.copytree(STARTER, contract)
    knowledge = contract / "personas" / "skeptic" / "knowledge"
    knowledge.mkdir(exist_ok=True)
    local = knowledge / "notes.local.md"
    local.write_text("Local context.")
    shared = knowledge / "shared.md"
    shared.write_text("Shared context.")

    def ignored(path):
        return subprocess.run(
            ["git", "-C", str(repo), "-c", f"core.excludesFile={os.devnull}", "check-ignore", "--no-index", "--verbose", str(path.relative_to(repo))],
            env=env, capture_output=True, text=True,
        )

    result = ignored(local)
    assert result.returncode == 0, result.stderr
    assert "*.local.md\t" in result.stdout
    assert ignored(shared).returncode == 1
    loaded = load_contract(contract).personas["skeptic"].knowledge
    assert loaded["knowledge/notes.local.md"] == "Local context."
    assert loaded["knowledge/shared.md"] == "Shared context."


def test_persona_name_must_match_directory(tmp_path):
    c = write_contract(tmp_path)
    f = c / "personas" / "skeptic" / "persona.md"
    f.write_text(f.read_text().replace("name: skeptic", "name: sceptic", 1))
    with pytest.raises(ContractError, match="must equal the directory name"):
        load_contract(c)


def test_persona_section_must_be_declared(tmp_path):
    c = write_contract(tmp_path)
    f = c / "personas" / "skeptic" / "persona.md"
    f.write_text(f.read_text().replace("SCIENCE: 3", "SCIENCE: 3\n  MARKETS: 2", 1))
    with pytest.raises(ContractError, match="MARKETS"):
        load_contract(c)


def test_enabled_persona_must_exist(tmp_path):
    c = write_contract(tmp_path, overrides={"personas": {"enabled": ["skeptic", "ghost"]}})
    with pytest.raises(ContractError, match="ghost"):
        load_contract(c)


def test_edited_guardrails_are_detected(tmp_path):
    c = write_contract(tmp_path)
    (c / "guardrails.md").write_text("# Guardrails\n\nMy own.\n")
    assert load_contract(c).guardrails_match_shipped is False


def _raw():
    import yaml

    return yaml.safe_load((STARTER / "config.yml").read_text())


def test_unknown_top_level_key_warns_and_rounds_is_fixed():
    raw = _raw()
    raw["extra"] = 1
    assert parse_config(raw).warnings == ["unknown key `extra` ignored"]
    raw["debate"]["rounds"] = 2
    with pytest.raises(ConfigError, match="rounds"):
        parse_config(raw)


def test_api_key_resolution():
    cfg = parse_config(_raw())
    with pytest.raises(ConfigError, match="OPENAI_API_KEY"):
        cfg.api_key({})
    assert cfg.api_key({"OPENAI_API_KEY": "k"}) == "k"
    cfg.provider.kind = "fake"
    assert cfg.api_key({}) == ""


@pytest.mark.parametrize("configured,env_repo,expected", [
    ("<< org/repo >>", None, ""),
    ("<< org/repo >>", "actions/repo", "actions/repo"),
    ("", None, ""),
    ("", "actions/repo", ""),
    ("configured/repo", None, "configured/repo"),
    ("configured/repo", "actions/repo", "actions/repo"),
])
def test_github_repo_config_and_environment_precedence(configured, env_repo, expected):
    raw = _raw()
    raw["output"]["github"]["repo"] = configured
    cfg = parse_config(raw)
    env = {} if env_repo is None else {"OPINION_GALLERY_GITHUB_REPO": env_repo}
    assert cfg.github_repo(env) == expected


@pytest.mark.parametrize("github,env_repo,expected", [
    ({}, None, ""),
    ({}, "actions/repo", "actions/repo"),
    ({"repo": None}, None, ""),
    ({"repo": None}, "actions/repo", "actions/repo"),
])
def test_unset_github_repo_remains_environment_driven(github, env_repo, expected):
    raw = _raw()
    raw["output"]["github"] = github
    env = {} if env_repo is None else {"OPINION_GALLERY_GITHUB_REPO": env_repo}
    assert parse_config(raw).github_repo(env) == expected


@pytest.mark.parametrize("configured", [False, 0, [], {}])
@pytest.mark.parametrize("env_repo", [None, "actions/repo"])
def test_falsey_non_string_repo_preserves_unset_behavior(configured, env_repo):
    raw = _raw()
    raw["output"]["github"]["repo"] = configured
    env = {} if env_repo is None else {"OPINION_GALLERY_GITHUB_REPO": env_repo}
    assert parse_config(raw).github_repo(env) == (env_repo or "")


def test_bad_provider_kind():
    raw = _raw()
    raw["provider"]["kind"] = "gemini"
    with pytest.raises(ConfigError, match="provider.kind"):
        parse_config(raw)


def test_emergentlabs_example_is_filled_except_the_private_values():
    c = load_contract(STARTER.parent / "emergentlabs")
    assert [p.name for p in c.enabled_personas()] == ["operator", "skeptic", "builder", "strategist"]
    assert c.persona_blanks() == []
    assert c.guardrails_match_shipped
    assert sorted(c.config.blanks()) == ["feed.sources[0].name", "feed.sources[0].url", "output.github.repo", "review.reviewers[0]"]
    assert {p.display_name for p in c.enabled_personas()} == {"Monday", "Evidence First", "In the Open", "Long View"}
    assert all(p.weight("LOCAL") == 0 for p in c.enabled_personas())


def test_empty_api_key_env_means_no_key_from_this_contract():
    cfg = parse_config(_raw())
    cfg.provider.api_key_env = ""
    assert cfg.api_key({}) == ""  # the SDK or a local endpoint takes it from here
    cfg.provider.api_key_env = "NAMED_BUT_UNSET"
    with pytest.raises(ConfigError, match="NAMED_BUT_UNSET"):
        cfg.api_key({})


def test_the_shipped_contracts_leave_room_for_a_model_that_thinks():
    """Reasoning tokens count against max_tokens. A ceiling that fits only the
    answer truncates the JSON a step needs, which is what 2048 did on the first
    live run. Guards against tidying these back down."""
    floor = 8000
    for name in ("starter", "emergentlabs"):
        budgets = load_contract(STARTER.parent / name).config.provider.max_tokens
        assert set(budgets) == {"triage", "qualify", "draft", "debate"}, name
        assert all(v >= floor for v in budgets.values()), f"{name}: {budgets}"


def test_disclosure_is_refused_at_load_exactly_when_a_run_would_fail_to_render_it(tmp_path):
    # delivery renders output.disclosure with {display_name} and {org}. load_contract
    # runs that same render for every enabled persona with the real org name, so
    # whatever a run would raise at publish time, after the model calls, is refused
    # here instead, and nothing a run would render is refused.
    def load(i, disclosure):
        return load_contract(write_contract(tmp_path / str(i), overrides={"output": {"disclosure": disclosure}}))

    with pytest.raises(ContractError, match=r"output\.disclosure names \{client\}; the placeholders are \{display_name\}, \{org\}"):
        load(0, "AI-drafted by {display_name} on behalf of {client}.")
    refused = (
        "AI-drafted by {display_name",
        "AI-drafted by {display_name:{width}}",
        "by {org.upper()}",
        "by {org[name]}",
        "by {}",
        # A declared name nested inside a format spec: a dry run with blanks passed
        # it, because "" is a valid spec, and the real value is not.
        "by {display_name:{org}}",
    )
    for i, bad in enumerate(refused, 1):
        with pytest.raises(ContractError, match=r"output\.disclosure (names|cannot be rendered)"):
            load(i, bad)
    # Rendering with the real values also means a template a run renders is not refused.
    assert load(99, "by {org[0]}").config.output.disclosure == "by {org[0]}"
    # The values are each enabled persona's own display name and the org name, not
    # stand-ins: the starter names are 13 to 17 characters, so [0] renders and [40] does not.
    assert load(98, "by {display_name[0]}").config.output.disclosure == "by {display_name[0]}"
    with pytest.raises(ContractError, match=r"cannot be rendered for personas/\w+ \(string index out of range\)"):
        load(97, "by {display_name[40]}")


def test_paths_are_relative_to_the_directory_the_gallery_runs_in():
    import yaml

    # The shipped contracts once prefixed both paths with `opinion-gallery/`,
    # which nested output twice when run from inside that directory (#93).
    for contract in (STARTER, STARTER.parent / "emergentlabs"):
        raw = yaml.safe_load((contract / "config.yml").read_text())
        assert raw["output"]["drafts_dir"] == "drafts"
        assert raw["run"]["state_file"] == ".state.json"
    # A contract that omits either key gets the same paths.
    raw = yaml.safe_load((STARTER / "config.yml").read_text())
    del raw["output"]["drafts_dir"], raw["run"]["state_file"]
    cfg = parse_config(raw)
    assert cfg.output.drafts_dir == "drafts" and cfg.run.state_file == ".state.json"
