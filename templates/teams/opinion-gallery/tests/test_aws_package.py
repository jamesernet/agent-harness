import importlib.util
import json
import sys
import zipfile
from pathlib import Path
from types import SimpleNamespace

import yaml
import pytest
from conftest import write_contract

ROOT = Path(__file__).resolve().parent.parent


def load_script(name):
    spec = importlib.util.spec_from_file_location(name, ROOT / "scheduling" / "aws" / f"{name}.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def test_private_contract_bundle_removes_local_identity_and_omits_env_files(tmp_path):
    package = load_script("package")
    source = write_contract(tmp_path, overrides={
        "provider": {"kind":"bedrock", "model":"model", "region":"us-west-2", "profile":"org-local"},
        "personas": {"draft_threshold":5, "editorial_gate":True},
        "output": {"github":{"repo":"", "labels":[], "assignees":[]}},
    })
    (source / ".env").write_text("DO_NOT_PACKAGE_THIS_FILE=yes\n")
    target = tmp_path / "payload" / "contract"
    package.copy_contract(source, target)
    config = yaml.safe_load((target / "config.yml").read_text())
    assert config["provider"]["profile"] == config["provider"]["api_key_env"] == ""
    assert config["output"]["github"]["repo"] == "" and not (target / ".env").exists()
    (tmp_path / "payload" / "aws_worker.py").write_text("def handler(event, context): pass\n")
    output = tmp_path / "worker.zip"
    package.write_zip(tmp_path / "payload", output)
    with zipfile.ZipFile(output) as archive:
        assert "aws_worker.py" in archive.namelist()
        assert "contract/config.yml" in archive.namelist()
        assert not any(name.endswith(".env") for name in archive.namelist())


def test_configuration_proof_detects_model_role_and_concurrency_changes():
    deploy = load_script("deploy")
    initial = {"CodeSha256":"code", "Role":"role", "Environment":{"Variables":{"MODEL_ID":"one"}}}
    proof = deploy.configuration_digest(initial, 1)
    changed = {**initial, "Environment":{"Variables":{"MODEL_ID":"two"}}}
    assert deploy.configuration_digest(changed, 1) != proof
    assert deploy.configuration_digest({**initial, "Role":"other"}, 1) != proof
    assert deploy.configuration_digest(initial, 2) != proof


def test_cloud_resources_keep_private_storage_and_disabled_serial_daily_worker():
    template = yaml.safe_load((ROOT / "scheduling/aws/template.yml").read_text())
    resources = template["Resources"]
    bucket = resources["PrivateStore"]
    assert bucket["DeletionPolicy"] == bucket["UpdateReplacePolicy"] == "Retain"
    assert all(bucket["Properties"]["PublicAccessBlockConfiguration"].values())
    assert bucket["Properties"]["VersioningConfiguration"]["Status"] == "Enabled"
    worker = resources["Worker"]["Properties"]
    assert "ReservedConcurrentExecutions" not in worker and worker["Timeout"] == 900
    assert worker["Environment"]["Variables"]["LEASE_TABLE"] == {"Ref":"LeaseTable"}
    assert resources["LeaseTable"]["Properties"]["BillingMode"] == "PAY_PER_REQUEST"
    assert worker["Handler"] == "aws_worker.handler"
    schedule = resources["Morning"]["Properties"]
    assert schedule["ScheduleExpression"] == "cron(0 6 * * ? *)"
    assert schedule["ScheduleExpressionTimezone"] == "America/Los_Angeles"
    assert template["Parameters"]["ScheduleState"]["Default"] == "DISABLED"
    assert json.loads(schedule["Target"]["Input"])["kind"] == "daily"
    statements = resources["WorkerRole"]["Properties"]["Policies"][0]["PolicyDocument"]["Statement"]
    inference = next(s for s in statements if s["Action"] == "bedrock:InvokeModel")
    assert "${ModelId}" in inference["Resource"]["Fn::Sub"] and "*" not in inference["Resource"]["Fn::Sub"]


@pytest.mark.parametrize("change", [
    {"LogicalResourceId":"PrivateStore", "Action":"Remove"},
    {"LogicalResourceId":"PrivateStore", "Action":"Modify", "Replacement":"True"},
])
def test_deployment_refuses_store_removal_or_replacement(tmp_path, monkeypatch, change):
    deploy = load_script("deploy")
    monkeypatch.setattr(deploy, "current_stack", lambda *args:{"StackStatus":"UPDATE_COMPLETE"})
    class CF:
        def create_change_set(self, **kwargs):
            return {"Id":"plan"}
        def describe_change_set(self, **kwargs):
            return {"Status":"CREATE_COMPLETE", "Changes":[{"ResourceChange":change}]}
        def execute_change_set(self, **kwargs):
            pytest.fail("destructive changes must not execute")
    with pytest.raises(RuntimeError, match="separate reviewed plan"):
        deploy.apply_stack(CF(), "pilot", "template", [], tmp_path / "plan.json")


def test_wrong_account_stops_before_any_provisioning(tmp_path, monkeypatch):
    deploy = load_script("deploy")
    class Session:
        def client(self, name):
            assert name == "sts"
            return self
        def get_caller_identity(self):
            return {"Account":"111111111111"}
    monkeypatch.setattr(deploy.boto3, "Session", lambda **kwargs:Session())
    monkeypatch.setattr(deploy.sys, "argv", [
        "deploy.py", "--profile", "approved-org", "--expected-account", "222222222222",
        "--stack", "org-news-pilot", "stage", "--bundle", str(tmp_path/"absent.zip"),
        "--evidence", str(tmp_path/"reports"),
    ])
    with pytest.raises(RuntimeError, match="approved deployment"):
        deploy.main()
    assert not (tmp_path/"reports").exists()


def test_replay_can_preserve_the_first_invocation_time():
    import io
    deploy = load_script("deploy")
    captured = []
    class Client:
        def invoke(self, **kwargs):
            captured.append(json.loads(kwargs["Payload"]))
            return {"Payload":io.BytesIO(b'{"status":"ok"}')}
    scheduled_at = "2026-11-20T07:59:59+00:00"
    for _ in range(2):
        deploy.invoke_once(Client(), "function", scheduled_at=scheduled_at)
    assert all(p["scheduled_at"] == scheduled_at for p in captured)


def test_private_store_readback_rejects_relaxed_bucket_settings():
    deploy = load_script("deploy")
    class Store:
        def get_public_access_block(self, **kwargs):
            return {"PublicAccessBlockConfiguration":dict.fromkeys(
                ("BlockPublicAcls","BlockPublicPolicy","IgnorePublicAcls","RestrictPublicBuckets"),True)}
        def get_bucket_versioning(self, **kwargs):
            return {"Status":"Suspended"}
        def get_bucket_encryption(self, **kwargs):
            return {"ServerSideEncryptionConfiguration":{"Rules":[
                {"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"AES256"}}]}}
    with pytest.raises(RuntimeError, match="protection settings"):
        deploy.verify_private_store(Store(), "private", "123456789012")


@pytest.mark.parametrize("status", ["InProgress", "Failed"])
def test_activation_refuses_an_unfinished_worker_update(tmp_path, status):
    from datetime import datetime, timezone
    from types import SimpleNamespace
    import hashlib

    deploy = load_script("deploy")
    cfg = {"CodeSha256": "reviewed-code", "LastUpdateStatus": status}
    proof = {
        "account": "123456789012", "region": "us-west-2", "stack": "org-news-pilot",
        "verified_at": datetime.now(timezone.utc).isoformat(),
        "first": {"status": "ok", "model_responses": 1},
        "replay": {"status": "ok", "model_responses": 0},
        "template_sha256": hashlib.sha256((ROOT / "scheduling/aws/template.yml").read_bytes()).hexdigest(),
        "configuration_sha256": deploy.configuration_digest(cfg, None),
        "outputs": {"FunctionName": "worker", "PrivateBucket": "bucket", "LeaseTable": "lease"},
    }
    path = tmp_path / "verification.json"
    path.write_text(json.dumps(proof))
    class Session:
        def client(self, service):
            assert service == "lambda", "activation must stop before provisioning or checking downstream resources"
            return self
        def get_function_configuration(self, **kwargs):
            return cfg
        def get_function_concurrency(self, **kwargs):
            return {}
    args = SimpleNamespace(verification=path, region="us-west-2", stack="org-news-pilot")
    with pytest.raises(ValueError, match="update"):
        deploy.activate(args, Session(), "123456789012")


PRIVATE = {
    "provider": {"kind": "bedrock", "model": "model", "region": "us-west-2", "profile": "org-local"},
    "personas": {"draft_threshold": 5, "editorial_gate": True},
    "output": {"github": {"repo": "", "labels": [], "assignees": []}},
}


def test_a_symlinked_contract_file_is_refused(tmp_path):
    package = load_script("package")
    source = write_contract(tmp_path, overrides=PRIVATE)
    persona = next((source / "personas").glob("*/persona.md"))
    elsewhere = tmp_path / "elsewhere.md"
    elsewhere.write_text(persona.read_text())
    persona.unlink()
    persona.symlink_to(elsewhere)
    with pytest.raises(ValueError, match="symlinks are not packaged"):
        package.copy_contract(source, tmp_path / "payload" / "contract")


def test_the_bundle_installs_only_hash_pinned_linux_wheels(tmp_path, monkeypatch):
    package = load_script("package")
    source = write_contract(tmp_path, overrides=PRIVATE)
    calls = []

    def fake_run(args, **kwargs):
        calls.append(list(args))
        if "stdout" in kwargs:  # uv export writes the locked requirements
            kwargs["stdout"].write("boto3==1.0 --hash=sha256:" + "0" * 64 + "\n")

    monkeypatch.setattr(package.subprocess, "run", fake_run)
    package.build(source, tmp_path / "out" / "worker.zip")
    export, install = calls
    assert export[:3] == ["uv", "export", "--locked"]
    for flag in ("--require-hashes", "--no-deps", "--only-binary=:all:"):
        assert flag in install
    assert install[install.index("--python-platform") + 1] == "x86_64-manylinux2014"
    with zipfile.ZipFile(tmp_path / "out" / "worker.zip") as archive:
        assert {"aws_worker.py", "BUILD-REQUIREMENTS.txt", "contract/config.yml"} <= set(archive.namelist())


@pytest.mark.parametrize("profile", ["default", " "])
def test_deploy_refuses_the_default_profile_before_any_session(profile, monkeypatch):
    deploy = load_script("deploy")
    monkeypatch.setattr(deploy.boto3, "Session", lambda **kwargs: pytest.fail("a session was built"))
    monkeypatch.setattr(sys, "argv", [
        "deploy.py", "--profile", profile, "--expected-account", "123456789012",
        "--stack", "org-news", "activate", "--verification", "proof.json",
    ])
    with pytest.raises(SystemExit) as stopped:
        deploy.main()
    assert stopped.value.code == 2


@pytest.mark.parametrize("seen_day, accepted", [("2026-11-02", True), ("2026-11-2", False), ("2026-9-3", False)])
def test_staging_refuses_a_seed_whose_seen_date_the_worker_would_refuse(tmp_path, seen_day, accepted):
    """The worker reads each seen date with date.fromisoformat; a seed it could not load must not be staged."""
    deploy = load_script("deploy")
    bundle, seed = tmp_path / "bundle.zip", tmp_path / "state.json"
    with zipfile.ZipFile(bundle, "w") as archive:
        for name in ("aws_worker.py", "opinion_gallery/run.py", "contract/config.yml", "BUILD-REQUIREMENTS.txt"):
            archive.writestr(name, "")
    seed.write_text(json.dumps({"version": 1, "seen": {"story": seen_day}, "keys": {}}))

    class Reached(Exception):
        """The seed was accepted and staging went on to its first AWS call."""

    class Session:
        def client(self, name):
            raise Reached(name)

    args = SimpleNamespace(bundle=bundle, seed_state=seed)
    with pytest.raises(Reached if accepted else ValueError):
        deploy.stage(args, Session(), "123456789012")
