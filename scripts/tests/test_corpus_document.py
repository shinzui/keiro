import importlib.util
import json
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location("check_corpus_document", ROOT / "scripts" / "check-corpus-document.py")
corpus = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(corpus)

PAGE = """# corpus

| Fixture | Role |
| --- | --- |
| `test/fixtures/order.keiro` | minimal aggregate |
| `test/fixtures/timers-{identity,payload}-changed.keiro` | timer evolution |
| `test/fixtures/reactions-*.keiro` | reaction boundaries |

| Component | Proves |
| --- | --- |
| `test/conformance-orders/` (`keiro-dsl-conformance-orders`) | orders |

| Script | Shows |
| --- | --- |
| `test/orders-mutation-test.sh` | a mutation turns the orders gate red |
"""


class CorpusDocumentTest(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.root = Path(self.directory.name)
        test = self.root / "keiro-dsl" / "test"
        for path in [
            "fixtures/order.keiro",
            "fixtures/timers-identity-changed.keiro",
            "fixtures/timers-payload-changed.keiro",
            "fixtures/reactions-guard.keiro",
            "orders-mutation-test.sh",
            "conformance-orders/Main.hs",
        ]:
            (test / path).parent.mkdir(parents=True, exist_ok=True)
            (test / path).write_text("")
        baseline = {"compiledSuites": [{"component": "keiro-dsl-conformance-orders", "directory": "test/conformance-orders"}]}
        (test / "conformance-baseline.json").write_text(json.dumps(baseline))
        self.write_page(PAGE)

    def tearDown(self):
        self.directory.cleanup()

    def write_page(self, text):
        page = self.root / corpus.PAGE
        page.parent.mkdir(parents=True, exist_ok=True)
        page.write_text(text)

    def test_a_page_that_matches_the_package_passes(self):
        self.assertEqual(corpus.check(self.root), [])

    def test_a_named_path_that_does_not_exist_is_refused(self):
        self.write_page(PAGE + "\n- `test/process-mutation-test.sh` was removed.\n")
        self.assertEqual(
            corpus.check(self.root),
            ["page names a path that does not exist under keiro-dsl/: test/process-mutation-test.sh"],
        )

    def test_a_brace_alternative_that_does_not_exist_is_refused(self):
        (self.root / "keiro-dsl/test/fixtures/timers-payload-changed.keiro").unlink()
        self.assertEqual(
            corpus.check(self.root),
            ["page names a path that does not exist under keiro-dsl/: test/fixtures/timers-{identity,payload}-changed.keiro"],
        )

    def test_an_omitted_compiled_suite_is_refused(self):
        self.write_page(PAGE.replace(" (`keiro-dsl-conformance-orders`)", ""))
        self.assertEqual(corpus.check(self.root), ["page omits compiled suite: keiro-dsl-conformance-orders"])

    def test_an_omitted_script_is_refused(self):
        (self.root / "keiro-dsl/test/router-mutation-test.sh").write_text("")
        self.assertEqual(corpus.check(self.root), ["page omits script: test/router-mutation-test.sh"])

    def test_a_retired_language_description_is_refused(self):
        for phrase in corpus.FORBIDDEN:
            with self.subTest(phrase=phrase):
                self.write_page(PAGE + f"\n{phrase} remains accepted.\n")
                self.assertEqual(corpus.check(self.root), [f"page still says {phrase!r}"])

    def test_the_committed_page_passes(self):
        self.assertEqual(corpus.check(ROOT), [])


if __name__ == "__main__":
    unittest.main()
