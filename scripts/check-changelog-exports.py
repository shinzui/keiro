#!/usr/bin/env python3
"""Require the changelogs to name every public API change since the last release.

For each package it compares the exposed modules and their export lists at a
release tag with the working tree, without building anything:

- an exposed module that was removed, or a name removed from an export list,
  must be named under "### Breaking Changes" in the open changelog section;
- an exported name whose top-level type signature changed must be named
  anywhere in that section.

It also checks the shape of the root changelog and the package changelogs:
inside the open section every "###" heading is one of the four allowed ones
and no entry precedes the first heading, and every section older than the open
one is byte-identical to the same section at the tag.

The open section depends on the release state. Release step 3 moves the
Unreleased entries under "## <version> — <date>" before the gate runs, so when
the tag is below the cabal version (a candidate) a name may appear in
"## [Unreleased]" or in the section headed by the cabal version. When the tag
equals the cabal version (released, version not yet bumped) only Unreleased is
open and the version section is published.
"""

from __future__ import annotations

import argparse
import re
import subprocess
import sys
from dataclasses import dataclass, field
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PACKAGES = (
    "keiro-core", "keiro", "keiro-pgmq", "keiro-migrations",
    "keiro-test-support", "keiro-dsl", "keiro-ops", "keiro-ops-http",
)
HEADINGS = ("Breaking Changes", "New Features", "Bug Fixes", "Other Changes")
BREAKING = "Breaking Changes"
# Exposed modules that may omit an export list, each with the reason.
NO_EXPORT_LIST = {
}
TAG = re.compile(r"keiro-(\d+(?:\.\d+){3})")
VERSION = re.compile(r"^version:\s*([0-9]+(?:\.[0-9]+){3})\s*$", re.M | re.I)


def key(version: str) -> tuple[int, ...]:
    return tuple(int(part) for part in version.split("."))


# --- reading files at a revision -------------------------------------------


class Tree:
    """Files of the working tree, or of a revision through one git cat-file process."""

    def __init__(self, root: Path, revision: str | None):
        self.root = root
        self.revision = revision
        self.cache: dict[str, str | None] = {}
        self.process = None
        if revision is not None:
            self.process = subprocess.Popen(
                ["git", "cat-file", "--batch"], cwd=root,
                stdin=subprocess.PIPE, stdout=subprocess.PIPE,
            )

    def read(self, path: str) -> str | None:
        if path in self.cache:
            return self.cache[path]
        if self.process is None:
            file = self.root / path
            text = file.read_text() if file.is_file() else None
        else:
            self.process.stdin.write(f"{self.revision}:{path}\n".encode())
            self.process.stdin.flush()
            header = self.process.stdout.readline().decode().split()
            if len(header) == 3 and header[1] == "blob":
                body = self.process.stdout.read(int(header[2]))
                self.process.stdout.read(1)
                text = body.decode()
            else:
                text = None
        self.cache[path] = text
        return text

    def close(self):
        if self.process is not None:
            self.process.stdin.close()
            self.process.wait()


# --- cabal ------------------------------------------------------------------


@dataclass
class Library:
    exposed: set[str] = field(default_factory=set)
    reexported: set[str] = field(default_factory=set)
    source_dirs: list[str] = field(default_factory=list)


def field_values(lines: list[str], start: int, indent: int) -> tuple[list[str], int]:
    """The words of a cabal field whose name is on lines[start], and the next line index."""
    first = lines[start].split(":", 1)[1]
    words = [first]
    index = start + 1
    while index < len(lines):
        line = lines[index]
        if line.strip() and (len(line) - len(line.lstrip())) <= indent:
            break
        words.append(line)
        index += 1
    text = " ".join(re.sub(r"--.*$", "", word) for word in words)
    return [word for word in re.split(r"[\s,]+", text) if word], index


