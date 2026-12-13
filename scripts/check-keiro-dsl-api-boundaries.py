#!/usr/bin/env python3
"""Enforce the supported module list and the constructor boundaries of keiro-dsl.

The keiro-dsl library exposes every module its executable and tests need, but
only the modules in PUBLIC_MODULES are its supported interface. The contract is
documented in three places this script keeps in step:

- PUBLIC_MODULES, below;
- the bulleted module list in the package `description` of keiro-dsl.cabal;
- the Haddock module header of every other exposed module, which carries
  INTERNAL_NOTICE, the sentence saying the module is internal.

An exposed module is public exactly when its header lacks the notice. The
`keiro-dsl-public-api-test` suite may import only public modules (and its own).
`generated-haskell-language-internal` (private) holds the generated Haskell
language model, which the library may not expose.

Changing the public list is a versioning decision: adding a module is a minor
version and removing one a major version. Change PUBLIC_MODULES, the package
description and the module header in the same commit.
"""

from __future__ import annotations

import argparse
import re
import sys
from dataclasses import dataclass
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
CABAL_FILE = ROOT / "keiro-dsl" / "keiro-dsl.cabal"
SOURCE_ROOT = ROOT / "keiro-dsl" / "src"
PRIVATE_SOURCE_ROOT = ROOT / "keiro-dsl" / "internal"
GENERATED_LANGUAGE_MODULE = "Keiro.Dsl.GeneratedHaskellLanguage"
PRIVATE_LIBRARY = "generated-haskell-language-internal"
PUBLIC_API_TEST_ROOT = ROOT / "keiro-dsl" / "test" / "public-api"
INTERNAL_NOTICE = (
    "This module is internal to keiro-dsl and not covered by the package versioning policy; "
    "see the package description for the supported modules."
)
PREPARED_CONSTRUCTOR_ALLOWLIST: set[tuple[str, str]] = set()

# The supported modules, exactly. See
# docs/plans/360-retire-predecessor-ledger-and-edition-migration-paths-and-set-the-keiro-dsl-1-0-library-boundary.md.
PUBLIC_MODULES: frozenset[str] = frozenset(
    {
        "Keiro.Dsl.CheckReport",
        "Keiro.Dsl.CodecCompare",
        "Keiro.Dsl.Composition",
        "Keiro.Dsl.Diff",
        "Keiro.Dsl.DiffReport",
        "Keiro.Dsl.Expression",
        "Keiro.Dsl.Frontend",
        "Keiro.Dsl.Grammar",
        "Keiro.Dsl.LanguageVersion",
        "Keiro.Dsl.Parser",
        "Keiro.Dsl.PrettyPrint",
        "Keiro.Dsl.SemanticContract",
        "Keiro.Dsl.Source",
        "Keiro.Dsl.SourceIndex",
        "Keiro.Dsl.Syntax",
        "Keiro.Dsl.Topology",
        "Keiro.Dsl.TypeGraph",
        "Keiro.Dsl.Validate",
        "Keiro.Dsl.Workspace",
        "Keiro.Dsl.WorkspaceDiff",
    }
)

# The generation back end. None of these may ever be public: the command line
# is the generation interface.
BACK_END_MODULES: frozenset[str] = frozenset(
    f"Keiro.Dsl.{name}"
    for name in (
        "Scaffold",
        "ScaffoldRun",
        "ScaffoldRecord",
        "WorkspaceScaffold",
        "WorkspaceRecord",
        "WorkspaceAdoption",
        "ConformancePackage",
        "SidecarNames",
        "RetiredSidecars",
        "LedgerFailure",
        "Manifest",
        "Harness",
        "ServiceHarness",
        "Skeleton",
        "Goldens",
        "HaskellImport",
        "HaskellName",
    )
)

DESCRIPTION_MODULE = re.compile(r'^\s+\*\s+"(?P<name>[A-Z][A-Za-z0-9_.\']*)"\s*$')
IMPORT = re.compile(r"^import\s+(?:qualified\s+)?(?P<name>Keiro\.Dsl\.[A-Za-z0-9_.']+)", re.MULTILINE)

