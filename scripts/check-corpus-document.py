#!/usr/bin/env python3
"""Check the hand-written keiro-dsl corpus page against the files it describes.

The page docs/corpus/keiro-dsl-corpus.md gives a one-line description of each
fixture, compiled conformance suite and shell proof. It is kept by hand, so it
drifts: this check fails when the page names a path that does not exist under
keiro-dsl/, leaves out a compiled suite of test/conformance-baseline.json or a
script under test/, or still describes a retired language. It reads files only.
"""

from __future__ import annotations

import fnmatch
import itertools
import json
import re
import sys
from pathlib import Path

PAGE = Path("docs/corpus/keiro-dsl-corpus.md")
PACKAGE = Path("keiro-dsl")
BASELINE = PACKAGE / "test" / "conformance-baseline.json"
FORBIDDEN = ("Language 1", "Languages 1", "compatibility-only", "deprecation warning")
CODE_SPAN = re.compile(r"`([^`\n]+)`")
PATH_LIKE = re.compile(r"^[\w.{},*/-]+$")
PATH_SUFFIXES = (".keiro", ".keiro-workspace", ".sh", ".hs", ".json", ".cabal", ".py")


def expand_braces(pattern: str) -> list[str]:
    """Expand each {a,b} group into its alternatives."""
    parts = re.split(r"(\{[^{}]*\})", pattern)
    choices = [part[1:-1].split(",") if part.startswith("{") else [part] for part in parts]
    return ["".join(combination) for combination in itertools.product(*choices)]


def path_exists(package: Path, path: str) -> bool:
    for candidate in expand_braces(path.rstrip("/")):
        if "*" in candidate:
            directory = package / Path(candidate).parent
            name = Path(candidate).name
            if not directory.is_dir() or not fnmatch.filter([entry.name for entry in directory.iterdir()], name):
                return False
        elif not (package / candidate).exists():
            return False
    return True


def named_paths(page: str) -> list[str]:
    """Every code span that names a file or directory."""
    return [
        span
        for span in CODE_SPAN.findall(page)
        if PATH_LIKE.match(span) and ("/" in span or span.endswith(PATH_SUFFIXES))
    ]


def check(root: Path) -> list[str]:
    page_path = root / PAGE
    if not page_path.is_file():
        return [f"missing corpus page: {PAGE}"]
    page = page_path.read_text()
    package = root / PACKAGE
    spans = set(CODE_SPAN.findall(page))
    errors = []
    for path in named_paths(page):
        if not path_exists(package, path):
            errors.append(f"page names a path that does not exist under keiro-dsl/: {path}")
    for suite in json.loads((root / BASELINE).read_text())["compiledSuites"]:
        if suite["component"] not in spans:
            errors.append(f"page omits compiled suite: {suite['component']}")
    for script in sorted((package / "test").glob("*.sh")):
        if f"test/{script.name}" not in spans:
            errors.append(f"page omits script: test/{script.name}")
    for phrase in FORBIDDEN:
        if phrase in page:
            errors.append(f"page still says {phrase!r}")
    return errors


def main(argv: list[str]) -> int:
    root = Path(argv[1]) if len(argv) > 1 else Path(".")
    errors = check(root)
    for error in errors:
        print(error, file=sys.stderr)
    if errors:
        return 1
    print(f"ok: {PAGE} matches keiro-dsl/")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