def libraries(cabal: str) -> Library:
    """The public library stanzas of a cabal file, merged; conditionals are included."""
    merged = Library()
    lines = cabal.splitlines()
    index = 0
    in_library = False
    while index < len(lines):
        line = lines[index]
        if line and not line[0].isspace():
            stanza = line.split()
            in_library = bool(stanza) and stanza[0].lower() == "library"
            if in_library:
                # A named library is public only with "visibility: public".
                body_end = index + 1
                while body_end < len(lines) and (not lines[body_end] or lines[body_end][0].isspace()):
                    body_end += 1
                body = "\n".join(lines[index + 1:body_end])
                if len(stanza) > 1 and not re.search(r"^\s*visibility:\s*public\s*$", body, re.M):
                    in_library = False
            index += 1
            continue
        match = re.match(r"^(\s+)(exposed-modules|reexported-modules|hs-source-dirs)\s*:", line, re.I)
        if in_library and match:
            values, index = field_values(lines, index, len(match[1]))
            name = match[2].lower()
            if name == "exposed-modules":
                merged.exposed.update(values)
            elif name == "reexported-modules":
                merged.reexported.update(value.split(" as ")[-1] for value in values)
            else:
                merged.source_dirs.extend(value.strip('"') for value in values)
            continue
        index += 1
    return merged


# --- Haskell ---------------------------------------------------------------


def strip_comments(text: str) -> str:
    """Remove block comments (nested), line comments and CPP lines, keeping strings."""
    out = []
    index = 0
    depth = 0
    while index < len(text):
        if text.startswith("{-", index) and not text.startswith("{-#", index):
            depth += 1
            index += 2
        elif depth and text.startswith("-}", index):
            depth -= 1
            index += 2
        elif depth:
            if text[index] == "\n":
                out.append("\n")
            index += 1
        elif text[index] == '"':
            end = index + 1
            while end < len(text) and text[end] != '"':
                end += 2 if text[end] == "\\" else 1
            out.append(text[index:end + 1])
            index = end + 1
        elif re.match(r"--+(?![!#$%&*+./<=>?@\\^|~:])", text[index:index + 8]) and (
            index == 0 or not re.match(r"[!#$%&*+./<=>?@\\^|~:]", text[index - 1])
        ):
            while index < len(text) and text[index] != "\n":
                index += 1
        else:
            out.append(text[index])
            index += 1
    return "\n".join(line for line in "".join(out).splitlines() if not line.startswith("#"))


def split_top(text: str) -> list[str]:
    """Split on commas that are not inside parentheses."""
    parts, depth, current = [], 0, []
    for char in text:
        if char == "(":
            depth += 1
        elif char == ")":
            depth -= 1
        if char == "," and depth == 0:
            parts.append("".join(current))
            current = []
        else:
            current.append(char)
    parts.append("".join(current))
    return [" ".join(part.split()) for part in parts if part.strip()]


@dataclass
class Export:
    name: str
    kind: str  # "value", "type", "module"
    subordinates: tuple[str, ...] | None = None  # None: bare; ("..",): wildcard


def parse_export(item: str) -> Export:
    item = re.sub(r"^(type|pattern)\s+", "", item)
    if item.startswith("module "):
        return Export(item.split()[1], "module")
    match = re.match(r"^(\([^()]*\)|[\w'.]+)\s*(?:\((.*)\))?$", item)
    if not match:
        return Export(item, "value")
    name = match[1]
    if name.startswith("("):
        name = name[1:-1].strip()
    name = name.split(".")[-1] if re.match(r"^[A-Z][\w']*\.", name) and not re.fullmatch(r"[A-Z][\w'.]*", name) else name
    if match[2] is None:
        return Export(name, "type" if name[:1].isupper() else "value")
    subordinates = tuple(
        part[1:-1].strip() if part.startswith("(") else re.sub(r"^(type|pattern)\s+", "", part)
        for part in split_top(match[2])
    )
    return Export(name, "type", subordinates)


@dataclass
class Module:
    exports: list[Export] | None  # None: no export list
    body: str


def parse_module(text: str) -> Module:
    clean = strip_comments(text)
    match = re.search(r"^module\s+[\w.]+\s*(\((.*?)\))?\s*where\b", clean, re.M | re.S)
    if not match:
        return Module(None, clean)
    if match[1] is None:
        return Module(None, clean[match.end():])
    # The export list may contain nested parentheses; re-scan for the balanced end.
    start = clean.index("(", match.start())
    depth, end = 0, start
    for end in range(start, len(clean)):
        if clean[end] == "(":
            depth += 1
        elif clean[end] == ")":
            depth -= 1
            if depth == 0:
                break
    exports = [parse_export(item) for item in split_top(clean[start + 1:end])]
    return Module(exports, clean[end + 1:])