PROTECTED_EXPORTS: dict[str, tuple[set[str], set[str]]] = {
    "Keiro.Dsl.AggregateType": ({"AggregateHaskellSource"}, set()),
    "Keiro.Dsl.NominalType": ({"NominalTypeRegistry"}, {"nominalTypes"}),
    "Keiro.Dsl.Diff": ({"ChangeContext"}, {"changeContextRoot", "changeContextPaths"}),
}

COMPONENT_HEADER = re.compile(
    r"^(?:library(?:[ \t]+[A-Za-z0-9_-]+)?|executable[ \t]+\S+|"
    r"test-suite[ \t]+\S+|benchmark[ \t]+\S+|foreign-library[ \t]+\S+)\s*$",
    re.MULTILINE,
)
MODULE_HEADER = re.compile(
    r"^module\s+(?P<name>[A-Z][A-Za-z0-9_.']*)\s*\n"
    r"\s*\((?P<exports>.*?)\n\s*\)\s*\nwhere\s*$",
    re.MULTILINE | re.DOTALL,
)
TYPE_EXPORT = re.compile(
    r"^(?:type\s+)?(?P<name>[A-Z][A-Za-z0-9_']*)"
    r"(?:\s*\((?P<members>.*)\))?$"
)


class ParseFailure(ValueError):
    """The narrow source-policy parser encountered an unsupported shape."""


@dataclass(frozen=True)
class Component:
    header: str
    body: str


@dataclass(frozen=True)
class ExportItem:
    text: str
    name: str | None
    members: str | None


def parse_components(cabal_text: str) -> list[Component]:
    matches = list(COMPONENT_HEADER.finditer(cabal_text))
    if not matches:
        raise ParseFailure(f"{CABAL_FILE.relative_to(ROOT)}: no Cabal components found")
    components: list[Component] = []
    for index, match in enumerate(matches):
        end = matches[index + 1].start() if index + 1 < len(matches) else len(cabal_text)
        components.append(Component(match.group(0).strip(), cabal_text[match.end() : end]))
    return components


def component(components: list[Component], header: str) -> Component:
    matches = [candidate for candidate in components if candidate.header == header]
    if len(matches) != 1:
        raise ParseFailure(
            f"{CABAL_FILE.relative_to(ROOT)}: expected exactly one `{header}` stanza, found {len(matches)}"
        )
    return matches[0]


def component_field(component_value: Component, field: str) -> list[str]:
    field_pattern = re.compile(rf"^  {re.escape(field)}:\s*(?P<inline>.*)$", re.MULTILINE)
    matches = list(field_pattern.finditer(component_value.body))
    if len(matches) != 1:
        raise ParseFailure(
            f"{CABAL_FILE.relative_to(ROOT)}: `{component_value.header}` must have exactly one `{field}` field"
        )
    match = matches[0]
    values = match.group("inline").split()
    remaining = component_value.body[match.end() :].splitlines()
    for line in remaining:
        if not line.strip() or line.lstrip().startswith("--"):
            continue
        if line.startswith("    "):
            values.extend(line.strip().split())
            continue
        break
    return values


def module_source(module_name: str) -> Path:
    return SOURCE_ROOT.joinpath(*module_name.split(".")).with_suffix(".hs")


def split_top_level_exports(exports: str) -> list[str]:
    if "{-" in exports or "-}" in exports:
        raise ParseFailure("block comments in module export lists are not supported")
    uncommented = "\n".join(line.split("--", 1)[0] for line in exports.splitlines())
    items: list[str] = []
    current: list[str] = []
    depth = 0
    for character in uncommented:
        if character == "(":
            depth += 1
        elif character == ")":
            depth -= 1
            if depth < 0:
                raise ParseFailure("unbalanced parenthesis in module export list")
        if character == "," and depth == 0:
            item = " ".join("".join(current).split())
            if item:
                items.append(item)
            current = []
        else:
            current.append(character)
    if depth != 0:
        raise ParseFailure("unbalanced parenthesis in module export list")
    item = " ".join("".join(current).split())
    if item:
        items.append(item)
    return items


