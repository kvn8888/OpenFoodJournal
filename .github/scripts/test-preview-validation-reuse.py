import runpy
import unittest
from pathlib import Path

rules = runpy.run_path(str(Path(__file__).with_name("preview-validation-reuse.py")))
find_validation = rules["find_validation"]


class ReuseTests(unittest.TestCase):
    repo = "owner/OFJ"
    sha = "1" * 40
    head = "2" * 40
    tested = "3" * 40
    tree = "4" * 40

    def setUp(self):
        root = f"repos/{self.repo}"
        self.pr = dict(number=177, merged_at="now", merge_commit_sha=self.sha,
                       base=dict(ref="testflight", repo=dict(full_name=self.repo)),
                       head=dict(sha=self.head, repo=dict(full_name=self.repo)))
        self.run = dict(id=9, run_attempt=2, head_sha=self.head, path=rules["WORKFLOW"],
                        event="pull_request", status="completed", conclusion="success",
                        head_repository=dict(full_name=self.repo), html_url="run-url")
        self.steps = [dict(name=name, conclusion="success") for name in rules["REQUIRED_STEPS"]]
        self.steps.append(dict(name=f"Validated PR 177 at {self.tested}", conclusion="success"))
        self.commit = dict(sha=self.tested, tree=dict(sha=self.tree),
                           parents=[dict(sha="base"), dict(sha=self.head)])
        self.responses = {
            f"{root}/commits/{self.sha}/pulls": [self.pr],
            f"{root}/actions/workflows/cloud-ci.yml/runs?event=pull_request&head_sha={self.head}&per_page=1":
                dict(workflow_runs=[self.run]),
            f"{root}/actions/runs/9/attempts/2/jobs":
                dict(jobs=[dict(name="Compile and unit tests", conclusion="success", steps=self.steps)]),
            f"{root}/git/commits/{self.tested}": self.commit,
        }

    def lookup(self):
        return find_validation(self.repo, self.sha, self.tree, self.responses.__getitem__)

    def test_only_reuse_rules_force_full_validation(self):
        machinery = set(rules["REUSE_MACHINERY"])
        self.assertIn(".github/scripts/preview-validation-reuse.py", machinery)
        # The PR already ran these on the same tree; they must not block reuse.
        for path in (".github", "ci", "ci_scripts", ".github/workflows/cloud-ci.yml",
                     ".github/workflows/screenshots.yml"):
            self.assertNotIn(path, machinery)

    def test_squash_merge_with_the_same_tree(self):
        self.assertEqual(self.lookup(), "run-url")

    def test_split_gate_needs_evidence_from_the_same_attempt(self):
        jobs = self.responses["repos/owner/OFJ/actions/runs/9/attempts/2/jobs"]["jobs"]
        gate = jobs[0]
        marker = self.steps[-1]
        accepted = dict(name="Accepted parallel Xcode Cloud validation", conclusion="success")
        gate["steps"] = [marker, dict(name="Require successful validation", conclusion="success"), accepted]
        self.assertIsNone(self.lookup())
        jobs.append(dict(name="Check parallel Xcode Cloud results", conclusion="success",
                         steps=[dict(name="Verify Apple device and simulator checks", conclusion="success")]))
        self.assertEqual(self.lookup(), "run-url")
        self.commit["tree"]["sha"] = "different"
        self.assertIsNone(self.lookup())
        self.commit["tree"]["sha"] = self.tree
        accepted["conclusion"] = "skipped"
        self.assertIsNone(self.lookup())
        jobs.append(dict(name="GitHub compile and unit tests", conclusion="success", steps=self.steps[:-1]))
        self.assertEqual(self.lookup(), "run-url")
        jobs[-1]["steps"][0]["conclusion"] = "skipped"
        self.assertIsNone(self.lookup())

    def test_mismatch_and_unknown_evidence(self):
        for data, key, value in [
            (self.pr, "merged_at", None), (self.pr, "merge_commit_sha", "other"),
            (self.pr["base"], "ref", "app-store"), (self.pr["head"]["repo"], "full_name", "fork"),
            (self.run, "conclusion", "failure"), (self.run, "event", "push"),
            (self.run, "path", "some-other-workflow"), (self.run, "status", "in_progress"),
            (self.commit["tree"], "sha", "different"), (self.commit["parents"][1], "sha", "older"),
            (self.steps[-1], "name", f"Validated PR 999 at {self.tested}"),
            (self.steps[0], "conclusion", "skipped"),
        ]:
            with self.subTest(key=key, value=value):
                original = data[key]
                data[key] = value
                self.assertIsNone(self.lookup())
                data[key] = original


if __name__ == "__main__":
    unittest.main()
