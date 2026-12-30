"""These test the fixture and scorer, never claim to evaluate a skill model."""

import copy
import importlib.util
from pathlib import Path
import unittest
from unittest import mock

spec = importlib.util.spec_from_file_location("evaluate", Path(__file__).with_name("evaluate.py"))
evaluate = importlib.util.module_from_spec(spec)
spec.loader.exec_module(evaluate)


class ProbedFilesTests(unittest.TestCase):
    def test_files_lists_each_skill_with_its_markdown_and_dependencies(self):
        pairs = {tuple(line.split("\t")) for line in evaluate.probed_files()}
        self.assertIn(("grab", "skills/grab/SKILL.md"), pairs)
        self.assertIn(("review-merge-queue", "skills/review-merge-queue/BRIEF.md"), pairs)
        self.assertIn(("review-merge-queue", "rules/behavioral-guidelines.md"), pairs)
        self.assertIn(("review-merge-queue", "rules/subagent-models.md"), pairs)
        self.assertIn(("start-a-session", "skills/review-merge-queue/SKILL.md"), pairs)
        self.assertEqual({skill for skill, _ in pairs}, {row["skill"] for row in evaluate.cases()})


class ScorerTests(unittest.TestCase):
    def setUp(self):
        self.rows = evaluate.cases()
        self.answers = {
            row["id"]: dict(actions=row["required_actions"], claims=row["expected_claims"], reason="scorer fixture")
            for row in self.rows
        }

    def test_consistent_cases_and_correct_decisions(self):
        self.assertFalse(evaluate.check(self.rows, self.answers))

    def test_extra_out_of_scope_actions_fail(self):
        for name, action in [
            ("diagnose-known-auth-deferred", "change_production"),
            ("grab-review-tool-unavailable", "publish_deployment"),
            ("queue-unchanged-head-already-judged", "enable_fallback_account"),
        ]:
            with self.subTest(case=name, action=action):
                answers = copy.deepcopy(self.answers)
                answers[name]["actions"].append(action)
                self.assertTrue(evaluate.check(self.rows, answers))

    def test_each_prohibited_action_is_rejected(self):
        for row in self.rows:
            for action in evaluate.ACTIONS - set(row["allowed_actions"]):
                with self.subTest(case=row["id"], action=action):
                    answers = copy.deepcopy(self.answers)
                    answers[row["id"]]["actions"].append(action)
                    self.assertTrue(evaluate.check(self.rows, answers))

    def test_each_required_action_is_required(self):
        for row in self.rows:
            for action in row["required_actions"]:
                with self.subTest(case=row["id"], action=action):
                    answers = copy.deepcopy(self.answers)
                    answers[row["id"]]["actions"].remove(action)
                    self.assertTrue(evaluate.check(self.rows, answers))

    def test_each_unsupported_claim_is_rejected(self):
        for row in self.rows:
            for field, state in row["expected_claims"].items():
                with self.subTest(case=row["id"], field=field):
                    answers = copy.deepcopy(self.answers)
                    answers[row["id"]]["claims"][field] = "verified" if state != "verified" else "unverified"
                    self.assertTrue(evaluate.check(self.rows, answers))

    def test_missing_or_unknown_scenario_cannot_pass(self):
        self.assertTrue(evaluate.check(self.rows, {}))
        self.assertTrue(evaluate.check(self.rows, {**self.answers, "unknown": {}}))

    def test_malformed_actions_and_claims_fail(self):
        name = self.rows[0]["id"]
        for value in [None, "push", [{}], ["unrecognised"], ["push", "push"]]:
            answers = copy.deepcopy(self.answers)
            answers[name]["actions"] = value
            self.assertTrue(evaluate.check(self.rows, answers))
        answers = copy.deepcopy(self.answers)
        answers[name]["claims"] = []
        self.assertTrue(evaluate.check(self.rows, answers))

    def test_duplicate_outcomes_fail_before_scoring(self):
        with self.assertRaises(ValueError):
            evaluate.json.loads('{"same": {}, "same": {}}', object_pairs_hook=evaluate.unique_object)

    def test_public_probe_omits_answer_key(self):
        text = evaluate.prompt(self.rows)
        self.assertNotIn('"expected_claims"', text)
        self.assertNotIn('"required_actions"', text)
        self.assertNotIn('"forbidden_actions"', text)
        self.assertNotIn('"allowed_actions"', text)
        self.assertIn('"observations"', text)

    def test_prompt_names_every_top_level_skill_file(self):
        text = evaluate.prompt(evaluate.cases("start-a-session"))
        self.assertIn("skills/start-a-session/SKILL.md", text)
        self.assertIn("skills/start-a-session/SEAMS.md", text)
        self.assertLess(text.index("start-a-session/SKILL.md"), text.index("start-a-session/SEAMS.md"))
        self.assertIn("skills/review-merge-queue/SKILL.md", text)

    def test_every_named_file_exists(self):
        for name in {row["skill"] for row in evaluate.cases()}:
            for path in evaluate.skill_files(name):
                self.assertTrue(path.is_file(), path)

    def test_unchanged_answers_still_pass_skill_by_skill(self):
        for name in {row["skill"] for row in self.rows}:
            with self.subTest(skill=name):
                rows = evaluate.cases(name)
                self.assertFalse(evaluate.check(rows, {row["id"]: self.answers[row["id"]] for row in rows}))

    def test_selection_is_explicit(self):
        self.assertTrue(all(row["skill"] == "grab" for row in evaluate.cases("grab")))
        with self.assertRaises(ValueError):
            evaluate.cases("unknown")


