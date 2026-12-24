"""Stage, verify and activate one private AWS pilot using an explicitly approved profile."""

from __future__ import annotations

import argparse
import base64
import hashlib
import json
import re
import sys
import time
import uuid
import zipfile
from datetime import date, datetime, timezone
from pathlib import Path

import boto3
from botocore.config import Config
from botocore.exceptions import ClientError

HERE = Path(__file__).resolve().parent
MANAGED_TAG = {"Key": "ManagedBy", "Value": "opinion-gallery"}


def progress(message: str) -> None:
    print(message, flush=True)


def outputs(stack: dict) -> dict[str, str]:
    return {item["OutputKey"]: item["OutputValue"] for item in stack.get("Outputs", [])}


def current_stack(cf, name: str) -> dict | None:
    try:
        stack = cf.describe_stacks(StackName=name)["Stacks"][0]
    except ClientError as e:
        if e.response["Error"]["Code"] == "ValidationError" and "does not exist" in str(e):
            return None
        raise
    if MANAGED_TAG not in stack.get("Tags", []):
        raise RuntimeError("refusing to modify a stack not managed by opinion-gallery")
    return stack


def apply_stack(cf, name: str, template: str, parameters: list[dict], evidence: Path, *, activation: bool = False) -> dict:
    old = current_stack(cf, name)
    if old and old["StackStatus"] not in {"CREATE_COMPLETE", "UPDATE_COMPLETE", "UPDATE_ROLLBACK_COMPLETE"}:
        raise RuntimeError(f"stack needs operator attention: {old['StackStatus']}")
    change_set = "gallery-" + uuid.uuid4().hex
    response = cf.create_change_set(
        StackName=name, ChangeSetName=change_set, ChangeSetType="UPDATE" if old else "CREATE",
        TemplateBody=template, Parameters=parameters, Capabilities=["CAPABILITY_IAM"],
        Tags=[MANAGED_TAG], Description="Private news pilot; schedule activation is separately verified.",
    )
    change_id = response["Id"]
    for _ in range(180):
        plan = cf.describe_change_set(ChangeSetName=change_id)
        if plan["Status"] in {"CREATE_COMPLETE", "FAILED"}:
            break
        time.sleep(2)
    else:
        raise RuntimeError("change set did not become reviewable")
    evidence.write_text(json.dumps(plan, indent=2, default=str) + "\n")
    if plan["Status"] == "FAILED":
        if old and ("didn't contain changes" in plan.get("StatusReason", "") or "No updates" in plan.get("StatusReason", "")):
            return old
        raise RuntimeError("change set failed; see the saved plan")
    changes = [c["ResourceChange"] for c in plan.get("Changes", [])]
    if any(c["Action"] == "Remove" or c.get("Replacement") in {"True", "Conditional"} for c in changes):
        raise RuntimeError("resource removal or replacement requires a separate reviewed plan")
    if activation and (len(changes) != 1 or changes[0]["LogicalResourceId"] != "Morning" or changes[0]["Action"] != "Modify"):
        raise RuntimeError("activation would change more than the morning schedule")
    progress(f"Executing {name}: {len(changes)} reviewed resource changes; plan saved.")
    cf.execute_change_set(ChangeSetName=change_id)
    cf.get_waiter("stack_update_complete" if old else "stack_create_complete").wait(
        StackName=name, WaiterConfig={"Delay": 5, "MaxAttempts": 240},
    )
    return current_stack(cf, name)


def invoke_once(client, function: str, kind: str = "manual", *, scheduled_at: str | None = None) -> dict:
    response = client.invoke(
        FunctionName=function, InvocationType="RequestResponse",
        Payload=json.dumps({"kind": kind, "scheduled_at": scheduled_at or datetime.now(timezone.utc).isoformat()}).encode(),
    )
    payload = json.loads(response["Payload"].read())
    if response.get("FunctionError") or payload.get("status") != "ok":
        raise RuntimeError("manual worker invocation failed: " + json.dumps(payload))
    return payload


def configuration_digest(configuration: dict, concurrency: int | None) -> str:
    fields = {key: configuration.get(key) for key in (
        "CodeSha256", "Runtime", "Handler", "Role", "MemorySize", "Timeout",
        "Environment", "Architectures", "VpcConfig", "KMSKeyArn",
    )}
    fields["concurrency"] = concurrency
    return hashlib.sha256(json.dumps(fields, sort_keys=True).encode()).hexdigest()


def verify_private_store(s3, bucket: str, owner: str) -> dict:
    args = {"Bucket": bucket, "ExpectedBucketOwner": owner}
    block = s3.get_public_access_block(**args)["PublicAccessBlockConfiguration"]
    versioning = s3.get_bucket_versioning(**args).get("Status")
    rules = s3.get_bucket_encryption(**args)["ServerSideEncryptionConfiguration"]["Rules"]
    algorithm = rules[0]["ApplyServerSideEncryptionByDefault"]["SSEAlgorithm"]
    if not all(block.get(k) is True for k in ("BlockPublicAcls", "BlockPublicPolicy", "IgnorePublicAcls", "RestrictPublicBuckets")) or versioning != "Enabled" or algorithm != "AES256":
        raise RuntimeError("private store readback differs from the reviewed protection settings")
    return {"public_access_block": block, "versioning": versioning, "encryption": algorithm}