def parse_exports(source_text: str, expected_module: str) -> list[ExportItem]:
    match = MODULE_HEADER.search(source_text)
    if match is None:
        raise ParseFailure(f"{expected_module}: explicit formatted module export list was not found")
    if match.group("name") != expected_module:
        raise ParseFailure(
            f"{expected_module}: source declares unexpected module `{match.group('name')}`"
        )
    exports: list[ExportItem] = []
    for text in split_top_level_exports(match.group("exports")):
        type_match = TYPE_EXPORT.fullmatch(text)
        exports.append(
            ExportItem(
                text=text,
                name=type_match.group("name") if type_match else None,
                members=type_match.group("members") if type_match else None,
            )
        )
    if not exports:
        raise ParseFailure(f"{expected_module}: export list was empty")
    return exports


def check_export_contract(
    path_label: str,
    exports: list[ExportItem],
    abstract_types: set[str],
    required_functions: set[str],
) -> list[str]:
    failures: list[str] = []
    texts = {item.text for item in exports}
    for type_name in sorted(abstract_types):
        matches = [item for item in exports if item.name == type_name]
        if not matches:
            failures.append(f"{path_label}: `{type_name}` is not exported")
        elif len(matches) != 1 or matches[0].text != type_name:
            rendered = ", ".join(f"`{item.text}`" for item in matches)
            failures.append(
                f"{path_label}: `{type_name}` must be exported abstractly; found {rendered}"
            )
    for function_name in sorted(required_functions):
        if function_name not in texts:
            failures.append(f"{path_label}: required projection `{function_name}` is not exported")
    return failures


def check_prepared_exports(
    module_name: str, path_label: str, exports: list[ExportItem]
) -> list[str]:
    failures: list[str] = []
    for item in exports:
        if item.name is None or not item.name.startswith("Prepared"):
            continue
        if item.members is not None and (module_name, item.name) not in PREPARED_CONSTRUCTOR_ALLOWLIST:
            failures.append(
                f"{path_label}: prepared type `{item.name}` must be abstract; found `{item.text}`"
            )
    return failures


def description_modules(cabal_text: str) -> list[str]:
    """The modules bulleted in the package description, in order."""
    match = re.search(r"^description:\s*\n(?P<body>(?:[ \t]+.*\n|[ \t]*\n)*)", cabal_text, re.MULTILINE)
    if match is None:
        raise ParseFailure(f"{CABAL_FILE.relative_to(ROOT)}: no package description")
    return [
        found.group("name")
        for line in match.group("body").splitlines()
        if (found := DESCRIPTION_MODULE.match(line))
    ]


def module_header(source_text: str) -> str | None:
    """The Haddock module header, whitespace-normalised, or None when there is none.

    It is the run of line comments directly above the `module` line, and it
    must open with `-- |`. A notice anywhere else in the file does not count.
    """
    lines = source_text.splitlines()
    module_line = next((index for index, line in enumerate(lines) if line.startswith("module ")), None)
    if module_line is None:
        return None
    start = module_line
    while start > 0 and lines[start - 1].startswith("--"):
        start -= 1
    if start == module_line or not lines[start].startswith("-- |"):
        return None
    text = " ".join(line[2:].strip().removeprefix("|") for line in lines[start:module_line])
    return " ".join(text.split())


def check_notice(module_name: str, path_label: str, source_text: str) -> list[str]:
    header = module_header(source_text)
    internal = header is not None and INTERNAL_NOTICE in header
    if module_name in PUBLIC_MODULES and internal:
        return [f"{path_label}: public module `{module_name}` carries the internal-module notice"]
    if module_name not in PUBLIC_MODULES and not internal:
        return [
            f"{path_label}: `{module_name}` is not in PUBLIC_MODULES, so its Haddock module header must say: {INTERNAL_NOTICE}"
        ]
    return []


