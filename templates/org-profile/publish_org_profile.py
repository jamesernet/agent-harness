#!/usr/bin/env python3
"""Publish an org profile from a materials repo into the org's .github repo, and check the org settings.

    python3 scripts/publish_org_profile.py publish <path to .github checkout> --tag <tag> [--dry-run]
    python3 scripts/publish_org_profile.py org --tag <tag> [--apply]

THIS FILE IS THE REFERENCE. Copy it, with test_publish_org_profile.py, into the
org's materials repo (for example as scripts/), adapt the block marked "ADAPT
WHEN COPYING", and run the tests in that repo's CI. Each org owns its copy. See
"The org profile is a public subset" in rules/materials-flow.md, and
settings.example.toml beside this file.

Everything is read at a release tag, never from the working tree: the settings
file (the one registered file matching SETTINGS_GLOB), the register and every
published file.

publish copies each [profile] and [root] file from the settings into the
.github checkout. Each file must be registered at the tag, outside the archive
folder, off the never-publish list, real content rather than an LFS pointer,
and the registered size and SHA-256. Markdown files get a generated-from line
on line 1, except issue and pull request templates. Tracked files under
profile/ that are no longer listed are removed; nothing outside profile/ is
ever removed, and nothing is written through a symlink. The result is
committed on a new local branch, profile/<tag>, cut from the checkout's
current HEAD; a failure rolls the checkout back. Nothing is pushed: that's the
owner's call.

org compares the settings' [org] table with `gh api orgs/<login>`. A field
the table leaves out is ignored, and an unset (null) field equals "". Only the
fields in ORG_FIELDS are allowed, as strings. It exits 1 on drift; --apply
PATCHes only the fields that drift.

Needs Python 3.11+ (tomllib), git, git-lfs for LFS-stored files, and gh for org.
"""

import argparse
import fnmatch
import hashlib
import json
import re
import subprocess
import sys
import tomllib
from pathlib import Path, PurePosixPath

# --- ADAPT WHEN COPYING ------------------------------------------------------

# The materials repo's root, as seen from where this script sits in it.
ROOT = Path(__file__).resolve().parent.parent

# Named in the generated-from line on every published Markdown file.
SOURCE_REPO = "acme-labs/materials"

# The publish target. A checkout whose origin isn't this repo is refused.
DOTGITHUB_REPO = "acme-labs/.github"

# The settings file: exactly one current registered file must match.
SETTINGS_GLOB = "org-profile/*-org-profile-settings-v*.toml"

# A path segment that marks a superseded file. Such a file is never published.
ARCHIVE_SEGMENT = "90-archive"

# The site publish step's list of files it refuses to publish, such as
# license-restricted icons or fonts: (file in the materials repo, JSON key
# holding a list of glob patterns). Shared, so the two steps can't disagree.
# None only if the repo has no such list yet; the rule says to add one.
NEVER_LIST: tuple[str, str] | None = ("site-kit.json", "never")

# The register: a file in the materials repo, read by read_register below.
REGISTER_PATH = "file-register.json"


def read_register(data: bytes) -> dict[str, dict]:
    """The register as {path: entry}; each entry needs "bytes" and "sha256".

    Adapt this to the materials repo's register format. This reads
    {"files": [{"path": ..., "bytes": ..., "sha256": ...}, ...]}.
    """
    return {f["path"]: f for f in json.loads(data)["files"]}


# --- END OF ADAPT BLOCK ------------------------------------------------------

LFS_HEADER = b"version https://git-lfs.github.com/spec/v1"
DOTGITHUB_REMOTE = re.compile(r"[:/]" + re.escape(DOTGITHUB_REPO) + r"(\.git)?$", re.IGNORECASE)
ORG_FIELDS = {"name", "description", "blog", "email", "location", "company", "twitter_username"}


class PublishError(Exception):
    pass


def git(repo: Path, *args: str, stdin: bytes | None = None) -> bytes:
    r = subprocess.run(["git", "-C", str(repo), *args], input=stdin, capture_output=True)
    if r.returncode != 0:
        out = (r.stderr + r.stdout).decode(errors="replace").strip()
        raise PublishError(f"git {' '.join(args)} failed (exit {r.returncode}): {out}")
    return r.stdout


def gh(*args: str) -> str:
    """Run gh and return stdout. Tests replace this."""
    r = subprocess.run(["gh", *args], capture_output=True, text=True)
    if r.returncode != 0:
        raise PublishError(f"gh {' '.join(args)}: {r.stderr.strip()}")
    return r.stdout


def is_pointer(data: bytes) -> bool:
    return data.startswith(LFS_HEADER) and len(data) < 1024