def verify_worker_lease(session, configuration: dict, table: str) -> None:
    if configuration.get("Environment", {}).get("Variables", {}).get("LEASE_TABLE") != table:
        raise RuntimeError("worker lease is not configured")
    if session.client("dynamodb").describe_table(TableName=table)["Table"]["TableStatus"] != "ACTIVE":
        raise RuntimeError("worker lease table is not active")


def stage(args, session, account: str) -> None:
    bundle = args.bundle.resolve()
    sha = hashlib.sha256(bundle.read_bytes()).hexdigest()
    with zipfile.ZipFile(bundle) as archive:
        for required in ("aws_worker.py", "opinion_gallery/run.py", "contract/config.yml", "BUILD-REQUIREMENTS.txt"):
            if required not in archive.namelist():
                raise ValueError(f"bundle is missing {required}")
    seed_data = None
    if args.seed_state:
        seed_data = json.loads(args.seed_state.read_text())
        if seed_data.get("version") != 1 or not isinstance(seed_data.get("seen"), dict) or not isinstance(seed_data.get("keys"), dict):
            raise ValueError("seed checkpoint is invalid")
        for seen_day in seed_data["seen"].values():
            date.fromisoformat(seen_day)  # as the worker reads it; a seed it would refuse is not staged
    cf, s3 = session.client("cloudformation"), session.client("s3")
    args.evidence.mkdir(parents=True, exist_ok=True)
    progress("Provisioning a private, versioned artifact store.")
    artifacts = apply_stack(cf, args.stack + "-artifacts", (HERE / "artifacts.yml").read_text(), [],
                            args.evidence / "artifacts-change-set.json")
    bucket = outputs(artifacts)["ArtifactsBucket"]
    verify_private_store(s3, bucket, account)
    key = f"releases/{sha}.zip"
    try:
        uploaded = s3.put_object(
            Bucket=bucket, Key=key, ExpectedBucketOwner=account, Body=bundle.read_bytes(),
            IfNoneMatch="*", ChecksumSHA256=base64.b64encode(bytes.fromhex(sha)).decode(),
            Metadata={"sha256": sha},
        )
        version = uploaded["VersionId"]
    except ClientError as e:
        if e.response["Error"]["Code"] != "PreconditionFailed":
            raise
        uploaded = s3.head_object(Bucket=bucket, Key=key, ExpectedBucketOwner=account)
        if uploaded.get("Metadata", {}).get("sha256") != sha:
            raise RuntimeError("existing release object does not match the local bundle")
        version = uploaded["VersionId"]
    parameters = [
        {"ParameterKey": key, "ParameterValue": value} for key, value in {
            "CodeBucket": bucket, "CodeKey": key, "CodeVersion": version,
            "ArtifactSha256": sha, "ModelId": args.model, "ScheduleState": "DISABLED",
        }.items()
    ]
    template = (HERE / "template.yml").read_text()
    progress("Provisioning the worker with its morning schedule disabled.")
    worker = apply_stack(cf, args.stack, template, parameters, args.evidence / "worker-change-set.json")
    refs = outputs(worker)
    store_protection = verify_private_store(s3, refs["PrivateBucket"], account)
    if args.seed_state:
        try:
            s3.put_object(
                Bucket=refs["PrivateBucket"], Key="state.json", ExpectedBucketOwner=account,
                Body=(json.dumps(seed_data, sort_keys=True) + "\n").encode(),
                ContentType="application/json", IfNoneMatch="*",
            )
            progress("Seeded the previous local checkpoint without replacing remote state.")
        except ClientError as e:
            if e.response["Error"]["Code"] != "PreconditionFailed":
                raise
            progress("Existing remote checkpoint retained.")
    client = session.client("lambda", config=Config(read_timeout=930, retries={"total_max_attempts": 1}))
    expected_code = base64.b64encode(bytes.fromhex(sha)).decode()
    configuration = client.get_function_configuration(FunctionName=refs["FunctionName"])
    concurrency = client.get_function_concurrency(FunctionName=refs["FunctionName"]).get("ReservedConcurrentExecutions")
    if configuration["CodeSha256"] != expected_code or configuration.get("LastUpdateStatus") != "Successful":
        raise RuntimeError("deployed function is not the reviewed release")
    verify_worker_lease(session, configuration, refs["LeaseTable"])
    progress("Running the first private cycle.")
    scheduled_at = datetime.now(timezone.utc).isoformat()
    first = invoke_once(client, refs["FunctionName"], scheduled_at=scheduled_at)
    probe = invoke_once(client, refs["FunctionName"], "probe", scheduled_at=scheduled_at) if first["model_responses"] == 0 else None
    progress("Replaying it to verify durable checkpoints.")
    replay = invoke_once(client, refs["FunctionName"], scheduled_at=scheduled_at)
    if replay["model_responses"] != 0 or replay["stories"] != first["stories"] or replay["drafts"] != first["drafts"]:
        raise RuntimeError("checkpoint replay did not match the first private cycle")
    verification = {
        "account": account, "region": args.region, "stack": args.stack,
        "verified_at": datetime.now(timezone.utc).isoformat(),
        "code_sha256": expected_code, "template_sha256": hashlib.sha256(template.encode()).hexdigest(),
        "configuration_sha256": configuration_digest(configuration, concurrency), "probe": probe,
        "first": first, "replay": replay, "outputs": refs, "store_protection": store_protection,
    }
    path = args.evidence / "verification.json"
    path.write_text(json.dumps(verification, indent=2) + "\n")
    progress(f"Staging verified. Schedule remains disabled. Evidence: {path}")
    progress(f"Private review queue: {refs['ReviewConsole']}")


