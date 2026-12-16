"""Tests for publish_org_profile.py, run against scratch repos (no network).

Copy this file with the script and run it in the materials repo's CI:

    python3 -m unittest discover -s scripts -p 'test_*.py'

The fixtures take their names from the script's ADAPT block, so adapting the
org and repo names needs no change here. Two functions below must be adapted
with it: register_bytes writes what read_register reads, and never_bytes
writes what read_never_list reads.
"""

import hashlib
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path, PurePosixPath
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent))
import publish_org_profile as pop  # noqa: E402

ORG = pop.DOTGITHUB_REPO.split("/")[0]
ARCHIVE = pop.ARCHIVE_SEGMENT
# A name that SETTINGS_GLOB matches.
SETTINGS_FILE = pop.SETTINGS_GLOB.replace("*", "01")
TAG = "materials-v2099.01.0"
README = b"# Acme\n\n![banner](./assets/banner.png)\n"
IMAGE = bytes(range(256)) * 4
SETTINGS = f"""
[org]
login = "{ORG}"
description = "One line."
blog = "https://acme.example"

[profile]
"README.md" = "org-profile/acme-org-profile-readme-v01.md"
"assets/banner.png" = "brand/social/acme-social-og-1200x630-v01.png"

[root]
"SECURITY.md" = "org-profile/acme-org-profile-security-v01.md"
".github/ISSUE_TEMPLATE/bug.md" = "org-profile/acme-org-profile-issue-bug-v01.md"
"""


def register_bytes(entries: list[dict]) -> bytes:
    """The register file, in the format read_register reads. Adapt with it."""
    return json.dumps({"files": entries}).encode()


def never_bytes(patterns) -> bytes:
    """The never-publish list file, in the format read_never_list reads. Adapt with it."""
    return json.dumps({"never": patterns}).encode()


def sh(repo: Path, *args: str) -> str:
    return subprocess.run(["git", "-C", str(repo), *args], check=True, capture_output=True, text=True).stdout


def init(repo: Path) -> None:
    repo.mkdir(parents=True, exist_ok=True)
    sh(repo, "init", "-q", "-b", "main")
    sh(repo, "config", "user.email", "test@example.invalid")
    sh(repo, "config", "user.name", "Test")
    sh(repo, "config", "commit.gpgsign", "false")
    sh(repo, "config", "tag.gpgsign", "false")
    sh(repo, "config", "core.hooksPath", "/dev/null")


class Scratch(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())
        self.mat = self.tmp / "materials"
        self.dot = self.tmp / "dotgithub"
        init(self.mat)
        init(self.dot)
        sh(self.dot, "remote", "add", "origin", f"git@github.com:{pop.DOTGITHUB_REPO}.git")
        (self.dot / "profile" / "assets").mkdir(parents=True)
        (self.dot / "profile" / "README.md").write_text("old\n")
        (self.dot / "profile" / "assets" / "old-banner.png").write_bytes(b"old")
        (self.dot / "CODE_OF_CONDUCT.md").write_text("kept\n")
        sh(self.dot, "add", "-A")
        sh(self.dot, "commit", "-q", "-m", "start")

    def tearDown(self):
        subprocess.run(["rm", "-rf", str(self.tmp)], check=True)

    def release(self, files=None, settings=SETTINGS, register_override=None, tag=TAG, never_list=True, extra=None):
        files = dict(files or {
            "org-profile/acme-org-profile-readme-v01.md": README,
            "org-profile/acme-org-profile-security-v01.md": b"# Security\n",
            "org-profile/acme-org-profile-issue-bug-v01.md": b"---\nname: Bug\n---\n",
            "brand/social/acme-social-og-1200x630-v01.png": IMAGE,
        })
        files.update(extra or {})
        files[SETTINGS_FILE] = settings.encode()
        if never_list and pop.NEVER_LIST_PATH:
            files.setdefault(pop.NEVER_LIST_PATH, never_bytes([]))
        register = [{"path": p, "bytes": len(d), "sha256": hashlib.sha256(d).hexdigest()} for p, d in files.items()]
        for entry in register:
            entry.update((register_override or {}).get(entry["path"], {}))
        files[pop.REGISTER_PATH] = register_bytes(register)
        for p, d in files.items():
            (self.mat / p).parent.mkdir(parents=True, exist_ok=True)
            (self.mat / p).write_bytes(d)
        sh(self.mat, "add", "-A")
        sh(self.mat, "commit", "-q", "-m", "release")
        sh(self.mat, "tag", tag)

    def publish(self, **kw):
        return pop.publish(self.mat, self.dot, TAG, **kw)

    def assertRefused(self, fragment, tag=TAG):
        with self.assertRaises(pop.PublishError) as cm:
            pop.publish(self.mat, self.dot, tag)
        self.assertIn(fragment, str(cm.exception))
        return str(cm.exception)

    def fail_commits(self):
        hooks = self.tmp / "hooks"
        hooks.mkdir()
        (hooks / "pre-commit").write_text("#!/bin/sh\nexit 1\n")
        (hooks / "pre-commit").chmod(0o755)
        sh(self.dot, "config", "core.hooksPath", str(hooks))

    def assertUnchanged(self, head="main"):
        if head == "main":
            self.assertEqual(sh(self.dot, "branch", "--show-current").strip(), "main")
        else:
            self.assertEqual(sh(self.dot, "rev-parse", "HEAD").strip(), head)
            self.assertEqual(sh(self.dot, "branch", "--show-current").strip(), "")
        self.assertEqual(sh(self.dot, "status", "--porcelain", "--ignored"), "")
        self.assertEqual(sh(self.dot, "branch", "--list", f"profile/{TAG}"), "")
        self.assertEqual((self.dot / "profile/README.md").read_text(), "old\n")
        self.assertFalse((self.dot / "SECURITY.md").exists())