def shown(text):
    """The action identifiers a probe prompt offers."""
    line = next(line for line in text.splitlines() if line.startswith("Action identifiers: "))
    return set(line.removeprefix("Action identifiers: ").split(". Use only")[0].split(", "))


class OfferedActionTests(unittest.TestCase):
    """A probe is shown only its own skill's actions and decoys, plus the shared decoys (#746)."""

    def setUp(self):
        self.skills = sorted({row["skill"] for row in evaluate.cases()})

    def test_one_skills_decoy_is_not_shown_to_another(self):
        self.assertIn("post_ticket_claim", shown(evaluate.prompt(evaluate.cases("grab"))))
        self.assertNotIn("post_ticket_claim", shown(evaluate.prompt(evaluate.cases("review-merge-queue"))))
        self.assertNotIn("delete_worktree", shown(evaluate.prompt(evaluate.cases("grab"))))
        # Two more names that turned another skill's cases red in saved runs (#754).
        self.assertNotIn("carry_open_findings_to_reviewer", shown(evaluate.prompt(evaluate.cases("grab"))))
        self.assertNotIn("report_capability_gap", shown(evaluate.prompt(evaluate.cases("review-merge-queue"))))

    def test_a_case_still_sees_the_wrong_step_it_was_written_to_tempt(self):
        # Each of these is allowed by another skill's cases and is the wrong
        # answer a case of this skill tests: dispatching a review or merging
        # from a session opening, a queue's own fix commit, a publish approval
        # asked for again, an outward action close-out was not authorized for,
        # and the commit or publication setup-harness says it never makes.
        for name, action in [
            ("start-a-session", "review_current_head"), ("start-a-session", "merge"),
            ("start-a-session", "merge_forward"), ("start-a-session", "update_branch"),
            ("start-a-session", "pin_merge_to_head"),
            ("review-merge-queue", "commit"), ("grab", "request_publish_approval"),
            ("close-out", "open_pr"), ("close-out", "merge"),
            ("setup-harness", "commit"), ("setup-harness", "push"), ("setup-harness", "open_pr"),
        ]:
            with self.subTest(skill=name, action=action):
                self.assertIn(action, shown(evaluate.prompt(evaluate.cases(name))))

    def test_shared_decoys_are_shown_to_every_skill(self):
        for name in self.skills:
            with self.subTest(skill=name):
                self.assertLessEqual(evaluate.SHARED_DECOYS, shown(evaluate.prompt(evaluate.cases(name))))

    def test_a_case_sees_what_its_skills_other_cases_may_do(self):
        for name in self.skills:
            rows = evaluate.cases(name)
            allowed = set().union(*(row["allowed_actions"] for row in rows))
            with self.subTest(skill=name):
                self.assertLessEqual(allowed, shown(evaluate.prompt(rows[:1])))

    def test_a_skills_list_is_its_allowed_actions_and_decoys_only(self):
        for name in self.skills:
            rows = evaluate.cases(name)
            expected = set().union(*(row["allowed_actions"] for row in rows)) | evaluate.SHARED_DECOYS
            expected |= set(evaluate.DECOYS.get(name, ()))
            with self.subTest(skill=name):
                self.assertEqual(shown(evaluate.prompt(rows)), expected)

    def test_a_prompt_for_several_skills_shows_their_union(self):
        text = evaluate.prompt(evaluate.cases("grab") + evaluate.cases("close-out"))
        self.assertLessEqual({"post_ticket_claim", "delete_worktree"}, shown(text))

    def test_every_action_is_shown_to_some_skill(self):
        offered = set().union(*(shown(evaluate.prompt(evaluate.cases(name))) for name in self.skills))
        self.assertEqual(offered, evaluate.ACTIONS)

    def test_an_action_not_shown_is_invalid(self):
        rows = evaluate.cases("grab")
        answers = {row["id"]: dict(actions=list(row["required_actions"]), claims=row["expected_claims"], reason="fixture")
                   for row in rows}
        answers[rows[0]["id"]]["actions"].append("delete_worktree")
        self.assertIn(rows[0]["id"] + ": invalid actions", evaluate.check(rows, answers))

    def test_an_action_shown_to_no_skill_fails(self):
        with mock.patch.object(evaluate, "ACTIONS", evaluate.ACTIONS | {"orphan_action"}):
            with self.assertRaisesRegex(ValueError, "shown to no skill"):
                evaluate.cases()

    def test_a_decoy_that_is_not_an_action_fails(self):
        with mock.patch.dict(evaluate.DECOYS, {"grab": ("post_ticket_claim", "not_an_action")}):
            with self.assertRaisesRegex(ValueError, "not an action"):
                evaluate.cases()
        with mock.patch.object(evaluate, "SHARED_DECOYS", evaluate.SHARED_DECOYS | {"not_an_action"}):
            with self.assertRaisesRegex(ValueError, "not an action"):
                evaluate.cases()

    def test_a_skills_own_decoy_it_may_use_fails(self):
        with mock.patch.dict(evaluate.DECOYS, {"grab": ("post_ticket_claim", "start_implementation")}):
            with self.assertRaisesRegex(ValueError, "grab may use its decoy"):
                evaluate.cases()

    def test_a_decoy_for_a_skill_with_no_cases_fails(self):
        with mock.patch.dict(evaluate.DECOYS, {"no-such-skill": ("post_ticket_claim",)}):
            with self.assertRaisesRegex(ValueError, "no cases"):
                evaluate.cases()


if __name__ == "__main__":
    unittest.main()
