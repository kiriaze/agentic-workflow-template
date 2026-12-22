"""Run with python3 tests/security-routing.py to check the model routing contract."""

import json
import unittest
from pathlib import Path

roster = json.loads((Path(__file__).resolve().parents[1] / "docs/agent-roster.json").read_text())
routing = roster["routing"]


class SecurityRouting(unittest.TestCase):
    def test_task_effort_precedes_task_type_without_reordering_fallbacks(self):
        self.assertEqual(roster["priority"], [
            "task_effort_overrides", "task_type_overrides", "effort_overrides", "roles"
        ])

    def test_only_xhigh_security_review_borrows_the_orchestrator_model(self):
        self.assertEqual(routing.get("task_effort_overrides"), {
            "security_review": {"xhigh": "orchestrator"}
        })
        routine = routing["task_type_overrides"]["security_review"]
        for provider in ("cc", "codex"):
            with self.subTest(provider=provider):
                self.assertEqual(routine[provider], roster["roles"]["reviewer"][provider])
                self.assertNotEqual(routine[provider], roster["roles"]["orchestrator"][provider])


if __name__ == "__main__":
    unittest.main()