class Release:
    """The materials repo as of one tag."""

    def __init__(self, root: Path, tag: str):
        self.root, self.tag = root, tag
        try:
            # Resolve once, so every read sees the same commit even if the tag moves.
            self.commit = git(root, "rev-parse", "--verify", "--quiet", f"refs/tags/{tag}^{{commit}}").decode().strip()
        except PublishError:
            raise PublishError(f"no such tag: {tag}")
        self.paths = set(git(root, "ls-tree", "-r", "--name-only", self.commit).decode().splitlines())
        self.register = read_register(self.show(REGISTER_PATH))
        self.never: list[str] = []
        if NEVER_LIST is not None:
            path, key = NEVER_LIST
            if path not in self.paths:
                raise PublishError(f"never-publish list {path} is not in {tag}")
            self.never = json.loads(self.show(path)).get(key, [])

    def show(self, rel: str) -> bytes:
        if rel not in self.paths:
            raise PublishError(f"not in {self.tag}: {rel}")
        return git(self.root, "show", f"{self.commit}:{rel}")

    def settings_path(self) -> str:
        hits = sorted(p for p in self.register if fnmatch.fnmatchcase(p, SETTINGS_GLOB) and ARCHIVE_SEGMENT not in p.split("/"))
        if len(hits) != 1:
            raise PublishError(f"expected one registered settings file matching {SETTINGS_GLOB} at {self.tag}, found {hits or 'none'}")
        return hits[0]

    def settings(self) -> dict:
        return tomllib.loads(self.show(self.settings_path()).decode())

    def content(self, rel: str) -> bytes:
        """A registered, current file's real bytes, checked against the register."""
        entry = self.register.get(rel)
        if entry is None:
            raise PublishError(f"not in the register at {self.tag}: {rel}")
        if ARCHIVE_SEGMENT in rel.split("/"):
            raise PublishError(f"archived, not current: {rel}")
        if any(fnmatch.fnmatchcase(rel, n) for n in self.never):
            raise PublishError(f"on the never-publish list: {rel}")
        data = self.show(rel)
        if is_pointer(data):
            r = subprocess.run(["git", "-C", str(self.root), "lfs", "smudge", "--", rel], input=data, capture_output=True)
            if r.returncode != 0 or is_pointer(r.stdout):
                raise PublishError(f"LFS pointer, not content (run `git lfs fetch origin {self.tag}`): {rel}")
            data = r.stdout
        if len(data) != entry["bytes"] or hashlib.sha256(data).hexdigest() != entry["sha256"]:
            raise PublishError(f"does not match the register: {rel}")
        return data


def check_key(key: str, table: str) -> None:
    # Case-insensitive, because macOS and Windows checkouts are: ".GIT/config" is .git/config there.
    parts = key.lower().split("/")
    bad = (
        not key
        or key.startswith("/")
        or "\\" in key
        or any(part in ("", ".", "..", ".git") for part in parts)
        or (table == "root" and parts[0] == "profile")
    )
    if bad:
        raise PublishError(f"bad [{table}] key: {key!r}")


def is_template(target: str) -> bool:
    """Issue and pull request templates pre-fill every new issue or PR, so they carry no marker."""
    low = target.lower()
    stem = PurePosixPath(low).stem
    return stem in ("issue_template", "pull_request_template") or "/issue_template/" in f"/{low}" or "/pull_request_template/" in f"/{low}"


def marker(tag: str, rel: str) -> bytes:
    return f"<!-- generated from {SOURCE_REPO}@{tag}/{rel}; edit there -->\n".encode()


def plan(release: Release) -> dict[str, bytes]:
    """Target path in the .github repo -> bytes to write."""
    settings = release.settings()
    out: dict[str, bytes] = {}
    for table, prefix in (("profile", "profile/"), ("root", "")):
        for key, rel in settings.get(table, {}).items():
            check_key(key, table)
            target = prefix + key
            data = release.content(rel)
            if target.lower().endswith(".md") and not is_template(target):
                data = marker(release.tag, rel) + data
            out[target] = data
    if "profile/README.md" not in out:
        raise PublishError("[profile] has no README.md")
    return out


