"""Unit tests for scripts/check-doc-keiro-examples.py (plan 363, M2).

A stub stands in for keiro-dsl. It records every invocation, so the tests
also show that the script starts one process per runnable block and none per
clause block.
"""

import contextlib
import importlib.util
import io
import os
import stat
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
FIXTURES = ROOT / "scripts" / "tests" / "fixtures" / "doc-keiro-examples"
SPEC = importlib.util.spec_from_file_location("check_doc_keiro_examples", ROOT / "scripts" / "check-doc-keiro-examples.py")
examples = importlib.util.module_from_spec(SPEC)
sys.modules[SPEC.name] = examples
SPEC.loader.exec_module(examples)

# The stub reads the source it is given and answers as keiro-dsl would:
# - "zzz" under `parse` is the keyword probe;
# - "BAD" fails with a diagnostic;
# - "REJECT-X" fails with CodeX;
# - a first line starting with whitespace fails, which catches an unstripped
#   indented fence.
STUB = """#!{python}
import sys
from pathlib import Path
command, source_path = sys.argv[1], sys.argv[2]
source = Path(source_path).read_text()
with open({log!r}, "a") as log:
    log.write(command + "\\n")
if command == "parse" and "zzz" in source:
    print(source_path + ":4:1:")
    print("unexpected 'z'")
    print('expecting "aggregate", "id", "language", "layout", "module", or end of input')
    sys.exit(1)
if source[:1] in (" ", "\\t"):
    print(source_path + ":1:1: error [Indented]: source is indented")
    sys.exit(1)
if "BAD" in source:
    print(source_path + ":3:1: error [BadThing]: bad declaration")
    sys.exit(1)
if "REJECT-X" in source:
    print(source_path + ":3:1: error [CodeX]: rejected on purpose")
    sys.exit(1)
sys.exit(0)
"""


