#!/usr/bin/env python3
"""Run every fenced ``keiro`` example in the documentation through keiro-dsl.

A block opened by a line whose text is ```keiro (any indentation) is one of
four kinds, chosen by the line directly above the fence:

* no marker: a complete source. After ``#`` comments it must begin with
  ``language keiro-dsl 6``, and ``keiro-dsl check`` must exit 0.
* ``<!-- keiro-example: fragment -->``: whole top-level declarations. The
  script prepends the preamble and ``context doc-example``, and
  ``keiro-dsl parse`` must exit 0.
* ``<!-- keiro-example: clause -->``: part of a declaration. It is counted,
  not run.
* ``<!-- keiro-example: rejected CODE -->``: ``keiro-dsl check`` must exit
  non-zero and print CODE.

The following are failures, not skips:

* a marker the script does not recognise;
* a marker not directly followed by a ``keiro`` fence;
* a fence that is never closed;
* more clause blocks than ``--max-clause``.

With ``--require-top-level FILE``, the script asks the parser for its
top-level keywords and fails unless FILE holds a passing complete or fragment
block whose first declaration starts with each keyword. The preamble words
``language``, ``module`` and ``layout`` are excluded.

The script starts one keiro-dsl process per complete, fragment and rejected
block, sequentially, and none per clause block (plan 363, M2).
"""

from __future__ import annotations

import argparse
import re
import subprocess
import sys
import tempfile
import time
from dataclasses import dataclass, field
from pathlib import Path

DEFAULT_PATHS = ("README.md", "docs/user", "docs/guides", "agents/skills/keiro-dsl-authoring")
PREAMBLE = "language keiro-dsl 6"
FRAGMENT_PREFIX = f"{PREAMBLE}\ncontext doc-example\n\n"
PREAMBLE_WORDS = frozenset({"language", "module", "layout"})
FENCE_OPEN = re.compile(r"^(?P<indent>[ \t]*)```keiro[ \t]*$")
FENCE_CLOSE = re.compile(r"^[ \t]*```[ \t]*$")
MARKER = re.compile(r"^[ \t]*<!--[ \t]*keiro-example:(?P<body>.*?)-->[ \t]*$")
MARKER_START = re.compile(r"<!--[ \t]*keiro-example\b")
EXPECTING = re.compile(r"^expecting (?P<items>.*)$", re.MULTILINE)


@dataclass
class Block:
    path: Path
    line: int  # 1-based line of the opening fence
    kind: str  # complete | fragment | clause | rejected
    body: str
    code: str | None = None


@dataclass
class Scan:
    blocks: list[Block] = field(default_factory=list)
    failures: list[str] = field(default_factory=list)


def markdown_files(paths: list[str]) -> list[Path]:
    files: list[Path] = []
    for raw in paths:
        path = Path(raw)
        if path.is_dir():
            files.extend(sorted(p for p in path.rglob("*.md") if p.is_file()))
        elif path.is_file():
            files.append(path)
        else:
            raise SystemExit(f"check-doc-keiro-examples: no such file or directory: {raw}")
    return files


def parse_marker(text: str) -> tuple[str, str | None] | None:
    """Return (kind, code) for a recognised marker body, or None."""
    words = text.split()
    if words == ["fragment"]:
        return ("fragment", None)
    if words == ["clause"]:
        return ("clause", None)
    if len(words) == 2 and words[0] == "rejected":
        return ("rejected", words[1])
    return None


def scan_file(path: Path, scan: Scan) -> None:
    lines = path.read_text(encoding="utf-8").splitlines()
    index = 0
    while index < len(lines):
        line = lines[index]
        if MARKER_START.search(line):
            match = MARKER.match(line)
            parsed = parse_marker(match.group("body")) if match else None
            if parsed is None:
                scan.failures.append(f"{path}:{index + 1}: unrecognised keiro-example marker: {line.strip()}")
                index += 1
                continue
            following = lines[index + 1] if index + 1 < len(lines) else ""
            if not FENCE_OPEN.match(following):
                scan.failures.append(f"{path}:{index + 1}: keiro-example marker is not directly followed by a keiro fence")
                index += 1
                continue
            index = read_block(path, lines, index + 1, parsed[0], parsed[1], scan)
            continue
        if FENCE_OPEN.match(line):
            index = read_block(path, lines, index, "complete", None, scan)
            continue
        index += 1


def read_block(path: Path, lines: list[str], start: int, kind: str, code: str | None, scan: Scan) -> int:
    indent = FENCE_OPEN.match(lines[start]).group("indent")
    body: list[str] = []
    index = start + 1
    while index < len(lines):
        if FENCE_CLOSE.match(lines[index]):
            text = "\n".join(strip_indent(line, indent) for line in body) + "\n"
            scan.blocks.append(Block(path, start + 1, kind, text, code))
            return index + 1
        body.append(lines[index])
        index += 1
    scan.failures.append(f"{path}:{start + 1}: keiro fence is never closed")
    return index


def strip_indent(line: str, indent: str) -> str:
    return line[len(indent):] if line.startswith(indent) else line.lstrip(" \t")


def significant_lines(body: str) -> list[str]:
    # keiro-dsl comments start with `#` (Parser/Core.hs, `skipLineComment "#"`).
    return [line.strip() for line in body.splitlines() if line.strip() and not line.strip().startswith("#")]