def publish(root: Path, dotgithub: Path, tag: str, dry_run: bool = False) -> int:
    release = Release(root, tag)
    files = plan(release)

    top = Path(git(dotgithub, "rev-parse", "--show-toplevel").decode().strip()).resolve()
    if top != dotgithub.resolve():
        raise PublishError(f"give the top of the .github checkout ({top}), not {dotgithub}")
    dotgithub = top
    remote = git(dotgithub, "remote", "get-url", "origin").decode().strip()
    if not DOTGITHUB_REMOTE.search(remote):
        raise PublishError(f"not a {DOTGITHUB_REPO} checkout (origin is {remote})")
    if git(dotgithub, "status", "--porcelain").strip():
        raise PublishError(f"{dotgithub} has uncommitted changes")
    git(dotgithub, "var", "GIT_AUTHOR_IDENT")  # fail before switching branch, not at commit

    tracked = git(dotgithub, "ls-files", "-z", "--", "profile/").decode().split("\0")
    stale = sorted(set(filter(None, tracked)) - set(files))
    for t in [*files, *stale]:
        refuse_symlinks(dotgithub, t)
    changed = sorted(t for t, data in files.items() if not (dotgithub / t).is_file() or (dotgithub / t).read_bytes() != data)

    for t in changed:
        print(f"  write  {t}")
    for t in stale:
        print(f"  remove {t}")
    if not changed and not stale:
        print(f".github already matches {tag}")
        return 0
    print(f"{len(changed)} to write, {len(stale)} to remove")
    if dry_run:
        return 0

    branch = f"profile/{tag}"
    if git(dotgithub, "branch", "--list", branch).strip():
        raise PublishError(f"branch {branch} already exists in {dotgithub}")
    git(dotgithub, "switch", "-q", "-c", branch)
    try:
        for t in stale:
            (dotgithub / t).unlink()
        for t in changed:
            (dotgithub / t).parent.mkdir(parents=True, exist_ok=True)
            (dotgithub / t).write_bytes(files[t])
        git(dotgithub, "--literal-pathspecs", "add", "-A", "--", *stale, *changed)
        git(dotgithub, "commit", "-q", "-m", f"Publish the org profile from {SOURCE_REPO}@{tag}")
    except (PublishError, OSError) as e:
        rollback(dotgithub, branch, changed)
        raise PublishError(f"publish failed and was rolled back: {e}")
    print(f"committed on {branch} in {dotgithub}; not pushed")
    return 0


def refuse_symlinks(dotgithub: Path, target: str) -> None:
    """Refuse a target that is, or sits under, a symlink: a write or unlink would follow it."""
    path = dotgithub
    for part in target.split("/"):
        path = path / part
        if path.is_symlink():
            raise PublishError(f"symlink in the .github checkout, refusing to write through it: {path.relative_to(dotgithub)}")
    if not path.resolve().is_relative_to(dotgithub):
        raise PublishError(f"resolves outside the .github checkout: {target}")


def rollback(dotgithub: Path, branch: str, written: list[str]) -> None:
    """Put the checkout back on its previous branch, as it was, and drop the half-made branch."""
    for args in (("reset", "-q", "--hard"), ("--literal-pathspecs", "clean", "-fdq", "--", *written), ("switch", "-q", "-"), ("branch", "-q", "-D", branch)):
        try:
            git(dotgithub, *args)
        except PublishError as e:
            print(f"rollback step failed, check {dotgithub} by hand: {e}", file=sys.stderr)


def org(root: Path, tag: str, apply: bool = False) -> int:
    wanted = dict(Release(root, tag).settings().get("org", {}))
    login = wanted.pop("login", None)
    if not login:
        raise PublishError("[org] has no login")
    for k, v in wanted.items():
        if k not in ORG_FIELDS or not isinstance(v, str):
            raise PublishError(f"[org] {k} is not one of {sorted(ORG_FIELDS)} as a string")
    live = json.loads(gh("api", f"orgs/{login}"))
    drift = {k: v for k, v in wanted.items() if (live.get(k) or "") != (v or "")}
    if not drift:
        print(f"org {login}: no drift ({', '.join(sorted(wanted)) or 'no fields'} checked)")
        return 0
    for k, v in drift.items():
        print(f"  {k}: live {live.get(k)!r}, settings {v!r}")
    if not apply:
        print(f"org {login}: {len(drift)} field(s) drift; rerun with --apply to PATCH them")
        return 1
    gh("api", "-X", "PATCH", f"orgs/{login}", *[a for k, v in drift.items() for a in ("-f", f"{k}={v}")])
    print(f"org {login}: patched {', '.join(drift)}")
    return 0


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    sub = ap.add_subparsers(dest="cmd", required=True)
    p = sub.add_parser("publish", help="copy the profile into a .github checkout, on a local branch")
    p.add_argument("dotgithub", type=Path)
    p.add_argument("--tag", required=True)
    p.add_argument("--dry-run", action="store_true")
    o = sub.add_parser("org", help="check the org's description, website and email against the settings")
    o.add_argument("--tag", required=True)
    o.add_argument("--apply", action="store_true", help="PATCH the fields that drift")
    args = ap.parse_args()
    try:
        if args.cmd == "publish":
            return publish(ROOT, args.dotgithub, args.tag, args.dry_run)
        return org(ROOT, args.tag, args.apply)
    except PublishError as e:
        print(f"error: {e}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
