#!/usr/bin/env python3
"""Check the repository inventory used to retire pre-Language-6 compatibility."""

from __future__ import annotations

import argparse
import json
import re
import subprocess
from collections import Counter
from pathlib import Path
from typing import Any

SCHEMA = "keiro.compatibility-retirement/v1"
CORPUS = Path("keiro-dsl/test/conformance-baseline.json")
PREAMBLE = re.compile(r"^\s*language[ \t]+keiro-dsl[ \t]+([0-9]+)\s*(?:#.*)?$")
# Only literal source starts are discoverable. Dynamically constructed inputs
# need a named coverage entry identifying their owner and language selection.
EMBEDDED = re.compile(r"""["'](language keiro-dsl [^"'\\\r\n]*|context [^"'\\\r\n]+)""")
EMBEDDED_VERSION = re.compile(r"language keiro-dsl ([0-9]+)(?![0-9])(?=\s|$)")
INVOCATION_PATHS = ("Justfile", "cabal.project", ".github", "scripts", "keiro-dsl/test")
# A replacement assertion must be a whole label the named test prints. These are
# the forms the Haskell proofs and suites use: a string argument of a labelling
# function, or the first string of a ("label", Bool) pair. Shell proofs print
# "ok: <label>" or "PASS: <label>", or name a mutation with expect_red.
HS_STRING = r'"((?:[^"\\\n]|\\.)*)"'
HS_LABEL = re.compile(r"(?<![\w'])(?:it|describe|prop|specify|assert|assertion|check)\s+" + HS_STRING)
HS_PAIR = re.compile(r"\(\s*" + HS_STRING + r"\s*,")
HS_LITERAL = re.compile(HS_STRING)
SH_LABEL = re.compile(r"(?:ok|PASS): ([^\"'\n\\]*[^\"'\s\\])")
SH_EXPECT_RED = re.compile(r"\bexpect_red\s+(?:\"((?:[^\"\\]|\\.)*)\"|'([^']*)'|(\S+))")
RECIPE = re.compile(r"^@?([A-Za-z_][\w-]*)((?:\s+[^:=\s][^:=]*)?):(?!=)\s*(.*)$")
CABAL_TEST = re.compile(r"\bcabal\s+test\s+([^\s;&|]+)")
SHELL_SCRIPT = re.compile(r"(?:^|\s)((?:[\w.-]+/)*[\w.-]+\.sh)\b")


def repository_files(root: Path) -> list[str]:
    paths = subprocess.check_output(
        ["git", "ls-files", "-z", "--cached", "--others", "--exclude-standard"], cwd=root
    ).decode().split("\0")
    return sorted({path for path in paths if path and (root / path).is_file()})


def source_version(source: str) -> int | None:
    for line in source.splitlines():
        if line.strip() and not line.lstrip().startswith("#"):
            declaration = PREAMBLE.fullmatch(line)
            return int(declaration[1]) if declaration else None
    return None


def inventory_sources(root: Path, files: list[str]) -> tuple[dict, dict]:
    older = {}
    embedded = {}
    for path in files:
        if path.endswith(".keiro"):
            version = source_version((root / path).read_text())
            if version != 6:
                older[path] = version
        elif path.startswith(("keiro-dsl/test/", "scripts/", "keiro/test/")) and path.endswith((".hs", ".sh")):
            values = Counter()
            text = (root / path).read_text()
            for match in EMBEDDED.finditer(text):
                literal = match[1]
                version = EMBEDDED_VERSION.match(literal)
                if version and version[1] == "6":
                    continue
                values[literal] += 1
            if values:
                embedded[path] = dict(sorted(values.items()))
    return older, embedded


def inventory_components(root: Path, files: list[str]) -> dict[str, list[str]]:
    return {
        path: re.findall(r"^test-suite\s+([\w-]+)", (root / path).read_text(), re.M)
        for path in files
        if path.endswith(".cabal") and not path.startswith("agents/")
        and re.search(r"^test-suite\s+", (root / path).read_text(), re.M)
    }


