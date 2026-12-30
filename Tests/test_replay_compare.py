from __future__ import annotations

import contextlib
import io
import tempfile
import unittest
from pathlib import Path

from replay_compare import main


class ReplayCompareTests(unittest.TestCase):
    def run_compare(self, first: str, second: str) -> tuple[int, str]:
        with tempfile.TemporaryDirectory() as directory:
            first_path = Path(directory) / "first.csv"
            second_path = Path(directory) / "second.csv"
            first_path.write_text(first, encoding="utf-8")
            second_path.write_text(second, encoding="utf-8")
            output = io.StringIO()
            with contextlib.redirect_stdout(output):
                result = main(["replay_compare.py", str(first_path), str(second_path)])
            return result, output.getvalue()

    def test_identical_rows_pass(self) -> None:
        result, output = self.run_compare("time,side\n1,BUY\n2,SELL\n", "time,side\n1,BUY\n2,SELL\n")

        self.assertEqual(result, 0)
        self.assertIn("[G1] PASS - 2 identical candidate rows", output)

    def test_different_decision_fails_with_divergence(self) -> None:
        result, output = self.run_compare("time,side\n1,BUY\n", "time,side\n1,SELL\n")

        self.assertEqual(result, 1)
        self.assertIn("first divergence at row 0", output)
        self.assertIn("[G1] FAIL", output)

    def test_column_mismatch_fails(self) -> None:
        result, output = self.run_compare("time,side\n1,BUY\n", "time,direction\n1,BUY\n")

        self.assertEqual(result, 1)
        self.assertIn("column mismatch", output)

    def test_missing_input_returns_inconclusive(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            output = io.StringIO()
            missing_path = str(Path(directory) / "missing.csv")
            with contextlib.redirect_stdout(output):
                result = main(["replay_compare.py", missing_path, missing_path])

        self.assertEqual(result, 2)
        self.assertIn("[G1] missing file", output.getvalue())


if __name__ == "__main__":
    unittest.main()