class DocKeiroExamplesTest(unittest.TestCase):
    def setUp(self) -> None:
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.log = Path(self.directory.name) / "invocations.log"
        self.stub = Path(self.directory.name) / "keiro-dsl"
        self.stub.write_text(STUB.format(python=sys.executable, log=str(self.log)))
        self.stub.chmod(self.stub.stat().st_mode | stat.S_IXUSR)

    def run_script(self, *arguments: str) -> tuple[int, str]:
        output = io.StringIO()
        with contextlib.redirect_stdout(output):
            status = examples.main(["--keiro-dsl", str(self.stub), *arguments])
        return status, output.getvalue()

    def invocations(self) -> list[str]:
        return self.log.read_text().split() if self.log.exists() else []

    def fixture(self, name: str) -> str:
        return str(FIXTURES / name)

    def test_complete_block_passes(self) -> None:
        status, output = self.run_script(self.fixture("complete.md"))
        self.assertEqual(status, 0, output)
        self.assertIn("1 blocks: 1 complete, 0 fragment, 0 clause, 0 rejected, 0 failed", output)
        self.assertEqual(self.invocations(), ["check"])

    def test_complete_block_without_preamble_fails_without_running(self) -> None:
        status, output = self.run_script(self.fixture("no-preamble.md"))
        self.assertEqual(status, 1)
        self.assertIn("no-preamble.md:3: complete block does not begin with `language keiro-dsl 6`", output)
        self.assertEqual(self.invocations(), [])

    def test_failing_complete_block_reports_its_diagnostic(self) -> None:
        status, output = self.run_script(self.fixture("failing.md"))
        self.assertEqual(status, 1)
        self.assertIn("failing.md:3: source line 3: error [BadThing]: bad declaration", output)
        self.assertNotIn("example.keiro", output)

    def test_fragment_is_parsed_with_a_preamble(self) -> None:
        status, output = self.run_script(self.fixture("fragment.md"))
        self.assertEqual(status, 0, output)
        self.assertIn("1 fragment", output)
        self.assertEqual(self.invocations(), ["parse"])

    def test_clause_blocks_are_counted_and_never_run(self) -> None:
        status, output = self.run_script(self.fixture("clause.md"))
        self.assertEqual(status, 0, output)
        self.assertIn("2 blocks: 0 complete, 0 fragment, 2 clause, 0 rejected, 0 failed", output)
        self.assertIn("(0 processes)", output)
        self.assertEqual(self.invocations(), [])

    def test_max_clause_makes_extra_clause_blocks_a_failure(self) -> None:
        status, output = self.run_script("--max-clause", "1", self.fixture("clause.md"))
        self.assertEqual(status, 1)
        self.assertIn("2 clause blocks exceed --max-clause 1", output)
        status, _ = self.run_script("--max-clause", "2", self.fixture("clause.md"))
        self.assertEqual(status, 0)

    def test_rejected_block_with_matching_code_passes(self) -> None:
        status, output = self.run_script(self.fixture("rejected-match.md"))
        self.assertEqual(status, 0, output)
        self.assertIn("1 rejected, 0 failed", output)

    def test_rejected_block_with_another_code_fails(self) -> None:
        status, output = self.run_script(self.fixture("rejected-mismatch.md"))
        self.assertEqual(status, 1)
        self.assertIn("rejected block did not report OtherCode", output)

    def test_rejected_block_that_passes_check_fails(self) -> None:
        status, output = self.run_script(self.fixture("rejected-passes.md"))
        self.assertEqual(status, 1)
        self.assertIn("rejected block passed check (expected CodeX)", output)

    def test_indented_fence_is_stripped_before_checking(self) -> None:
        status, output = self.run_script(self.fixture("indented.md"))
        self.assertEqual(status, 0, output)
        self.assertEqual(self.invocations(), ["check"])

    def test_unknown_marker_fails(self) -> None:
        status, output = self.run_script(self.fixture("unknown-marker.md"))
        self.assertEqual(status, 1)
        self.assertIn("unknown-marker.md:3: unrecognised keiro-example marker", output)

    def test_marker_without_a_following_fence_fails(self) -> None:
        status, output = self.run_script(self.fixture("marker-without-fence.md"))
        self.assertEqual(status, 1)
        self.assertIn("marker-without-fence.md:3: keiro-example marker is not directly followed by a keiro fence", output)

    def test_unclosed_fence_fails(self) -> None:
        status, output = self.run_script(self.fixture("unclosed.md"))
        self.assertEqual(status, 1)
        self.assertIn("unclosed.md:3: keiro fence is never closed", output)

    def test_one_process_per_runnable_block(self) -> None:
        status, output = self.run_script(str(FIXTURES))
        self.assertEqual(status, 1)
        runnable = output.split(" blocks: ")[1].split(",")
        counts = {part.strip().split()[1]: int(part.strip().split()[0]) for part in runnable[:4]}
        # A complete block without the preamble is refused before any process starts.
        refused = output.count("complete block does not begin with")
        self.assertGreater(refused, 0)
        expected = counts["complete"] - refused + counts["fragment"] + counts["rejected"]
        self.assertEqual(len(self.invocations()), expected)
        self.assertIn(f"({expected} processes)", output)

    def test_require_top_level_reads_keywords_from_the_parser(self) -> None:
        reference = self.fixture("reference.md")
        status, output = self.run_script("--require-top-level", reference, reference)
        self.assertEqual(status, 0, output)
        status, output = self.run_script("--require-top-level", self.fixture("reference-missing.md"), self.fixture("reference-missing.md"))
        self.assertEqual(status, 1)
        self.assertIn("no passing complete or fragment example starts with `aggregate`", output)
        self.assertNotIn("starts with `language`", output)

    def test_keywords_exclude_the_preamble_words(self) -> None:
        items = '"aggregate", "id", "language", "layout", "module", or end of input'
        self.assertEqual(examples.keywords_from_expecting(items), ["aggregate", "id"])


if __name__ == "__main__":
    unittest.main()