def test_labels(path: Path) -> tuple[set[str], set[str], str]:
    """The whole labels a test file prints, every string literal in it, and its text."""
    text = path.read_text() if path.is_file() else ""
    if path.suffix == ".sh":
        found = {match[1].strip() for match in SH_LABEL.finditer(text)}
        for match in SH_EXPECT_RED.finditer(text):
            found.add(next(group for group in match.groups() if group is not None))
        return found, set(), text
    unescape = lambda value: re.sub(r"\\(.)", r"\1", value)
    found = {unescape(match[1]) for match in HS_LABEL.finditer(text)}
    found |= {unescape(match[1]) for match in HS_PAIR.finditer(text)}
    return found, {unescape(match[1]) for match in HS_LITERAL.finditer(text)}, text


def anchor_is_label(anchor: str, labels: tuple[set[str], set[str], str]) -> bool:
    """A whole label, or a label rendered as "prefix" <> "suffix" from two literals of the file."""
    found, literals, text = labels
    if anchor in found:
        return True
    for split in range(1, len(anchor)):
        prefix, suffix = anchor[:split], anchor[split:]
        if prefix in literals and suffix in literals and re.search(r"<>\s*" + re.escape(json.dumps(suffix)), text):
            return True
    return False


def verify_recipes(justfile: str, starts: tuple[str, ...] = ("_release-verify", "_verify")) -> dict[str, list[str]]:
    """The body of every recipe the release gate's correctness stage reaches.

    It starts at the first of starts that exists (`_release-verify` is `_verify`
    plus the release-only proofs) and follows dependencies and `just` calls."""
    table: dict[str, tuple[list[str], list[str]]] = {}
    current = None
    for line in justfile.splitlines():
        if not line.strip() or line.lstrip().startswith("#") or line.startswith("["):
            continue
        if line[0] not in " \t":
            match = RECIPE.match(line)
            current = match[1] if match and ":=" not in line else None
            if current:
                table[current] = ([dependency.split("(")[0] for dependency in match[3].split()], [])
        elif current:
            table[current][1].append(line.strip())
    reached: dict[str, list[str]] = {}
    pending = [next((start for start in starts if start in table), starts[-1])]
    while pending:
        name = pending.pop()
        if name in reached or name not in table:
            continue
        dependencies, body = table[name]
        reached[name] = body
        pending.extend(dependencies)
        for line in body:
            pending.extend(re.findall(r"\bjust\s+([A-Za-z_][\w-]*)", line))
    return reached


def verified_targets(root: Path, components: dict[str, list[str]]) -> tuple[set[tuple[str, str]], set[str]]:
    """Test suites (cabal file, suite) and shell scripts a recipe reachable from _verify runs."""
    justfile = root / "Justfile"
    bodies = verify_recipes(justfile.read_text() if justfile.is_file() else "")
    suites: set[tuple[str, str]] = set()
    scripts: set[str] = set()
    for line in (line for body in bodies.values() for line in body):
        for target in CABAL_TEST.findall(line):
            parts = target.split(":")
            for cabal, names in components.items():
                package = Path(cabal).stem
                if len(parts) == 1 and parts[0] in names:
                    suites.add((cabal, parts[0]))
                elif parts == [package, "tests"]:
                    suites.update((cabal, name) for name in names)
                elif len(parts) == 3 and parts[0] == package and parts[1] == "test" and parts[2] in names:
                    suites.add((cabal, parts[2]))
        scripts.update(path for path in SHELL_SCRIPT.findall(line) if (root / path).is_file())
    return suites, scripts


def suite_source_dirs(root: Path, cabal: str, suite: str) -> list[Path]:
    path = root / cabal
    if not path.is_file():
        return []
    stanza = re.search(r"^test-suite\s+" + re.escape(suite) + r"\s*\n(.*?)(?=^\S|\Z)", path.read_text(), re.M | re.S)
    if not stanza:
        return []
    directories = [d.strip(",") for value in re.findall(r"^\s+hs-source-dirs:\s*(.+)$", stanza[1], re.M) for d in value.split()]
    return [(path.parent / directory).resolve() for directory in directories]


def runs_test(root: Path, test: str, suites: set[tuple[str, str]], scripts: set[str]) -> bool:
    if test.endswith(".sh"):
        return test in scripts
    path = (root / test).resolve()
    return any(
        directory == path.parent or directory in path.parents
        for cabal, suite in suites
        for directory in suite_source_dirs(root, cabal, suite)
    )