def signatures(body: str) -> dict[str, str]:
    """Top-level type signatures by name, with whitespace collapsed."""
    found: dict[str, str] = {}
    lines = body.splitlines()
    for index, line in enumerate(lines):
        match = re.match(r"^((?:\([^)]*\)|[a-z_][\w']*)(?:\s*,\s*(?:\([^)]*\)|[a-z_][\w']*))*)\s*::(.*)$", line)
        if not match:
            continue
        text = [match[2]]
        for following in lines[index + 1:]:
            if following and not following[0].isspace():
                break
            text.append(following)
        signature = " ".join(" ".join(text).split())
        for name in split_top(match[1]):
            found[name.strip("() ")] = signature
    return found


def declaration_members(body: str, type_name: str) -> set[str] | None:
    """Constructors and record fields of a data or newtype declared in this module."""
    lines = body.splitlines()
    for index, line in enumerate(lines):
        if not re.match(r"^(?:data|newtype)\s+(?:instance\s+)?" + re.escape(type_name) + r"\b", line):
            continue
        text = [line]
        for following in lines[index + 1:]:
            if following and not following[0].isspace():
                break
            text.append(following)
        declaration = " ".join(text)
        declaration = re.split(r"\bderiving\b", declaration)[0]
        if "=" not in declaration and " where" not in declaration:
            return set()
        members: set[str] = set()
        if re.search(r"\bwhere\b", declaration.split("=")[0]):
            # GADT syntax: constructor names precede "::".
            for name in re.findall(r"(?:where|;|\s)\s*([A-Z][\w']*(?:\s*,\s*[A-Z][\w']*)*)\s*::", declaration):
                members.update(part.strip() for part in name.split(","))
        else:
            constructors = declaration.split("=", 1)[1]
            depth, current, arms = 0, [], []
            for char in constructors:
                if char in "({[":
                    depth += 1
                elif char in ")}]":
                    depth -= 1
                if char == "|" and depth == 0:
                    arms.append("".join(current))
                    current = []
                else:
                    current.append(char)
            arms.append("".join(current))
            for arm in arms:
                arm = re.sub(r"^\s*forall[^.]*\.\s*", "", arm.strip())
                arm = re.sub(r"^.*=>\s*", "", arm) if "=>" in arm.split("{")[0] else arm
                constructor = re.match(r"\s*(\(:[^)]*\)|[A-Z][\w']*)", arm)
                if constructor:
                    members.add(constructor[1].strip("()"))
                record = re.search(r"\{(.*)\}", arm)
                if record:
                    for part in split_top(record[1]):
                        names = part.split("::")[0]
                        members.update(name.strip() for name in names.split(",") if name.strip())
        return members
    return None


# --- API of a package -------------------------------------------------------


@dataclass
class Item:
    name: str
    subordinates: tuple[str, ...] | None
    signature: str | None
    members: set[str] | None  # declared constructors and fields under T (..)
    local: bool
    origin: str  # the module whose export list names it


@dataclass
class PackageApi:
    modules: set[str]
    reexported: set[str]
    exports: dict[str, dict[str, Item]]
    no_export_list: set[str]
    unexpanded: list[str]


def module_path(tree: Tree, library: Library, module: str) -> str | None:
    for directory in library.source_dirs or ["."]:
        for suffix in (".hs", ".hsc", ".lhs"):
            path = f"{directory.rstrip('/')}/{module.replace('.', '/')}{suffix}".lstrip("./")
            if tree.read(path) is not None:
                return path
    return None


