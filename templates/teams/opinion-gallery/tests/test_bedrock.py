import json

import pytest
from conftest import write_contract

from opinion_gallery.contract import ContractError, load_contract
from opinion_gallery.llm import BedrockLLM, LLMError, complete_json


class Client:
    def __init__(self, response):
        self.response = response
        self.calls = []

    def converse(self, **kwargs):
        self.calls.append(kwargs)
        return self.response


def response(text='{"stories": []}', stop="end_turn"):
    return {"output": {"message": {"content": [{"reasoningContent": {}}, {"text": text}]}}, "stopReason": stop, "usage": {"inputTokens": 10, "outputTokens": 5}}


def test_bedrock_runs_the_same_json_validation_without_native_structured_output():
    client = Client(response())
    model = BedrockLLM("openai.gpt-oss-20b-1:0", "us-west-2", client=client)
    schema = {"type": "object", "required": ["stories"], "properties": {"stories": {"type": "array"}}}
    assert complete_json(model, "persona", "news", schema, max_tokens=12000) == {"stories": []}
    request = client.calls[0]
    assert request["system"] == [{"text": "persona"}]
    assert json.dumps(schema) in request["messages"][0]["content"][0]["text"]
    assert request["inferenceConfig"] == {"maxTokens": 12000}
    assert model.usage == [{"inputTokens": 10, "outputTokens": 5}]


@pytest.mark.parametrize("stop", ["max_tokens", "guardrail_intervened", "content_filtered", "tool_use"])
def test_bedrock_incomplete_or_blocked_output_is_not_a_valid_answer(stop):
    model = BedrockLLM("model", "us-west-2", client=Client(response(stop=stop)))
    with pytest.raises(LLMError, match="incomplete or blocked"):
        model.complete("system", "user")


def test_bedrock_explicit_profile_and_region_reach_the_sdk(monkeypatch):
    import boto3

    seen = {}

    class Session:
        def __init__(self, **kwargs):
            seen.update(kwargs)

        def client(self, name, **kwargs):
            seen["service"] = name
            return Client(response("ok"))

    monkeypatch.setattr(boto3, "Session", Session)
    assert BedrockLLM("model", "us-west-2", profile="org-only").complete("s", "u") == "ok"
    assert seen == {"profile_name": "org-only", "region_name": "us-west-2", "service": "bedrock-runtime"}


def test_no_session_is_built_from_ambient_credentials_off_aws_compute(monkeypatch):
    import boto3

    built = []
    monkeypatch.setattr(boto3, "Session", lambda **kwargs: built.append(kwargs) or pytest.fail("no session may be built"))
    monkeypatch.delenv("AWS_EXECUTION_ENV", raising=False)
    with pytest.raises(LLMError, match="provider.profile is empty"):
        BedrockLLM("model", "us-west-2", profile="")
    assert built == []


def test_aws_compute_may_use_its_task_role(monkeypatch):
    import boto3

    seen = {}

    class Session:
        def __init__(self, **kwargs):
            seen.update(kwargs)

        def client(self, name, **kwargs):
            return Client(response("ok"))

    monkeypatch.setattr(boto3, "Session", Session)
    monkeypatch.setenv("AWS_EXECUTION_ENV", "AWS_Lambda_python3.12")
    assert BedrockLLM("model", "us-west-2", profile="").complete("s", "u") == "ok"
    assert seen["profile_name"] is None


def test_bench_cannot_reach_ambient_credentials_either(tmp_path, monkeypatch):
    import boto3
    from conftest import FIXTURES
    from opinion_gallery import cli

    path = write_contract(tmp_path, overrides={"provider": {"kind": "bedrock", "model": "model", "region": "us-west-2", "profile": "", "api_key_env": ""}})
    monkeypatch.setattr(boto3, "Session", lambda **kwargs: pytest.fail("bench built a session from ambient credentials"))
    monkeypatch.delenv("AWS_EXECUTION_ENV", raising=False)
    with pytest.raises(SystemExit) as stopped:
        cli.main(["bench", "--contract", str(path), "--persona", "skeptic", "--stories", str(FIXTURES / "stories.json")])
    assert stopped.value.code != 0


@pytest.mark.parametrize("profile, env, refused", [
    ("", {}, True),
    ("  ", {}, True),
    ("", {"AWS_EXECUTION_ENV": ""}, True),
    ("", {"AWS_EXECUTION_ENV": "AWS_Lambda_python3.12"}, False),
    ("org-only", {}, False),
])
def test_bedrock_without_a_profile_is_refused_off_aws_compute(tmp_path, profile, env, refused):
    from opinion_gallery.run import preflight

    path = write_contract(tmp_path, overrides={"provider": {"kind": "bedrock", "model": "model", "region": "us-west-2", "profile": profile, "api_key_env": ""}})
    problems = preflight(load_contract(path), env)
    assert any("provider.profile is empty" in p for p in problems) is refused


def test_bedrock_contract_requires_region_and_needs_no_model_api_key(tmp_path):
    path = write_contract(tmp_path, overrides={"provider": {"kind": "bedrock", "model": "model", "region": "us-west-2", "profile": "org-only", "api_key_env": ""}})
    cfg = load_contract(path).config
    assert cfg.api_key({}) == "" and cfg.provider.profile == "org-only"
    import yaml

    raw = yaml.safe_load((path / "config.yml").read_text())
    raw["provider"]["region"] = ""
    (path / "config.yml").write_text(yaml.safe_dump(raw))
    with pytest.raises(ContractError, match="provider.region"):
        load_contract(path)