def check_public_api_imports(files: dict[str, str]) -> list[str]:
    """The public-API suite imports only public modules and its own modules."""
    local = {
        match.group(1)
        for text in files.values()
        if (match := re.search(r"^module\s+([A-Z][A-Za-z0-9_.']*)", text, re.MULTILINE))
    }
    failures: list[str] = []
    for path_label, text in sorted(files.items()):
        for found in IMPORT.finditer(text):
            name = found.group("name")
            if name not in PUBLIC_MODULES and name not in local:
                failures.append(f"{path_label}: imports `{name}`, which is not in PUBLIC_MODULES")
    return failures


def check_cabal(cabal_text: str, cabal_label: str | None = None) -> tuple[list[str], list[str]]:
    """Check the library stanzas and the description; return failures and the exposed modules."""
    label = cabal_label or str(CABAL_FILE.relative_to(ROOT))
    components = parse_components(cabal_text)
    main_library = component(components, "library")
    private_library = component(components, f"library {PRIVATE_LIBRARY}")
    main_exposed = component_field(main_library, "exposed-modules")
    failures: list[str] = []

    for module_name in sorted(PUBLIC_MODULES - set(main_exposed)):
        failures.append(f"{label}: public module `{module_name}` is not exposed by the library")
    described = description_modules(cabal_text)
    for module_name in sorted({name for name in described if described.count(name) > 1}):
        failures.append(f"{label}: the package description lists `{module_name}` more than once")
    for module_name in sorted(set(described) - PUBLIC_MODULES):
        failures.append(
            f"{label}: the package description lists `{module_name}`, which is not in PUBLIC_MODULES"
        )
    for module_name in sorted(PUBLIC_MODULES - set(described)):
        failures.append(
            f"{label}: public module `{module_name}` is missing from the package description"
        )

    # The generated Haskell language model stays in its own private library.
    private_exposed = component_field(private_library, "exposed-modules")
    visibility = component_field(private_library, "visibility")
    private_source_dirs = component_field(private_library, "hs-source-dirs")
    if GENERATED_LANGUAGE_MODULE in main_exposed:
        failures.append(
            f"{label}: `{GENERATED_LANGUAGE_MODULE}` must not be exposed by the main library"
        )
    if private_exposed.count(GENERATED_LANGUAGE_MODULE) != 1:
        failures.append(
            f"{label}: `{GENERATED_LANGUAGE_MODULE}` must be exposed exactly once by `library {PRIVATE_LIBRARY}`"
        )
    if visibility != ["private"]:
        failures.append(
            f"{label}: `library {PRIVATE_LIBRARY}` must declare `visibility: private`"
        )
    if private_source_dirs != ["internal"]:
        failures.append(
            f"{label}: `library {PRIVATE_LIBRARY}` must declare `hs-source-dirs: internal`"
        )
    return failures, main_exposed


def check_constants() -> list[str]:
    """The public list may never name a back-end module."""
    return [
        f"PUBLIC_MODULES names back-end module `{module}`"
        for module in sorted(PUBLIC_MODULES & BACK_END_MODULES)
    ]