class PublishTests(Scratch):
    def test_publishes_on_a_local_branch_with_markers(self):
        self.release()
        self.assertEqual(self.publish(), 0)
        self.assertEqual(sh(self.dot, "branch", "--show-current").strip(), f"profile/{TAG}")
        self.assertEqual(sh(self.dot, "status", "--porcelain"), "")
        readme = (self.dot / "profile/README.md").read_bytes()
        first, rest = readme.split(b"\n", 1)
        self.assertEqual(first, f"<!-- generated from {pop.SOURCE_REPO}@{TAG}/org-profile/acme-org-profile-readme-v01.md; edit there -->".encode())
        self.assertEqual(rest, README)
        self.assertEqual((self.dot / "profile/assets/banner.png").read_bytes(), IMAGE)
        self.assertTrue((self.dot / "SECURITY.md").read_bytes().startswith(b"<!-- generated from"))

    def test_issue_templates_carry_no_marker(self):
        self.release()
        self.publish()
        self.assertEqual((self.dot / ".github/ISSUE_TEMPLATE/bug.md").read_bytes(), b"---\nname: Bug\n---\n")

    def test_removes_stale_profile_files_but_never_root_files(self):
        self.release()
        self.publish()
        self.assertFalse((self.dot / "profile/assets/old-banner.png").exists())
        self.assertEqual((self.dot / "CODE_OF_CONDUCT.md").read_text(), "kept\n")

    def test_reads_the_tag_not_the_working_tree(self):
        self.release()
        (self.mat / "org-profile/acme-org-profile-readme-v01.md").write_bytes(b"uncommitted edit\n")
        self.publish()
        self.assertTrue((self.dot / "profile/README.md").read_bytes().endswith(README))

    def test_dry_run_changes_nothing(self):
        self.release()
        self.assertEqual(self.publish(dry_run=True), 0)
        self.assertEqual(sh(self.dot, "branch", "--show-current").strip(), "main")
        self.assertEqual((self.dot / "profile/README.md").read_text(), "old\n")

    def test_second_publish_of_same_tag_is_a_no_op(self):
        self.release()
        self.publish()
        self.assertEqual(self.publish(), 0)
        self.assertEqual(len(sh(self.dot, "log", "--oneline").splitlines()), 2)

    def test_refuses_unregistered_file(self):
        settings = SETTINGS.replace('[root]', '[root]\n"FUNDING.yml" = "org-profile/acme-org-profile-funding-v01.yml"')
        self.release(settings=settings)
        self.assertRefused("not in the register")

    def test_refuses_hash_mismatch(self):
        self.release(register_override={"org-profile/acme-org-profile-readme-v01.md": {"sha256": "0" * 64}})
        self.assertRefused("does not match the register")

    def test_refuses_lfs_pointer(self):
        pointer = b"version https://git-lfs.github.com/spec/v1\noid sha256:" + b"a" * 64 + b"\nsize 1024\n"
        files = {
            "org-profile/acme-org-profile-readme-v01.md": README,
            "org-profile/acme-org-profile-security-v01.md": b"# Security\n",
            "org-profile/acme-org-profile-issue-bug-v01.md": b"x\n",
            "brand/social/acme-social-og-1200x630-v01.png": pointer,
        }
        self.release(files=files)
        self.assertRefused("LFS pointer")

    def test_refuses_archived_file(self):
        settings = SETTINGS.replace("brand/social/", f"brand/{ARCHIVE}/")
        files = {
            "org-profile/acme-org-profile-readme-v01.md": README,
            "org-profile/acme-org-profile-security-v01.md": b"# Security\n",
            "org-profile/acme-org-profile-issue-bug-v01.md": b"x\n",
            f"brand/{ARCHIVE}/acme-social-og-1200x630-v01.png": IMAGE,
        }
        self.release(files=files, settings=settings)
        self.assertRefused("archived")

    def test_refuses_bad_keys(self):
        for table, key in (
            ("profile", "../escape.md"), ("profile", "/abs.md"), ("root", ".git/config"), ("root", "profile/README.md"),
            ("profile", "a//b.md"), ("root", ".GIT/config"), ("root", "Profile/README.md"), ("profile", "x/.Git/hooks/pre-commit"),
            ("profile", "a\\b.md"), ("profile", ""), ("root", "./x.md"),
        ):
            with self.subTest(key=key):
                with self.assertRaises(pop.PublishError) as cm:
                    pop.check_key(key, table)
                self.assertIn("bad", str(cm.exception))
        pop.check_key("assets/banner.png", "profile")
        pop.check_key(".github/ISSUE_TEMPLATE/bug.md", "root")

    def test_single_file_issue_template_carries_no_marker(self):
        self.assertTrue(pop.is_template("ISSUE_TEMPLATE.md"))
        self.assertTrue(pop.is_template(".github/pull_request_template.md"))
        self.assertFalse(pop.is_template("SECURITY.md"))

    @unittest.skipUnless(pop.NEVER_LIST_PATH, "no never-publish list")
    def test_refuses_a_never_publish_file(self):
        settings = SETTINGS.replace("brand/social/acme-social-og-1200x630-v01.png", "brand/icons/acme-icon-x-v01.png")
        files = {
            "org-profile/acme-org-profile-readme-v01.md": README,
            "org-profile/acme-org-profile-security-v01.md": b"# Security\n",
            "org-profile/acme-org-profile-issue-bug-v01.md": b"x\n",
            "brand/icons/acme-icon-x-v01.png": IMAGE,
            pop.NEVER_LIST_PATH: never_bytes(["brand/icons/*"]),
        }
        self.release(files=files, settings=settings)
        self.assertRefused("never-publish")

    @unittest.skipUnless(pop.NEVER_LIST_PATH, "no never-publish list")
    def test_refuses_a_release_without_its_never_publish_list(self):
        self.release(never_list=False)
        self.assertRefused(f"never-publish list {pop.NEVER_LIST_PATH} is not in")

    @unittest.skipUnless(pop.NEVER_LIST_PATH, "no never-publish list")
    def test_refuses_a_never_publish_list_it_cannot_read(self):
        # A renamed key or a malformed list must not read as "nothing is refused".
        for data in (json.dumps({"nevr": ["brand/icons/*"]}).encode(), never_bytes("brand/icons/*"), never_bytes([1]), b"not json"):
            with self.subTest(data=data):
                self.tearDown()
                self.setUp()
                self.release(extra={pop.NEVER_LIST_PATH: data})
                self.assertRefused("can't be read")

    @unittest.skipUnless(shutil.which("git-lfs"), "git-lfs is not installed")
    def test_publishes_real_content_through_lfs(self):
        sh(self.mat, "lfs", "install", "--local", "--skip-repo")
        (self.mat / ".gitattributes").write_text("*.png filter=lfs diff=lfs merge=lfs -text\n")
        sh(self.mat, "add", ".gitattributes")
        self.release()
        stored = sh(self.mat, "show", f"{TAG}:brand/social/acme-social-og-1200x630-v01.png")
        self.assertTrue(stored.startswith("version https://git-lfs.github.com/spec/v1"))
        self.publish()
        self.assertEqual((self.dot / "profile/assets/banner.png").read_bytes(), IMAGE)

    def commit_symlink(self, link: str, target: str):
        path = self.dot / link
        if path.is_dir() and not path.is_symlink():
            subprocess.run(["rm", "-rf", str(path)], check=True)
        elif path.exists() or path.is_symlink():
            path.unlink()
        path.symlink_to(target)
        sh(self.dot, "add", "-A")
        sh(self.dot, "commit", "-q", "-m", "symlink")

    def test_refuses_to_write_through_a_symlinked_file(self):
        self.release()
        outside = self.tmp / "outside.txt"
        outside.write_text("untouched\n")
        self.commit_symlink("profile/README.md", "../../outside.txt")
        self.assertRefused("symlink")
        self.assertEqual(outside.read_text(), "untouched\n")

    def test_refuses_a_symlinked_profile_folder(self):
        self.release()
        self.commit_symlink("profile", ".")
        self.assertRefused("symlink")
        self.assertTrue((self.dot / ".git" / "HEAD").is_file())
        self.assertEqual(sh(self.dot, "branch", "--show-current").strip(), "main")

    def test_rolls_back_when_the_commit_fails(self):
        self.release()
        self.fail_commits()
        self.assertRefused("publish failed and was rolled back")
        self.assertUnchanged()

    def test_rolls_back_to_a_detached_head(self):
        self.release()
        start = sh(self.dot, "rev-parse", "HEAD").strip()
        sh(self.dot, "switch", "-q", "--detach")
        self.fail_commits()
        self.assertRefused("publish failed and was rolled back")
        self.assertUnchanged(head=start)

    def test_rolls_back_when_a_write_fails(self):
        # The first file is written, then the second write fails: the new file must go.
        self.release()
        real, calls = Path.write_bytes, []

        def flaky(path, data):
            calls.append(path)
            if len(calls) > 1:
                raise OSError("disk full")
            return real(path, data)

        with mock.patch.object(Path, "write_bytes", flaky):
            self.assertRefused("disk full")
        self.assertUnchanged()

    def test_says_when_the_rollback_did_not_finish(self):
        self.release()
        self.fail_commits()
        real = pop.git

        def git(repo, *args, **kw):
            if args[:1] == ("branch",) and "-D" in args:
                raise pop.PublishError("cannot delete")
            return real(repo, *args, **kw)

        with mock.patch.object(pop, "git", git):
            message = self.assertRefused("NOT fully rolled back")
        self.assertNotIn("was rolled back", message)

    def test_checks_the_commit_identity_before_switching_branch(self):
        self.release()
        sh(self.dot, "config", "--unset", "user.email")
        sh(self.dot, "config", "--unset", "user.name")
        sh(self.dot, "config", "user.useConfigOnly", "true")
        env = {k: v for k, v in os.environ.items() if not k.startswith(("GIT_AUTHOR_", "GIT_COMMITTER_", "EMAIL"))}
        env.update(GIT_CONFIG_GLOBAL=os.devnull, GIT_CONFIG_NOSYSTEM="1")
        with mock.patch.dict(os.environ, env, clear=True):
            self.assertRefused("GIT_AUTHOR_IDENT")
        self.assertEqual(sh(self.dot, "branch", "--show-current").strip(), "main")

    def test_adds_a_file_whose_name_looks_like_a_pathspec(self):
        # Without --literal-pathspecs, git reads ":(exclude)..." as "everything but", and the file is never added.
        self.release(settings=SETTINGS.replace("[root]", '[root]\n":(exclude)x.md" = "org-profile/acme-org-profile-security-v01.md"'))
        self.publish()
        self.assertEqual(sh(self.dot, "status", "--porcelain"), "")
        self.assertIn(":(exclude)x.md", sh(self.dot, "ls-files"))

    def test_publishes_a_non_ascii_name(self):
        name = "brand/social/acme-social-og-caf\u00e9-v01.png"
        self.release(settings=SETTINGS.replace("brand/social/acme-social-og-1200x630-v01.png", name), extra={name: IMAGE})
        self.publish()
        self.assertEqual((self.dot / "profile/assets/banner.png").read_bytes(), IMAGE)

    def test_skips_an_archived_settings_file(self):
        archived = str(PurePosixPath(SETTINGS_FILE).parent / ARCHIVE / PurePosixPath(SETTINGS_FILE).name)
        self.release(extra={archived: b"[profile]\n"})
        self.assertEqual(self.publish(), 0)

    def test_refuses_settings_without_a_readme(self):
        self.release(settings=SETTINGS.replace('"README.md"', '"OTHER.md"'))
        self.assertRefused("has no README.md")

    def test_refuses_two_targets_that_differ_only_by_case(self):
        self.release(settings=SETTINGS.replace("[root]", '"assets/Banner.png" = "brand/social/acme-social-og-1200x630-v01.png"\n\n[root]'))
        self.assertRefused("differ only by case")

    def test_refuses_a_target_that_differs_from_a_tracked_file_only_by_case(self):
        self.release(settings=SETTINGS.replace('"assets/banner.png"', '"assets/Old-Banner.png"'))
        self.assertRefused("differs only by case")
        self.assertUnchanged()

    def test_refuses_a_bad_tag_name(self):
        self.release()
        for tag in ("x..y", "x~1", "-x y", ""):
            with self.subTest(tag=tag):
                self.assertRefused("not a tag name", tag=tag)

    def test_matches_only_the_dotgithub_remote(self):
        owner, repo = pop.DOTGITHUB_REPO.split("/")
        good = (f"git@github.com:{pop.DOTGITHUB_REPO}.git", f"https://github.com/{pop.DOTGITHUB_REPO}", f"https://github.com/{owner.upper()}/{repo}.git")
        bad = (f"git@github.com:x{pop.DOTGITHUB_REPO}.git", f"https://github.com/{pop.DOTGITHUB_REPO}-old.git", f"git@github.com:{owner}/x{repo}.git")
        for url in good:
            self.assertTrue(pop.DOTGITHUB_REMOTE.search(url), url)
        for url in bad:
            self.assertFalse(pop.DOTGITHUB_REMOTE.search(url), url)

    def test_refuses_a_subfolder_of_the_checkout(self):
        self.release()
        with self.assertRaises(pop.PublishError) as cm:
            pop.publish(self.mat, self.dot / "profile", TAG)
        self.assertIn("top of the .github checkout", str(cm.exception))

    def test_refuses_a_checkout_that_is_not_dotgithub(self):
        self.release()
        sh(self.dot, "remote", "set-url", "origin", f"git@github.com:{ORG}/website.git")
        self.assertRefused(f"not a {pop.DOTGITHUB_REPO} checkout")

    def test_refuses_a_dirty_checkout(self):
        self.release()
        (self.dot / "profile/README.md").write_text("edited by hand\n")
        self.assertRefused("uncommitted changes")

    def test_refuses_a_missing_tag(self):
        with self.assertRaises(pop.PublishError) as cm:
            pop.publish(self.mat, self.dot, "nope")
        self.assertIn("no such tag", str(cm.exception))