def package_api(tree: Tree, package: str) -> PackageApi | None:
    cabal = tree.read(f"{package}/{package}.cabal")
    if cabal is None:
        return None
    library = libraries(cabal)
    library.source_dirs = [f"{package}/{directory}" for directory in library.source_dirs]
    parsed: dict[str, Module | None] = {}

    def load(module: str) -> Module | None:
        if module not in parsed:
            path = module_path(tree, library, module)
            parsed[module] = parse_module(tree.read(path)) if path else None
        return parsed[module]

    api = PackageApi(set(library.exposed), set(library.reexported), {}, set(), [])

    def expand(module: str, seen: set[str]) -> dict[str, Item]:
        source = load(module)
        if source is None or source.exports is None:
            return {}
        sigs = signatures(source.body)
        items: dict[str, Item] = {}
        for export in source.exports:
            if export.kind == "module":
                inner = load(export.name)
                if export.name != module and inner is not None and export.name not in seen:
                    if inner.exports is None:
                        api.no_export_list.add(export.name)
                    items.update(expand(export.name, seen | {export.name}))
                elif export.name != module:
                    items[f"module {export.name}"] = Item(f"module {export.name}", None, None, None, False, module)
                continue
            members = None
            local = export.name in sigs or declaration_members(source.body, export.name) is not None
            if export.subordinates == ("..",):
                members = declaration_members(source.body, export.name)
                if members is None:
                    api.unexpanded.append(f"{module}: {export.name} (..)")
            items[export.name] = Item(export.name, export.subordinates, sigs.get(export.name), members, local, module)
        return items

    for module in sorted(library.exposed):
        source = load(module)
        if source is None:
            continue
        if source.exports is None:
            api.no_export_list.add(module)
            continue
        api.exports[module] = expand(module, {module})
    return api


@dataclass
class Changes:
    removed: list[tuple[str, str, str]] = field(default_factory=list)  # (name, why, origin module)
    changed: list[tuple[str, str]] = field(default_factory=list)


def compare(old: PackageApi, new: PackageApi) -> Changes:
    changes = Changes()
    for module in sorted((old.modules | old.reexported) - (new.modules | new.reexported)):
        changes.removed.append((module, "module removed", module))
    for module in sorted(old.exports.keys() & new.exports.keys()):
        before, after = old.exports[module], new.exports[module]
        for name in sorted(before.keys() - after.keys()):
            changes.removed.append((name.removeprefix("module "), f"export removed from {module}", before[name].origin))
        for name in sorted(before.keys() & after.keys()):
            was, now = before[name], after[name]
            if was.subordinates != now.subordinates:
                if was.subordinates == ("..",) or (was.subordinates and not now.subordinates):
                    changes.removed.append((name, f"export narrowed in {module}", was.origin))
                elif was.subordinates and now.subordinates != ("..",):
                    for gone in sorted(set(was.subordinates) - set(now.subordinates)):
                        changes.removed.append((gone, f"{name} member removed from {module}", was.origin))
            elif was.subordinates == ("..",) and was.members is not None and now.members is not None:
                for gone in sorted(was.members - now.members):
                    changes.removed.append((gone, f"{name} constructor or field removed in {module}", was.origin))
            if was.local and now.local and was.signature and now.signature and was.signature != now.signature:
                changes.changed.append((name, f"signature changed in {module}"))
    return changes


# --- changelogs -------------------------------------------------------------


def sections(text: str) -> list[tuple[str, str]]:
    """(heading line, full section text) for every "## " section, in order."""
    found = []
    matches = list(re.finditer(r"^## .*$", text, re.M))
    for index, match in enumerate(matches):
        end = matches[index + 1].start() if index + 1 < len(matches) else len(text)
        found.append((match[0].rstrip(), text[match.start():end]))
    return found


def is_open(heading: str, version: str, candidate: bool) -> bool:
    if heading.startswith("## [Unreleased]"):
        return True
    return candidate and re.match(r"^## \[?" + re.escape(version) + r"\b", heading) is not None


def subsections(section: str) -> dict[str, str]:
    found: dict[str, str] = {}
    matches = list(re.finditer(r"^### (.*)$", section, re.M))
    for index, match in enumerate(matches):
        end = matches[index + 1].start() if index + 1 < len(matches) else len(section)
        found[match[1].strip()] = found.get(match[1].strip(), "") + section[match.end():end]
    return found


def shape_errors(path: str, text: str, old: str | None, version: str, candidate: bool) -> list[str]:
    errors = []
    old_sections = dict(sections(old)) if old is not None else {}
    for heading, body in sections(text):
        if is_open(heading, version, candidate):
            lines = body.splitlines()[1:]
            for line in lines:
                if line.startswith("### "):
                    break
                if line.strip():
                    errors.append(f"{path}: an entry precedes the first heading in {heading!r}: {line.strip()[:60]}")
                    break
            for name in re.findall(r"^### (.*)$", body, re.M):
                if name.strip() not in HEADINGS:
                    errors.append(f"{path}: heading {name.strip()!r} in {heading!r} is not one of {', '.join(HEADINGS)}")
        elif old is not None:
            if heading not in old_sections:
                errors.append(f"{path}: published section {heading!r} is not in the tag")
            elif old_sections[heading].rstrip() != body.rstrip():
                errors.append(f"{path}: published section {heading!r} differs from the tag")
    return errors