def run_policy() -> list[str]:
    cabal_text = CABAL_FILE.read_text()
    failures = check_constants()
    cabal_failures, main_exposed = check_cabal(cabal_text)
    failures.extend(cabal_failures)
    private_source = PRIVATE_SOURCE_ROOT.joinpath(*GENERATED_LANGUAGE_MODULE.split(".")).with_suffix(".hs")
    if not private_source.is_file():
        failures.append(
            f"{private_source.relative_to(ROOT)}: private source for `{GENERATED_LANGUAGE_MODULE}` was not found"
        )
    parsed: dict[str, tuple[str, list[ExportItem]]] = {}

    for module_name in main_exposed:
        source = module_source(module_name)
        path_label = str(source.relative_to(ROOT))
        if not source.is_file():
            failures.append(f"{path_label}: source for exposed module `{module_name}` was not found")
            continue
        source_text = source.read_text()
        failures.extend(check_notice(module_name, path_label, source_text))
        try:
            exports = parse_exports(source_text, module_name)
        except ParseFailure as error:
            failures.append(f"{path_label}: {error}")
            continue
        parsed[module_name] = (path_label, exports)
        failures.extend(check_prepared_exports(module_name, path_label, exports))

    for module_name, (abstract_types, required_functions) in PROTECTED_EXPORTS.items():
        if module_name not in main_exposed:
            failures.append(
                f"{CABAL_FILE.relative_to(ROOT)}: protected module `{module_name}` is not exposed by the main library"
            )
            continue
        parsed_module = parsed.get(module_name)
        if parsed_module is None:
            continue
        path_label, exports = parsed_module
        failures.extend(
            check_export_contract(path_label, exports, abstract_types, required_functions)
        )

    public_api_files = {
        str(path.relative_to(ROOT)): path.read_text() for path in sorted(PUBLIC_API_TEST_ROOT.rglob("*.hs"))
    }
    if not public_api_files:
        failures.append(f"{PUBLIC_API_TEST_ROOT.relative_to(ROOT)}: no public-API test sources found")
    failures.extend(check_public_api_imports(public_api_files))
    return failures


def self_test_cabal(described: list[str], exposed: list[str]) -> str:
    return (
        "name: keiro-dsl\n"
        + "description:\n"
        + "  The supported modules:\n"
        + "  .\n"
        + "".join(f'  * "{module}"\n' for module in described)
        + "  .\n"
        + "  Others are internal.\n"
        + "\n"
        + "library generated-haskell-language-internal\n"
        + "  visibility: private\n"
        + "  hs-source-dirs: internal\n"
        + "  exposed-modules: Keiro.Dsl.GeneratedHaskellLanguage\n"
        + "\n"
        + "library\n"
        + "  hs-source-dirs: src\n"
        + "  exposed-modules:\n"
        + "".join(f"    {module}\n" for module in exposed)
    )


def expect_failures(label: str, failures: list[str], expected: list[str]) -> None:
    missing = [fragment for fragment in expected if not any(fragment in failure for failure in failures)]
    if missing or len(failures) != len(expected):
        raise AssertionError(f"{label}: expected failures matching {expected}, got {failures}")