def first_declaration_word(block: Block) -> str | None:
    for line in significant_lines(block.body):
        word = line.split()[0]
        if word in PREAMBLE_WORDS or word == "context":
            continue
        return word
    return None


def first_line(text: str) -> str:
    for line in text.splitlines():
        if line.strip():
            return line.strip()
    return "(no output)"


TEMP_LOCATION = re.compile(r"\S*example\.keiro:(?P<line>\d+)(?::\d+)?:\s*")


def diagnostic_line(output: str) -> str:
    """Prefer a line naming an error over the first line of output, and name
    the line inside the checked source instead of the temporary file."""
    chosen = first_line(output)
    for line in output.splitlines():
        if "error" in line or line.startswith("unexpected"):
            chosen = line.strip()
            break
    return TEMP_LOCATION.sub(lambda match: f"source line {match.group('line')}: ", chosen)


class Runner:
    def __init__(self, binary: str) -> None:
        # Each block runs in its own temporary directory, so a relative path
        # to the executable is resolved against the caller's directory first.
        self.binary = str(Path(binary).resolve()) if "/" in binary else binary
        self.processes = 0

    def run(self, command: str, source: str) -> subprocess.CompletedProcess[str]:
        with tempfile.TemporaryDirectory(prefix="keiro-doc-example-") as directory:
            file = Path(directory) / "example.keiro"
            file.write_text(source, encoding="utf-8")
            self.processes += 1
            return subprocess.run(
                [self.binary, command, str(file)],
                cwd=directory,
                capture_output=True,
                text=True,
                check=False,
            )


def check_block(block: Block, runner: Runner) -> str | None:
    """Return a failure line, or None when the block passes."""
    where = f"{block.path}:{block.line}"
    if block.kind == "clause":
        return None
    if block.kind == "complete":
        lines = significant_lines(block.body)
        if not lines or lines[0] != PREAMBLE:
            return f"{where}: complete block does not begin with `{PREAMBLE}` (mark it fragment or clause)"
        result = runner.run("check", block.body)
        if result.returncode != 0:
            return f"{where}: {diagnostic_line(result.stdout + result.stderr)}"
        return None
    if block.kind == "fragment":
        result = runner.run("parse", FRAGMENT_PREFIX + block.body)
        if result.returncode != 0:
            return f"{where}: {diagnostic_line(result.stdout + result.stderr)}"
        return None
    result = runner.run("check", block.body)
    output = result.stdout + result.stderr
    if result.returncode == 0:
        return f"{where}: rejected block passed check (expected {block.code})"
    if block.code not in output:
        return f"{where}: rejected block did not report {block.code}: {diagnostic_line(output)}"
    return None


def top_level_keywords(runner: Runner) -> list[str]:
    """Read the declaration keywords from the parser's own expectation list."""
    result = runner.run("parse", FRAGMENT_PREFIX + "zzz\n")
    match = EXPECTING.search(result.stdout + result.stderr)
    if result.returncode == 0 or match is None:
        raise SystemExit("check-doc-keiro-examples: could not read the top-level keywords from keiro-dsl parse")
    return keywords_from_expecting(match.group("items"))


def keywords_from_expecting(items: str) -> list[str]:
    words = re.findall(r'"([^"]+)"', items)
    return [word for word in words if word not in PREAMBLE_WORDS]


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--keiro-dsl", required=True, help="path to the keiro-dsl executable")
    parser.add_argument("--max-clause", type=int, default=None, help="fail when more than N blocks are marked clause")
    parser.add_argument("--require-top-level", metavar="FILE", default=None, help="require a passing example for every top-level keyword in FILE")
    parser.add_argument("paths", nargs="*", default=list(DEFAULT_PATHS))
    args = parser.parse_args(argv)

    started = time.monotonic()
    runner = Runner(args.keiro_dsl)
    scan = Scan()
    files = markdown_files(args.paths)
    if args.require_top_level and Path(args.require_top_level) not in files:
        files.append(Path(args.require_top_level))
    for path in files:
        scan_file(path, scan)

    failures = list(scan.failures)
    passing: list[Block] = []
    for block in scan.blocks:
        failure = check_block(block, runner)
        if failure is None:
            passing.append(block)
        else:
            failures.append(failure)

    counts = {kind: sum(1 for block in scan.blocks if block.kind == kind) for kind in ("complete", "fragment", "clause", "rejected")}
    if args.max_clause is not None and counts["clause"] > args.max_clause:
        failures.append(f"{counts['clause']} clause blocks exceed --max-clause {args.max_clause}")

    if args.require_top_level:
        required = Path(args.require_top_level)
        covered = {
            first_declaration_word(block)
            for block in passing
            if block.path == required and block.kind in ("complete", "fragment")
        }
        for keyword in top_level_keywords(runner):
            if keyword not in covered:
                failures.append(f"{required}: no passing complete or fragment example starts with `{keyword}`")

    for failure in failures:
        print(failure)
    elapsed = time.monotonic() - started
    print(
        f"{len(scan.blocks)} blocks: {counts['complete']} complete, {counts['fragment']} fragment, "
        f"{counts['clause']} clause, {counts['rejected']} rejected, {len(failures)} failed"
    )
    print(f"elapsed: {elapsed:.1f} s ({runner.processes} processes)")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