def appears(name: str, text: str) -> bool:
    if re.fullmatch(r"[\w'.]+", name):
        return re.search(r"(?<![\w'])" + re.escape(name) + r"(?![\w'])", text) is not None
    return re.search(r"(?<![!#$%&*+./<=>?@\\^|~:-])" + re.escape(name) + r"(?![!#$%&*+./<=>?@\\^|~:-])", text) is not None


# --- main -------------------------------------------------------------------


def current_version(tree: Tree) -> str:
    versions = set()
    for package in PACKAGES:
        match = VERSION.search(tree.read(f"{package}/{package}.cabal") or "")
        if not match:
            raise SystemExit(f"no PVP version in {package}")
        versions.add(match[1])
    if len(versions) != 1:
        raise SystemExit(f"packages disagree on the version: {sorted(versions)}")
    return versions.pop()


def default_tag(root: Path, version: str) -> str:
    tags = subprocess.check_output(["git", "tag", "--list", "keiro-*"], cwd=root, text=True).split()
    eligible = [tag for tag in tags if TAG.fullmatch(tag) and key(tag[6:]) <= key(version)]
    if not eligible:
        raise SystemExit("no keiro-X.Y.Z.W tag at or below the cabal version")
    return max(eligible, key=lambda tag: key(tag[6:]))


def check(root: Path, since: str | None) -> tuple[list[str], list[str]]:
    work = Tree(root, None)
    version = current_version(work)
    tag = since or default_tag(root, version)
    match = TAG.fullmatch(tag)
    candidate = match is None or key(match[1]) < key(version)
    old_tree = Tree(root, tag)
    errors: list[str] = []
    notes: list[str] = []
    try:
        for path in ["CHANGELOG.md", *(f"{package}/CHANGELOG.md" for package in PACKAGES)]:
            text = work.read(path)
            if text is None:
                errors.append(f"{path}: missing")
                continue
            errors.extend(shape_errors(path, text, old_tree.read(path), version, candidate))
        for package in PACKAGES:
            new = package_api(work, package)
            old = package_api(old_tree, package)
            if new is None:
                errors.append(f"{package}: no cabal file")
                continue
            for module in sorted(new.no_export_list - NO_EXPORT_LIST.keys()):
                errors.append(f"{package}: {module} has no export list (add one, or allowlist it with a reason)")
            notes.extend(f"{package}: wildcard not expanded: {item}" for item in sorted(set(new.unexpanded)))
            if old is None:
                continue
            changes = compare(old, new)
            changelog = work.read(f"{package}/CHANGELOG.md") or ""
            open_sections = [body for heading, body in sections(changelog) if is_open(heading, version, candidate)]
            whole = "\n".join(open_sections)
            breaking = "\n".join(subsections(body).get(BREAKING, "") for body in open_sections)
            removed_modules = {name for name, why, _ in changes.removed if why == "module removed"}
            for name, why, origin in changes.removed:
                # Naming a removed module covers every name it exported.
                if why != "module removed" and origin in removed_modules and appears(origin, breaking):
                    continue
                if not appears(name, breaking):
                    errors.append(f"{package}: {name} ({why}) is not named under ### {BREAKING}")
            for name, why in changes.changed:
                if not appears(name, whole):
                    errors.append(f"{package}: {name} ({why}) is not named in the open changelog section")
    finally:
        old_tree.close()
    return errors, notes


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--since", help="release tag to compare with (default: the newest keiro-X.Y.Z.W tag not above the cabal version)")
    parser.add_argument("--root", type=Path, default=ROOT)
    arguments = parser.parse_args(argv)
    errors, notes = check(arguments.root, arguments.since)
    if notes:
        print("wildcards not expanded:")
        for note in notes:
            print(f"  {note}")
    for error in errors:
        print(error, file=sys.stderr)
    if errors:
        return 1
    print("ok: changelogs name every public API change")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
