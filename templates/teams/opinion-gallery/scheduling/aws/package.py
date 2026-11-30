"""Build a reviewed, Linux-compatible Lambda zip. Does not access AWS."""

from __future__ import annotations

import argparse
import hashlib
import json
import shutil
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path

import yaml

PACK = Path(__file__).resolve().parents[2]
HERE = Path(__file__).resolve().parent
# The worker is this scheduler's adapter, kept beside it rather than in the
# package: the package depends on no cloud.
sys.path.insert(0, str(PACK / "src"))
sys.path.insert(0, str(HERE))

from aws_worker import contract_digest, validate_private_contract
from opinion_gallery.contract import load_contract


def copy_contract(source: Path, target: Path) -> str:
    contract = load_contract(source)
    contract.config.provider.profile = ""
    contract.config.provider.api_key_env = ""
    validate_private_contract(contract)
    paths = [source / name for name in ("config.yml", "shared.md", "guardrails.md")]
    paths += list((source / "personas").glob("*/persona.md"))
    paths += list((source / "personas").glob("*/knowledge/*.md"))
    for path in paths:
        if path.is_symlink() or any(parent.is_symlink() for parent in path.parents if parent != source.parent):
            raise ValueError(f"contract symlinks are not packaged: {path.name}")
        destination = target / path.relative_to(source)
        destination.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(path, destination)
    raw = yaml.safe_load((target / "config.yml").read_text())
    raw["provider"]["profile"], raw["provider"]["api_key_env"] = "", ""
    raw["output"]["github"] = {"repo": "", "labels": [], "assignees": []}
    (target / "config.yml").write_text(yaml.safe_dump(raw, sort_keys=False))
    return contract_digest(load_contract(target))


def write_zip(root: Path, output: Path) -> None:
    with zipfile.ZipFile(output, "x") as archive:
        for path in sorted(root.rglob("*")):
            if not path.is_file() or "__pycache__" in path.parts or path.suffix == ".pyc":
                continue
            entry = zipfile.ZipInfo(path.relative_to(root).as_posix(), date_time=(2020, 1, 1, 0, 0, 0))
            entry.compress_type, entry.external_attr = zipfile.ZIP_DEFLATED, 0o644 << 16
            archive.writestr(entry, path.read_bytes())
    output.chmod(0o600)


def build(contract: Path, output: Path) -> dict:
    if output.exists():
        raise ValueError("output already exists; preserve previous release artifacts")
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="gallery-package-") as folder:
        root = Path(folder)
        payload = root / "payload"
        payload.mkdir()
        requirements = root / "requirements.txt"
        with requirements.open("w") as stream:
            subprocess.run(
                ["uv", "export", "--locked", "--no-dev", "--extra", "bedrock", "--no-emit-project"],
                cwd=PACK, stdout=stream, check=True,
            )
        subprocess.run([
            "uv", "pip", "install", "--require-hashes", "--no-deps", "--only-binary=:all:",
            "--python-platform", "x86_64-manylinux2014", "--python-version", "3.12",
            "--target", str(payload), "-r", str(requirements),
        ], check=True)
        shutil.copytree(PACK / "src" / "opinion_gallery", payload / "opinion_gallery",
                        ignore=shutil.ignore_patterns("__pycache__", "*.pyc"))
        shutil.copy2(HERE / "aws_worker.py", payload / "aws_worker.py")
        digest = copy_contract(contract.resolve(), payload / "contract")
        shutil.copy2(requirements, payload / "BUILD-REQUIREMENTS.txt")
        write_zip(payload, output)
    manifest = {
        "sha256": hashlib.sha256(output.read_bytes()).hexdigest(), "bytes": output.stat().st_size,
        "contract_sha256": digest, "runtime": "python3.12", "architecture": "x86_64",
    }
    output.with_suffix(".json").write_text(json.dumps(manifest, indent=2) + "\n")
    return manifest


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--contract", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    print(json.dumps(build(args.contract, args.output), indent=2))