def run_self_test() -> None:
    accepted = """module Example.Accepted
  ( PreparedExample,
    preparedExampleImpact,
  )
where
"""
    rejected = """module Example.Rejected
  ( PreparedExample (..),
    PreparedFuture (PreparedFuture),
  )
where
"""
    accepted_exports = parse_exports(accepted, "Example.Accepted")
    accepted_failures = check_export_contract(
        "accepted.hs", accepted_exports, {"PreparedExample"}, {"preparedExampleImpact"}
    ) + check_prepared_exports("Example.Accepted", "accepted.hs", accepted_exports)
    if accepted_failures:
        raise AssertionError(f"accepted fixture failed: {accepted_failures}")

    rejected_exports = parse_exports(rejected, "Example.Rejected")
    rejected_failures = check_export_contract(
        "rejected.hs", rejected_exports, {"PreparedExample"}, {"preparedExampleImpact"}
    ) + check_prepared_exports("Example.Rejected", "rejected.hs", rejected_exports)
    if len(rejected_failures) != 4:
        raise AssertionError(f"rejected fixture produced unexpected failures: {rejected_failures}")

    # The package description and the exposed list.
    public = sorted(PUBLIC_MODULES)
    internal = "Keiro.Dsl.ScaffoldRun"
    exposed = public + [internal]

    def cabal_failures(label: str, cabal_text: str) -> list[str]:
        return check_cabal(cabal_text, label)[0]

    expect_failures("accepted.cabal", cabal_failures("accepted.cabal", self_test_cabal(public, exposed)), [])
    expect_failures(
        "description-extra.cabal",
        cabal_failures("description-extra.cabal", self_test_cabal(public + [internal], exposed)),
        [f"the package description lists `{internal}`, which is not in PUBLIC_MODULES"],
    )
    expect_failures(
        "description-missing.cabal",
        cabal_failures("description-missing.cabal", self_test_cabal(public[1:], exposed)),
        [f"public module `{public[0]}` is missing from the package description"],
    )
    expect_failures(
        "description-duplicate.cabal",
        cabal_failures("description-duplicate.cabal", self_test_cabal(public + [public[0]], exposed)),
        [f"the package description lists `{public[0]}` more than once"],
    )
    expect_failures(
        "public-not-exposed.cabal",
        cabal_failures("public-not-exposed.cabal", self_test_cabal(public, exposed[1:])),
        [f"public module `{public[0]}` is not exposed by the library"],
    )
    expect_failures(
        "generated-language-exposed.cabal",
        cabal_failures(
            "generated-language-exposed.cabal",
            self_test_cabal(public, exposed + [GENERATED_LANGUAGE_MODULE]),
        ),
        [f"`{GENERATED_LANGUAGE_MODULE}` must not be exposed by the main library"],
    )

    # The internal-module notice in Haddock module headers.
    first, rest = INTERNAL_NOTICE.split("; ", 1)
    # The notice may wrap across comment lines.
    noticed = f"-- | Scaffold internals.\n--\n-- {first};\n-- {rest}\nmodule {internal}\n  ( x,\n  )\nwhere\n"
    plain = f"-- | Scaffold internals.\nmodule {internal}\n  ( x,\n  )\nwhere\n"
    body_only = f"-- | Scaffold internals.\nmodule {internal}\n  ( x,\n  )\nwhere\n\n-- {INTERNAL_NOTICE}\n"
    not_haddock = f"-- {INTERNAL_NOTICE}\nmodule {internal}\n  ( x,\n  )\nwhere\n"
    expect_failures("internal-noticed.hs", check_notice(internal, "internal-noticed.hs", noticed), [])
    expect_failures(
        "internal-plain.hs",
        check_notice(internal, "internal-plain.hs", plain),
        [f"`{internal}` is not in PUBLIC_MODULES, so its Haddock module header must say"],
    )
    expect_failures(
        "internal-body-only.hs",
        check_notice(internal, "internal-body-only.hs", body_only),
        [f"`{internal}` is not in PUBLIC_MODULES, so its Haddock module header must say"],
    )
    expect_failures(
        "internal-not-haddock.hs",
        check_notice(internal, "internal-not-haddock.hs", not_haddock),
        [f"`{internal}` is not in PUBLIC_MODULES, so its Haddock module header must say"],
    )
    public_module = public[0]
    expect_failures(
        "public-plain.hs",
        check_notice(public_module, "public-plain.hs", plain.replace(internal, public_module)),
        [],
    )
    expect_failures(
        "public-noticed.hs",
        check_notice(public_module, "public-noticed.hs", noticed.replace(internal, public_module)),
        [f"public module `{public_module}` carries the internal-module notice"],
    )

    # The public-API suite's imports.
    suite = {
        "Main.hs": f"module Main (main) where\n\nimport {public_module} (x)\nimport Probe (y)\n",
        "Probe.hs": f"module Probe (y) where\n\nimport qualified {public[1]} as P\n",
    }
    expect_failures("public-api-accepted", check_public_api_imports(suite), [])
    suite["Probe.hs"] += f"import {internal} (z)\n"
    expect_failures(
        "public-api-internal-import",
        check_public_api_imports(suite),
        [f"Probe.hs: imports `{internal}`, which is not in PUBLIC_MODULES"],
    )

    if check_constants():
        raise AssertionError(f"PUBLIC_MODULES names back-end modules: {check_constants()}")
    print("keiro-dsl API boundary policy self-test: OK")


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--self-test", action="store_true")
    arguments = parser.parse_args()
    if arguments.self_test:
        run_self_test()
        return
    try:
        failures = run_policy()
    except ParseFailure as error:
        failures = [str(error)]
    if failures:
        for failure in failures:
            print(f"keiro-dsl API boundary policy: {failure}", file=sys.stderr)
        raise SystemExit(1)
    print("keiro-dsl API boundary policy: OK")


if __name__ == "__main__":
    main()