def compare_inventory(label: str, actual: dict, declared: dict, errors: list[str]) -> None:
    for key in sorted(actual.keys() | declared.keys()):
        if key not in declared:
            errors.append(f"unclassified {label}: {key}")
        elif key not in actual:
            errors.append(f"orphaned {label}: {key}")
        elif actual[key] != declared[key]:
            errors.append(f"changed {label}: {key}")


def validate(manifest: dict[str, Any], root: Path) -> list[str]:
    errors: list[str] = []
    if manifest.get("schema") != SCHEMA or manifest.get("phase") != "removal":
        errors.append(f"expected {SCHEMA} in removal phase")
    files = repository_files(root)
    consumer_rows = manifest["consumerMigration"]
    consumer_projects = [row["project"] for row in consumer_rows]
    if len(set(consumer_projects)) != len(consumer_projects) or not consumer_projects:
        errors.append("consumer migrations must cover distinct projects")
    for row in consumer_rows:
        if not row["project"].startswith("mori://") or not row["request"].strip():
            errors.append(f"incomplete migration request: {row['project']}")
        if row["requestStatus"] not in ("prepared", "requested"):
            errors.append(f"invalid request status: {row['project']}")
        if not row.get("sourceReadiness") or not row.get("dataReadiness"):
            errors.append(f"missing source or data readiness disposition: {row['project']}")
    sources, embedded = inventory_sources(root, files)
    source_rows = manifest["sourceInventory"]
    compare_inventory("fixture", sources, {path: row["version"] for path, row in source_rows.items()}, errors)
    embedded_rows = manifest["embeddedInventory"]
    compare_inventory("embedded input", embedded, {path: row["literals"] for path, row in embedded_rows.items()}, errors)
    compare_inventory("Cabal component declaration", inventory_components(root, files), manifest["testComponents"], errors)
    for path, row in source_rows.items():
        if row["classification"] != "negative":
            errors.append(f"non-6 or unclassified positive input at removal: {path}")
    for path, row in embedded_rows.items():
        classifications = row["classifications"]
        if set(classifications) != set(row["literals"]):
            errors.append(f"missing or orphaned embedded input classification: {path}")
        for literal, classification in classifications.items():
            if classification == "negative":
                continue
            if classification not in ("current-source-body", "language-header-template"):
                errors.append(f"unclassified embedded input: {path} ({literal})")
                continue
            prefix = "context " if classification == "current-source-body" else "language keiro-dsl "
            if not literal.startswith(prefix) or (classification == "language-header-template" and EMBEDDED_VERSION.match(literal)):
                errors.append(f"non-6 or unclassified positive input at removal: {path} ({literal})")
        anchor = row.get("sourceConstruction")
        if any(value != "negative" for value in classifications.values()) and (
            not anchor or not (root / path).is_file() or anchor not in (root / path).read_text()
        ):
            errors.append(f"embedded source construction is not documented at {path}")

    corpus_suites = json.loads((root / CORPUS).read_text())["compiledSuites"]
    mappings = manifest["coverageMappings"]
    suites, scripts = verified_targets(root, manifest["testComponents"])
    label_cache: dict[str, tuple[set[str], set[str], str]] = {}
    for key, row in mappings.items():
        status = row["status"]
        if status == "planned":
            errors.append(f"planned coverage mapping: {key}")
            continue
        if status != "verified":
            errors.append(f"unknown coverage status for {key}: {status}")
            continue
        current = row["replacement"]
        if current["kind"] != "retired":
            test = current["test"]
            anchors = [current["assertion"], *current.get("additionalAssertions", [])]
            if not runs_test(root, test, suites, scripts):
                errors.append(f"replacement test is not run by verify: {key} ({test})")
            labels = label_cache.setdefault(test, test_labels(root / test))
            for anchor in anchors:
                if not anchor or not anchor_is_label(anchor, labels):
                    errors.append(f"replacement assertion is not a test label: {key} ({anchor})")
            if current["kind"] == "language-6":
                for source in current["sources"]:
                    path = root / source
                    if not path.is_file() or source_version(path.read_text()) != 6:
                        errors.append(f"replacement source does not select Language 6: {source}")
                component = current.get("compiledComponent")
                current_skeleton = any(
                    suite["component"] == component
                    and suite.get("languageVersion") == 6
                    and suite["generation"] == "skeletons"
                    for suite in corpus_suites
                )
                if not current["sources"] and not current_skeleton:
                    errors.append(f"replacement sources missing: {key}")
            elif current["kind"] != "current-runtime":
                errors.append(f"unknown replacement kind: {key}")
        evidence = row.get("evidence", {})
        if evidence.get("result") != "pass" or not evidence.get("revision") or not evidence.get("command"):
            errors.append(f"passing coverage evidence missing: {key}")

    for path, row in [*source_rows.items(), *embedded_rows.items()]:
        if not row["coverageMappings"] or set(row["coverageMappings"]) - mappings.keys():
            errors.append(f"missing coverage mapping for {path}")

    for suite in corpus_suites:
        component = suite["component"]
        if suite.get("languageVersion") != 6 and component not in mappings:
            errors.append(f"missing compiled suite mapping: {component}")
        if suite.get("languageVersion") not in (6, None):
            errors.append(f"old compiled corpus component: {component}")

    entries = manifest["implementations"]
    retained = {
        (entry["path"], entry["anchor"])
        for entry in manifest["priorCheckedMappingImplementations"]
    }
    classified = {(entry["path"], entry["anchor"]) for row in entries for entry in row.get("checkedMapping", [])}
    for path, anchor in sorted(retained - classified):
        errors.append(f"unclassified checked-mapping reader: {path} ({anchor})")

    for row in entries:
        key = row["key"]
        if row["disposition"] not in ("remove-at-R", "keep-current-function"):
            errors.append(f"unclassified implementation: {key}")
        if not row["coverageMappings"] or set(row["coverageMappings"]) - mappings.keys():
            errors.append(f"missing coverage mapping for implementation: {key}")
        if row["disposition"] == "remove-at-R":
            for path in row.get("deletedFiles", []):
                if (root / path).exists():
                    errors.append(f"retired file remains: {path}")
            for path in row["files"]:
                candidate = root / path
                if not candidate.is_file():
                    continue
                text = candidate.read_text()
                for symbol in row["symbols"]:
                    if re.search(r"(?<![\w'])" + re.escape(symbol) + r"(?![\w'])", text):
                        errors.append(f"retired symbol remains: {path} ({symbol})")
    publication = manifest["releases"]["deprecation"]
    if not all(publication.get(key) for key in ("tag", "publishedVersion", "gateEvidence", "cutoffAnnouncement")):
        errors.append("D publication, release gate, and cutoff evidence are required")
    retired_names = set(manifest["retiredInvocations"])
    retired_names.update(
        key for key, row in mappings.items()
        if key.startswith("keiro-dsl-conformance") and row.get("archivedTest")
    )
    retired_pattern = re.compile(
        r"(?<![\w.-])(" + "|".join(re.escape(name) for name in sorted(retired_names)) + r")(?![\w.-])"
    )
    for path in files:
        if path == "scripts/check-compatibility-retirement.py" or not (
            path in INVOCATION_PATHS[:2] or path.startswith(tuple(p + "/" for p in INVOCATION_PATHS[2:]))
        ):
            continue
        if Path(path).suffix not in ("", ".cabal", ".project", ".sh", ".py", ".yaml", ".yml"):
            continue
        for name in sorted(set(retired_pattern.findall((root / path).read_text()))):
            errors.append(f"retired invocation {name} remains in {path}")
    return errors


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("manifest", type=Path)
    parser.add_argument("--phase", choices=("removal",))
    args = parser.parse_args()
    try:
        manifest = json.loads(args.manifest.read_text())
        errors = validate(manifest, Path.cwd())
    except (OSError, TypeError, ValueError, KeyError, subprocess.CalledProcessError) as error:
        parser.exit(1, f"compatibility retirement: {error}\n")
    if errors:
        parser.exit(1, "\n".join(errors) + "\n")
    print("ok: compatibility retirement removal gate")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
