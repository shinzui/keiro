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
            test = root / current["test"]
            anchors = [current["assertion"], *current.get("additionalAssertions", [])]
            contents = test.read_text() if test.is_file() else ""
            if any(not anchor or anchor not in contents for anchor in anchors):
                errors.append(f"replacement assertion missing: {key}")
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