def activate(args, session, account: str) -> None:
    proof = json.loads(args.verification.read_text())
    now = datetime.now(timezone.utc)
    if any(proof[k] != v for k, v in {"account":account, "region":args.region, "stack":args.stack}.items()):
        raise ValueError("verification belongs to a different deployment")
    if not 0 <= (now - datetime.fromisoformat(proof["verified_at"])).total_seconds() < 86400:
        raise ValueError("staging verification is older than one day")
    if proof["first"]["status"] != "ok" or proof["replay"]["status"] != "ok" or proof["replay"]["model_responses"] != 0:
        raise ValueError("verification does not prove a healthy private cycle and replay")
    if proof["first"]["model_responses"] == 0 and (proof.get("probe") or {}).get("status") != "ok":
        raise ValueError("verification does not prove worker model access")
    template = (HERE / "template.yml").read_text()
    if hashlib.sha256(template.encode()).hexdigest() != proof["template_sha256"]:
        raise ValueError("template changed since staging")
    client = session.client("lambda")
    cfg = client.get_function_configuration(FunctionName=proof["outputs"]["FunctionName"])
    if cfg.get("LastUpdateStatus") != "Successful":
        raise ValueError("worker update is not successful; stage again before activation")
    concurrency = client.get_function_concurrency(FunctionName=proof["outputs"]["FunctionName"]).get("ReservedConcurrentExecutions")
    if configuration_digest(cfg, concurrency) != proof["configuration_sha256"]:
        raise ValueError("deployed code or configuration changed since staging")
    verify_private_store(session.client("s3"), proof["outputs"]["PrivateBucket"], account)
    verify_worker_lease(session, cfg, proof["outputs"]["LeaseTable"])
    cf = session.client("cloudformation")
    old = current_stack(cf, args.stack)
    parameters = [
        {"ParameterKey": p["ParameterKey"], **(
            {"ParameterValue":"ENABLED"} if p["ParameterKey"] == "ScheduleState" else {"UsePreviousValue":True}
        )} for p in old["Parameters"]
    ]
    apply_stack(cf, args.stack, template, parameters,
                args.verification.parent / "activation-change-set.json", activation=True)
    refs = proof["outputs"]
    schedule = session.client("scheduler").get_schedule(Name=refs["ScheduleName"], GroupName=refs["ScheduleGroup"])
    if schedule["State"] != "ENABLED" or schedule["ScheduleExpression"] != "cron(0 6 * * ? *)" or schedule["ScheduleExpressionTimezone"] != "America/Los_Angeles":
        raise RuntimeError("schedule readback differs from the reviewed morning schedule")
    (args.verification.parent / "schedule-readback.json").write_text(json.dumps(schedule, indent=2, default=str) + "\n")
    progress("Verified: private pilot enabled daily at 06:00 America/Los_Angeles.")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--profile", required=True, help="approved SSO or assume-role profile; no credential fallback")
    parser.add_argument("--expected-account", required=True)
    parser.add_argument("--region", default="us-west-2")
    parser.add_argument("--stack", required=True)
    commands = parser.add_subparsers(dest="command", required=True)
    staging = commands.add_parser("stage", help="provision disabled schedule, run and replay the private worker")
    staging.add_argument("--bundle", type=Path, required=True)
    staging.add_argument("--model", default="qwen.qwen3-32b-v1:0")
    staging.add_argument("--seed-state", type=Path)
    staging.add_argument("--evidence", type=Path, required=True)
    activation = commands.add_parser("activate", help="enable only the schedule of a verified deployment")
    activation.add_argument("--verification", type=Path, required=True)
    args = parser.parse_args()
    if not re.fullmatch(r"[a-z][a-z0-9-]{2,38}", args.stack) or not re.fullmatch(r"\d{12}", args.expected_account):
        parser.error("use a short lowercase stack name and a twelve-digit expected account")
    if args.profile.strip() in {"", "default"}:
        # The default profile is whatever this machine last logged in as, which
        # is the ambient credential the approved profile exists to rule out.
        parser.error("name the approved profile; the default profile is not one")
    session = boto3.Session(profile_name=args.profile, region_name=args.region)
    account = session.client("sts").get_caller_identity()["Account"]
    if account != args.expected_account:
        raise RuntimeError("AWS account does not match the approved deployment")
    if args.command == "stage":
        stage(args, session, account)
    else:
        activate(args, session, account)


if __name__ == "__main__":
    main()