class OrgTests(Scratch):
    def fake_gh(self, live):
        calls = []

        def gh(*args):
            calls.append(args)
            return json.dumps(live) if args[:2] == ("api", f"orgs/{ORG}") else ""

        self.calls = calls
        return gh

    def run_org(self, live, apply=False, settings=SETTINGS):
        self.release(settings=settings)
        original = pop.gh
        pop.gh = self.fake_gh(live)
        try:
            return pop.org(self.mat, TAG, apply)
        finally:
            pop.gh = original

    def test_no_drift(self):
        self.assertEqual(self.run_org({"description": "One line.", "blog": "https://acme.example", "email": "x@y"}), 0)

    def test_null_equals_empty_string(self):
        settings = SETTINGS.replace('blog = "https://acme.example"', 'blog = "https://acme.example"\nemail = ""')
        self.assertEqual(self.run_org({"description": "One line.", "blog": "https://acme.example", "email": None}, settings=settings), 0)

    def test_omitted_field_is_ignored(self):
        # email is not in [org], so a live value is left alone.
        self.assertEqual(self.run_org({"description": "One line.", "blog": "https://acme.example", "email": "personal@example.invalid"}), 0)

    def test_drift_fails_without_apply(self):
        self.assertEqual(self.run_org({"description": "Old.", "blog": "https://acme.example"}), 1)
        self.assertEqual(len(self.calls), 1)

    def assertOrgRefuses(self, line):
        settings = SETTINGS.replace('blog = "https://acme.example"', f'blog = "https://acme.example"\n{line}')
        with self.assertRaises(pop.PublishError) as cm:
            self.run_org({}, settings=settings)
        self.assertIn("is not one of", str(cm.exception))

    def assertLoginRefused(self, settings, fragment):
        with self.assertRaises(pop.PublishError) as cm:
            self.run_org({}, settings=settings)
        self.assertIn(fragment, str(cm.exception))
        self.assertEqual(self.calls, [])

    def test_refuses_no_login(self):
        self.assertLoginRefused(SETTINGS.replace(f'login = "{ORG}"\n', ""), "has no login")

    def test_refuses_a_login_that_is_not_the_dotgithub_owner(self):
        self.assertLoginRefused(SETTINGS.replace(f'login = "{ORG}"', 'login = "someone-else"'), "owner of DOTGITHUB_REPO")

    def test_refuses_an_unknown_org_field(self):
        self.assertOrgRefuses('website = "https://acme.example"')

    def test_refuses_a_non_string_org_field(self):
        self.assertOrgRefuses("email = true")

    def test_apply_patches_only_drifted_fields(self):
        self.assertEqual(self.run_org({"description": "Old.", "blog": "https://acme.example"}, apply=True), 0)
        patch = self.calls[-1]
        self.assertEqual(patch[:4], ("api", "-X", "PATCH", f"orgs/{ORG}"))
        self.assertEqual(patch[4:], ("-f", "description=One line."))


if __name__ == "__main__":
    unittest.main()
