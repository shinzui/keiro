#!/usr/bin/env python3
"""Optional Buck2 pilot for five DSL conformance components (plan 305).

The pilot never touches the authored tree. It works in a detached git worktree
at dist-conformance/buck2-pilot/checkout, where `cabal buck2` (the pinned
cabal-buck2 generator) writes Buck2 build files from the existing .cabal files,
and Buck2 compiles the components by invoking GHC directly. Cabal still solves
and builds the external dependencies into its store.

Operations:

  prepare             create or refresh the worktree, run the generator, and
                      check each generated target against its .cabal stanza
  build               buck2 build the five components
  test                buck2 test them, rerunning every assertion
  mutation            service workflow-name and process reaction guard
                      mutations: each must compile and fail for its expected
                      reason, then pass once restored
  invalidation-check  edit inputs and record which actions rerun

Common options: --mode dev|opt (Buck2 build mode; opt matches Cabal's -O1),
--granularity component|module, --commit REV (default HEAD).

Run from the repository root inside `nix develop`, after
`python3 tools/buck2-conformance/bootstrap.py`. Buck2 is not a release
prerequisite; nothing in `just verify` depends on this script.
"""

from __future__ import annotations

import argparse
import ast
import contextlib
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parents[1]
PILOT = ROOT / "dist-conformance" / "buck2-pilot"
CHECKOUT = PILOT / "checkout"
BIN = PILOT / "bin"
REPORTS = PILOT / "reports"
PINS = ROOT / "tools" / "buck2-conformance" / "dependencies.json"
STATE = PILOT / "state.json"
SERVICE_DIR = "keiro-dsl/test/conformance-service-package"
SERVICE_PACKAGE_DIR = SERVICE_DIR + "/runtime/src/keiro-dsl-conformance.workspace.workspace-proof"

# (package directory, .cabal file name, component) for the five components.
COMPONENTS = (
    ("keiro-dsl", "keiro-dsl.cabal", "keiro-dsl-conformance"),
    ("keiro-dsl", "keiro-dsl.cabal", "keiro-dsl-conformance-structural-nominals"),
    ("keiro-dsl", "keiro-dsl.cabal", "keiro-dsl-conformance-aggregates-language6"),
    (SERVICE_PACKAGE_DIR, "keiro-workspace-proof-conformance.cabal", "conformance"),
    ("keiro-dsl", "keiro-dsl.cabal", "keiro-dsl-conformance-process-reactions"),
)
# Nested Cabal packages whose directories lie inside keiro-dsl's source tree.
# Open-source Buck2 refuses a source file that belongs to a subpackage (a
# directory with its own BUCK file), so a generated BUCK file here makes the
# whole //keiro-dsl package unloadable. The excluded package is outside the dependency
# closure of the five pilot components; the pilot removes its generated
# Buck2 files after each generation and leaves cabal.project, and therefore
# the dependency solution, unchanged.
PILOT_EXCLUDED_PACKAGES = {
    "keiro-dsl/test/conformance-behavior-complete": "keiro-dsl-behavior-complete-report",
}
# Packages whose Template Haskell reads package-relative files at compile time
# (keiro-migrations embeds expected-schema/, migrations/, ... through
# makeRelativeToProject and embedDir). Cabal compiles from the package
# directory; cabal-buck2 0.6.0.0 compiles from the project root and does not
# make extra-source-files inputs of the compile, and GHC's -working-dir also
# rebases the rule's other relative paths. The pilot therefore links each
# top-level extra-source-files entry into the worktree root and adds the
# package's generated <pkg>-extra-source-files target to the compile through a
# harmless -i flag, so an edit to an embedded file still invalidates it.
PILOT_TH_FILE_PACKAGES = ("keiro-migrations",)
LIST_FIELDS = ("ghc-options", "default-extensions", "other-extensions", "build-depends", "other-modules",
               "hs-source-dirs", "exposed-modules", "autogen-modules", "cpp-options")
COMPILE_LINE = re.compile(r"^\[\s*\d+ of \d+\] Compiling ", re.MULTILINE)


class PilotError(RuntimeError):
    pass


# --------------------------------------------------------------------------
# Running commands


def environment():
    env = dict(os.environ)
    env["PATH"] = f"{BIN}{os.pathsep}{env.get('PATH', '')}"
    return env


def run(command, *, cwd=CHECKOUT, check=True, capture=False, log=None, quiet=False):
    started = time.monotonic()
    if not quiet:
        print(f"+ {' '.join(map(str, command))}", flush=True)
    completed = subprocess.run(list(map(str, command)), cwd=cwd, env=environment(), text=True,
                               capture_output=capture or log is not None)
    elapsed = time.monotonic() - started
    output = ((completed.stdout or "") + (completed.stderr or "")) if (capture or log is not None) else ""
    if log is not None:
        log.parent.mkdir(parents=True, exist_ok=True)
        with log.open("a") as handle:
            handle.write(f"$ {' '.join(map(str, command))}\n{output}\n[exit {completed.returncode} after {elapsed:.1f}s]\n\n")
    if check and completed.returncode != 0:
        raise PilotError(f"{' '.join(map(str, command))} exited {completed.returncode}\n{output[-6000:]}")
    return completed.returncode, output, elapsed


# The baseline's CPU budget: Cabal runs with `jobs: $ncpus`. Buck2's build and
# test commands get the same bound explicitly, so compile actions and
# concurrently running test binaries never exceed it.
JOBS = os.cpu_count() or 1


def buck2(*arguments, **options):
    if arguments and arguments[0] in ("build", "test"):
        arguments = (arguments[0], "-j", str(JOBS), *arguments[1:])
    return run([BIN / "buck2", *arguments], **options)


# --------------------------------------------------------------------------
# Worktree and generation


def pins():
    return json.loads(PINS.read_text())


def generated_inputs():
    """The files cabal buck2 reads: a change to any of them needs regeneration."""
    files = [CHECKOUT / "cabal.project"]
    files += [CHECKOUT / line for line in run(["git", "ls-files", "*.cabal"], capture=True, quiet=True)[1].split()]
    return [path for path in files if path.exists()]


def digest_files(paths):
    digest = hashlib.sha256()
    for path in sorted(paths):
        digest.update(str(path.relative_to(CHECKOUT)).encode())
        digest.update(path.read_bytes())
    return digest.hexdigest()


def tool_identity():
    ghc = shutil.which("ghc")
    return {
        "ghc": subprocess.check_output(["ghc", "--numeric-version"], text=True).strip(),
        "ghc_executable": os.path.realpath(ghc) if ghc else None,
        "cabal": subprocess.check_output(["cabal", "--numeric-version"], text=True).strip(),
    }


def load_state():
    return json.loads(STATE.read_text()) if STATE.exists() else {}


def save_state(state):
    STATE.parent.mkdir(parents=True, exist_ok=True)
    STATE.write_text(json.dumps(state, indent=2, sort_keys=True) + "\n")


def ensure_worktree(commit):
    sha = run(["git", "rev-parse", f"{commit}^{{commit}}"], cwd=ROOT, capture=True, quiet=True)[1].strip()
    state = load_state()
    recreate = not (CHECKOUT / ".git").exists() or state.get("commit") != sha or state.get("pins") != pins()
    if recreate:
        if CHECKOUT.exists():
            with contextlib.suppress(PilotError):
                buck2("kill", check=False, capture=True)
            run(["git", "worktree", "remove", "--force", CHECKOUT], cwd=ROOT, check=False)
            if CHECKOUT.exists():
                shutil.rmtree(CHECKOUT)
        run(["git", "worktree", "prune"], cwd=ROOT)
        CHECKOUT.parent.mkdir(parents=True, exist_ok=True)
        run(["git", "worktree", "add", "--detach", CHECKOUT, sha], cwd=ROOT)
        state = {"commit": sha, "pins": pins()}
        save_state(state)
    return sha, state


def prebuilt_frameworks():
    """macOS frameworks that prebuilt store packages registered (Cabal's `frameworks:`).

    GHC adds `-framework X` for these when Cabal links against the installed
    package, but cabal-buck2 0.6.0.0 does not carry the field into its
    prebuilt-library targets, so a static (`-m opt`) link misses them.
    """
    plan_path = CHECKOUT / "dist-newstyle" / "cache" / "plan.json"
    database = CHECKOUT / "third-party" / "haskell" / "cabal-store" / "package.db"
    if not plan_path.exists() or not database.exists():
        return []
    found = set()
    for unit in json.loads(plan_path.read_text())["install-plan"]:
        conf = database / f"{unit['id']}.conf"
        if unit.get("style") == "local" or not conf.exists():
            continue
        match = re.search(r"^frameworks:\s*(.*(?:\n\s+.*)*)", conf.read_text(), re.MULTILINE)
        if match:
            found.update(match.group(1).split())
    return sorted(found)


def starlark(value):
    """A Starlark literal for JSON-shaped data (Starlark spells booleans True/False)."""
    if isinstance(value, bool):
        return "True" if value else "False"
    if isinstance(value, dict):
        return "{" + ", ".join(f"{json.dumps(k)}: {starlark(v)}" for k, v in sorted(value.items())) + "}"
    if isinstance(value, list):
        return "[" + ", ".join(starlark(v) for v in value) + "]"
    if value is None:
        return "None"
    return json.dumps(value)


def pilot_config(granularity, frameworks):
    """Write the pilot-owned root cabal-buck2.bzl; True when its keys changed (regeneration needed)."""
    path = CHECKOUT / "cabal-buck2.bzl"
    every = {}
    if granularity == "module":
        every["*"] = {"compile_granularity": "module"}
    link = [flag for name in frameworks for flag in ("-framework", name)]
    for kind in ("executable", "test-suite"):
        if link:
            every[kind] = {"linker_flags": link}
    overrides = {package: {package: {"compiler_flags": [f"-i$(location //{package}:{package}-extra-source-files)"]}}
                 for package in PILOT_TH_FILE_PACKAGES}
    text = ("# Pilot-owned (scripts/run-buck2-conformance.py); regenerated on every prepare.\n"
            "# linker_flags: the macOS frameworks of prebuilt packages, which cabal-buck2\n"
            "# 0.6.0.0 drops. compile_granularity: the experimental per-module mode (the\n"
            "# key the bundled rules accept; the 0.6.0.0 README says per_module).\n"
            "# OVERRIDES: declare the files that Template Haskell embeds as compile inputs.\n"
            f"DEFAULTS = {starlark({'*': every})}\n"
            f"OVERRIDES = {starlark(overrides)}\n")
    old = path.read_text() if path.exists() else None
    keys_changed = old is None or "DEFAULTS" not in old or "OVERRIDES" not in old
    if old != text:
        path.write_text(text)
    return keys_changed


def generate(state, granularity, *, force=False):
    changed = pilot_config(granularity, state.get("frameworks", []))
    inputs = digest_files(generated_inputs())
    identity = tool_identity()
    fresh = (not force and not changed and state.get("generated_inputs") == inputs
             and state.get("tools") == identity and state.get("granularity") == granularity
             and state.get("frameworks") is not None
             and (CHECKOUT / "cabal-buck2" / "packages.bzl").exists())
    if fresh:
        exclude_nested_packages()
        link_embedded_files()
        print("prepare: generated Buck2 files are current", flush=True)
        return 0.0
    _, _, elapsed = run(["cabal", "buck2", "--enable-tests"], log=REPORTS / "generate.log")
    exclude_nested_packages()
    link_embedded_files()
    frameworks = prebuilt_frameworks()
    if pilot_config(granularity, frameworks):
        # The file did not exist (or had no DEFAULTS) when the generator ran.
        _, _, again = run(["cabal", "buck2", "--enable-tests"], log=REPORTS / "generate.log")
        exclude_nested_packages()
        elapsed += again
    state["frameworks"] = frameworks
    if frameworks:
        print("prepare: linking executables and tests with the prebuilt packages' macOS frameworks: "
              + ", ".join(frameworks), flush=True)
    state.update({"generated_inputs": inputs, "tools": identity, "granularity": granularity,
                  "generation_seconds": round(elapsed, 3)})
    save_state(state)
    print(f"prepare: cabal buck2 regenerated the Buck2 files in {elapsed:.1f}s", flush=True)
    return elapsed


def exclude_nested_packages():
    for directory, package in PILOT_EXCLUDED_PACKAGES.items():
        root = CHECKOUT / directory
        for generated in ("BUCK", "BUCK.cabal.bzl"):
            with contextlib.suppress(FileNotFoundError):
                (root / generated).unlink()
        shutil.rmtree(root / "cabal-buck2", ignore_errors=True)
    print("prepare: removed the generated Buck2 files of nested packages "
          + ", ".join(sorted(PILOT_EXCLUDED_PACKAGES.values())) + " (outside the pilot's closure)", flush=True)


def link_embedded_files():
    """Root-level links to each TH-reading package's top-level extra-source-files entries."""
    for package in PILOT_TH_FILE_PACKAGES:
        text = (CHECKOUT / package / f"{package}.cabal").read_text()
        match = re.search(r"^extra-source-files:\s*\n((?:[ \t]+\S.*\n)+)", text, re.MULTILINE)
        entries = sorted({line.strip().split("/")[0] for line in match.group(1).splitlines() if line.strip()})
        for entry in entries:
            link = CHECKOUT / entry
            target = Path(package) / entry
            if link.is_symlink() and os.readlink(link) == str(target):
                continue
            if link.exists() or link.is_symlink():
                raise PilotError(f"cannot link {entry} at the worktree root: the path is already taken")
            link.symlink_to(target)
        print(f"prepare: linked {package}'s embedded files at the worktree root: {', '.join(entries)}", flush=True)


def require_generated(state):
    if not (CHECKOUT / "cabal-buck2" / "packages.bzl").exists():
        raise PilotError("no generated Buck2 files; run prepare first")
    if state.get("generated_inputs") != digest_files(generated_inputs()):
        raise PilotError("a .cabal file or cabal.project changed since cabal buck2 last ran; run prepare")
    if state.get("tools") != tool_identity():
        raise PilotError("the compiler or Cabal changed since cabal buck2 last ran (tool paths are fixed at "
                         "generation); run prepare")


# --------------------------------------------------------------------------
# Parity between generated targets and their .cabal stanzas


def project_flags(project_text):
    """`package <name>` → {flag: bool} from cabal.project's `flags:` fields."""
    flags, package = {}, None
    for line in project_text.splitlines():
        header = re.match(r"^package\s+(\S+)\s*$", line)
        if header:
            package = header.group(1)
            continue
        if line and not line[0].isspace():
            package = None
            continue
        field = re.match(r"^\s+flags\s*:\s*(.*)$", line)
        if field and package:
            for token in field.group(1).split():
                flags.setdefault(package, {})[token.lstrip("+-").lower()] = not token.startswith("-")
    return flags


def _stanzas(text):
    """Top-level stanzas as (header, [(indent, line)]), comments dropped."""
    stanzas, current = [], None
    for raw in text.splitlines():
        if re.match(r"^\s*--", raw) or not raw.strip():
            continue
        if not raw[0].isspace():
            if current is not None:
                stanzas.append(current)
            current = (raw.strip(), [])
            continue
        if current is not None:
            current[1].append((len(raw) - len(raw.lstrip()), raw.strip()))
    if current is not None:
        stanzas.append(current)
    return stanzas


def _fields(lines, flags, defaults):
    """Fields of a stanza body with `if flag(x)` / `else` resolved."""
    result = []
    index = 0
    while index < len(lines):
        indent, line = lines[index]
        conditional = re.match(r"^if\s+(!?)flag\(([^)]+)\)\s*$", line, re.IGNORECASE)
        if line.lower().startswith("if ") and not conditional:
            raise PilotError(f"unsupported conditional {line!r}; extend the parity parser before trusting it")
        if conditional:
            negated, name = conditional.group(1) == "!", conditional.group(2).strip().lower()
            if name not in flags and name not in defaults:
                raise PilotError(f"flag {name} has no value")
            value = flags.get(name, defaults.get(name))
            body, index = _block(lines, index + 1, indent)
            other = []
            if index < len(lines) and lines[index][0] == indent and lines[index][1].lower() == "else":
                other, index = _block(lines, index + 1, indent)
            # Cabal flattens a stanza's conditional branches after all of its
            # unconditional fields (imports included), so mark these to append.
            result += [(key, value, True) for key, value, _ in
                       _fields(body if value != negated else other, flags, defaults)]
            continue
        match = re.match(r"^([A-Za-z][A-Za-z0-9-]*)\s*:\s*(.*)$", line)
        if not match:
            raise PilotError(f"cannot parse .cabal line {line!r}")
        value = [match.group(2)] if match.group(2) else []
        index += 1
        while index < len(lines) and lines[index][0] > indent:
            value.append(lines[index][1])
            index += 1
        result.append((match.group(1).lower(), "\n".join(value), False))
    return result


def _block(lines, index, indent):
    body = []
    while index < len(lines) and lines[index][0] > indent:
        body.append(lines[index])
        index += 1
    return body, index


def parse_cabal(path, flags):
    """Components of a .cabal file as merged field mappings (Cabal's own merge rules for lists)."""
    stanzas = _stanzas(path.read_text())
    defaults = {}
    for header, body in stanzas:
        if header.lower().startswith("flag "):
            name = header.split(None, 1)[1].strip().lower()
            for key, value, _ in _fields(body, {}, {}):
                if key == "default":
                    defaults[name] = value.strip().lower() == "true"
    commons = {}
    components = {}

    def append(target, key, value):
        if key in LIST_FIELDS:
            target[key] = target.get(key, []) + (value if isinstance(value, list) else [value])
        else:
            target[key] = value.strip() if isinstance(value, str) else value

    def merged(body):
        """(unconditional, conditional) fields; Cabal appends the second after the first."""
        fields, conditional = {}, {}
        for key, value, branch in _fields(body, flags, defaults):
            if key == "import" and not branch:
                for name in [part.strip() for part in value.replace("\n", ",").split(",") if part.strip()]:
                    inherited, inherited_conditional = commons[name]
                    for inherited_key, inherited_value in inherited.items():
                        append(fields, inherited_key, inherited_value)
                    for inherited_key, inherited_value in inherited_conditional.items():
                        append(conditional, inherited_key, inherited_value)
            elif key == "import":
                raise PilotError("a conditional import is not supported by the parity parser")
            else:
                append(conditional if branch else fields, key, value)
        return fields, conditional

    def flattened(parts):
        fields, conditional = parts
        result = dict(fields)
        for key, value in conditional.items():
            append(result, key, value)
        return result

    for header, body in stanzas:
        kind, _, name = header.partition(" ")
        kind = kind.lower()
        if kind == "common":
            commons[name.strip()] = merged(body)
        elif kind in ("library", "executable", "test-suite", "benchmark"):
            components[(kind, name.strip() or None)] = flattened(merged(body))
    return components


def tokens(values):
    return [token for value in values for token in value.split()]


def comma_list(values):
    return [part.strip() for value in values for part in value.replace("\n", ",").split(",") if part.strip()]


def generated_spec(package_dir):
    text = (CHECKOUT / package_dir / "BUCK.cabal.bzl").read_text()
    match = re.search(r"^local_build_spec\s*=\s*(\{.*?^\})", text, re.MULTILINE | re.DOTALL)
    if not match:
        raise PilotError(f"no local_build_spec in {package_dir}/BUCK.cabal.bzl")
    return ast.literal_eval(match.group(1))


def expected_sources(package_dir, fields):
    directories = [part for value in fields.get("hs-source-dirs", []) for part in value.split()] or ["."]
    modules = comma_list(fields.get("other-modules", [])) + comma_list(fields.get("exposed-modules", []))
    modules = [module for value in modules for module in value.split()]
    sources = {}
    for module in modules:
        relative = module.replace(".", "/") + ".hs"
        found = [f"{d}/{relative}" if d != "." else relative for d in directories
                 if (CHECKOUT / package_dir / d / relative).exists()]
        sources[module] = found[0] if found else None
    if "main-is" in fields:
        main = fields["main-is"]
        found = [f"{d}/{main}" if d != "." else main for d in directories if (CHECKOUT / package_dir / d / main).exists()]
        sources["<main>"] = found[0] if found else None
    return sources


def parity(component):
    package_dir, cabal_name, name = component
    flags = project_flags((CHECKOUT / "cabal.project").read_text())
    package_name = re.search(r"^name\s*:\s*(\S+)", (CHECKOUT / package_dir / cabal_name).read_text(),
                             re.MULTILINE | re.IGNORECASE).group(1)
    components = parse_cabal(CHECKOUT / package_dir / cabal_name, flags.get(package_name, {}))
    fields = components.get(("test-suite", name))
    if fields is None:
        raise PilotError(f"{package_dir}/{cabal_name} declares no test-suite {name}")
    spec = generated_spec(package_dir)
    generated = [c for c in spec["components"] if c["kind"] == "test-suite" and c["name"] == name]
    if len(generated) != 1:
        raise PilotError(f"{package_dir}/BUCK.cabal.bzl has {len(generated)} targets named {name}")
    target = generated[0]
    problems = []

    def compare(label, expected, actual):
        if expected != actual:
            problems.append(f"{label}: .cabal {expected!r} != generated {actual!r}")

    compare("default-language", fields.get("default-language") or "Haskell98", target.get("language"))
    compare("extensions", tokens(fields.get("default-extensions", [])) + tokens(fields.get("other-extensions", [])),
            target.get("extensions", []))
    compare("ghc-options", tokens(fields.get("ghc-options", [])), target.get("ghc_options", []))
    compare("project ghc-options", [], spec.get("ghc_options", []))
    compare("build-depends", sorted({re.split(r"[\s<>=^:]", dep, maxsplit=1)[0]
                                     for dep in comma_list(fields.get("build-depends", []))}),
            sorted({dep["package"] for dep in target.get("deps", [])}))
    excluded = sorted(set(PILOT_EXCLUDED_PACKAGES.values()) & {dep["package"] for dep in target.get("deps", [])})
    if excluded:
        problems.append(f"depends on {excluded}, whose Buck2 files the pilot removes")
    sources = expected_sources(package_dir, fields)
    main = sources.pop("<main>", None)
    compare("main-is", main, target.get("main_is"))
    compare("modules", sources, dict(target.get("srcs", {})))
    if any(path is None for path in sources.values()):
        problems.append("a declared module has no source file: "
                        + ", ".join(module for module, path in sources.items() if path is None))
    return {
        "component": name,
        "package_dir": package_dir,
        "language": target.get("language"),
        "extensions": target.get("extensions", []),
        "ghc_options": target.get("ghc_options", []),
        "dependencies": sorted(dep["package"] for dep in target.get("deps", [])),
        "modules": len(sources),
        "problems": problems,
    }


# --------------------------------------------------------------------------
# Targets, builds, and action evidence


def labels(state):
    """The Buck2 label of each component, as `buck2 targets` reports it."""
    found = {}
    for package_dir in sorted({component[0] for component in COMPONENTS}):
        # Right after a regeneration the daemon's file watcher can still be
        # catching up with the nested BUCK files the pilot removed, and
        # `buck2 targets` then fails with a package-boundary error (exit 3).
        # It settles within seconds; retry a few times before giving up.
        for attempt in range(4):
            code, output, _ = buck2("targets", f"//{package_dir}:", capture=True, quiet=True, check=attempt == 3)
            if code == 0:
                break
            time.sleep(2)
        found[package_dir] = set(output.split())
    result = []
    for package_dir, _, name in COMPONENTS:
        candidates = [label for label in found[package_dir] if label.endswith(f"//{package_dir}:{name}")]
        if len(candidates) != 1:
            raise PilotError(f"expected one Buck2 target for {package_dir}:{name}, found {sorted(found[package_dir])[:20]}")
        result.append(candidates[0])
    return result


def what_ran():
    """Actions the last Buck2 command executed or fetched, from its event log."""
    _, output, _ = buck2("log", "what-ran", "--format", "json", capture=True, quiet=True)
    actions = []
    for line in output.splitlines():
        line = line.strip()
        if not line.startswith("{"):
            continue
        with contextlib.suppress(json.JSONDecodeError):
            actions.append(json.loads(line))
    return actions


def summarize_actions(actions):
    """Count what ran, by category, and how many commands invoked GHC or cabal.

    `buck2 log what-ran --format json` gives one object per action:
    {"reason", "identity": "<target> (<cfg>) (<category> <variant>)",
     "reproducer": {"executor": "Local"|"Cache"|…, "details": {"command": [argv…]}}}.
    """
    summary = {"actions": len(actions), "by_category": {}, "by_executor": {}, "ghc_invocations": 0,
               "cabal_invocations": 0, "commands": []}
    for action in actions:
        identity = action.get("identity", "")
        reproducer = action.get("reproducer") or {}
        executor = reproducer.get("executor", "unknown")
        categories = re.findall(r"\(([^()]*)\)", identity)
        category = categories[-1].split()[0] if categories else "unknown"
        summary["by_category"][category] = summary["by_category"].get(category, 0) + 1
        summary["by_executor"][executor] = summary["by_executor"].get(executor, 0) + 1
        details = reproducer.get("details") or {}
        command = details.get("command") or []
        if isinstance(command, str):
            command = command.split()
        names = [Path(str(part)).name for part in command]
        if any(re.match(r"^ghc(-\d|$)", name) for name in names):
            summary["ghc_invocations"] += 1
        if any(name == "cabal" or name.startswith("cabal-") and not name.startswith("cabal-buck2") for name in names):
            summary["cabal_invocations"] += 1
        summary["commands"].append({"identity": identity, "category": category, "executor": executor})
    return summary


def build(state, mode, *, log_name="build"):
    require_generated(state)
    targets = labels(state)
    _, output, elapsed = buck2("build", "-m", mode, *targets, log=REPORTS / f"{log_name}.log")
    actions = summarize_actions(what_ran())
    print(f"build: {len(targets)} components in {elapsed:.1f}s (mode {mode}); {actions['actions']} actions ran, "
          f"{actions['ghc_invocations']} invoked GHC, {actions['cabal_invocations']} invoked cabal", flush=True)
    if actions["cabal_invocations"]:
        raise PilotError("a Buck2 action invoked cabal; the pilot must compile with GHC directly")
    return {"seconds": round(elapsed, 3), "mode": mode, "targets": targets, "actions": actions}


def test(state, mode, targets=None, *, expect_pass=True, log_name="test"):
    require_generated(state)
    targets = targets or labels(state)
    code, output, elapsed = buck2("test", "-m", mode, *targets, check=False, log=REPORTS / f"{log_name}.log")
    if expect_pass and code != 0:
        raise PilotError(f"buck2 test failed (exit {code})\n{output[-6000:]}")
    return code, output, elapsed


# --------------------------------------------------------------------------
# Mutations: edit the pilot worktree only, and restore it from git


SERVICE_SPEC = SERVICE_DIR + "/domain/evidence.keiro"
SERVICE_EXPECTATIONS = SERVICE_PACKAGE_DIR + "/src/KeiroConformance/Expectations.hs"
SERVICE_FAILURE = ('FAIL  workflow/WorkspaceProofWorkflow/name expected="workspace-proof-workflow" '
                   'actual="workspace-proof-workflow-v2"')
REACTIONS_SPEC = "keiro-dsl/test/fixtures/process-reactions.keiro"
REACTIONS_OUT = "keiro-dsl/test/conformance-process-reactions"


def untracked():
    _, output, _ = run(["git", "status", "--porcelain", "--untracked-files=all", "--ignored=no"], capture=True,
                       quiet=True)
    return {line[3:] for line in output.splitlines() if line.startswith("?? ")}


@contextlib.contextmanager
def restoring(paths):
    """Restore tracked paths from git and delete files a mutation created there."""
    before = untracked()
    try:
        yield
    finally:
        run(["git", "checkout", "HEAD", "--", *paths], quiet=True)
        for relative in sorted(untracked() - before):
            if any(relative == path or relative.startswith(path.rstrip("/") + "/") for path in paths):
                (CHECKOUT / relative).unlink()
        _, status, _ = run(["git", "status", "--porcelain", "--untracked-files=no", "--", *paths],
                           capture=True, quiet=True)
        leftovers = sorted(relative for relative in untracked() - before
                           if any(relative == path or relative.startswith(path.rstrip("/") + "/") for path in paths))
        if status.strip() or leftovers:
            raise PilotError(f"restoration left changes behind:\n{status}{leftovers}")


def replace_once(relative, old, new, *, target=None):
    source = CHECKOUT / relative
    text = source.read_text()
    if text.count(old) != 1:
        raise PilotError(f"expected exactly one {old!r} in {relative}; the mutation no longer applies")
    mutated = text.replace(old, new)
    if mutated == text:
        raise PilotError(f"mutating {relative} changed nothing")
    (target or source).write_text(mutated)


def dsl_cli(mode):
    """The keiro-dsl CLI, compiled by Buck2 from the worktree under test."""
    spec = generated_spec("keiro-dsl")
    names = [c["name"] for c in spec["components"] if c["kind"] == "executable"
             and c.get("exe_name", c["name"]) == "keiro-dsl"]
    if len(names) != 1:
        raise PilotError(f"expected one keiro-dsl executable target, found {names}")
    label = f"//keiro-dsl:{names[0]}"
    _, output, _ = buck2("build", "-m", mode, label, "--show-full-output", capture=True, quiet=True)
    paths = [line.split()[1] for line in output.splitlines()
             if line.split() and line.split()[0].endswith(label.lstrip("/")) and len(line.split()) == 2]
    path = Path(paths[0]) if paths else Path("/nonexistent")
    if not path.is_file():
        raise PilotError(f"could not locate the keiro-dsl executable in {output!r}")
    return path


def regenerate_if_needed(state, granularity):
    if state.get("generated_inputs") != digest_files(generated_inputs()):
        generate(state, granularity, force=True)


def expect_red(state, mode, label, target, needles, log_name):
    code, output, _ = test(state, mode, [target], expect_pass=False, log_name=log_name)
    if code == 0:
        raise PilotError(f"{label}: the mutated component passed")
    missing = [needle for needle in needles if needle not in output]
    if missing:
        raise PilotError(f"{label}: failed without the expected diagnostic {missing!r}\n{output[-6000:]}")
    print(f"mutation: {label} failed for the expected reason", flush=True)


def mutation(state, mode, granularity, reaction_needles):
    targets = dict(zip((name for _, _, name in COMPONENTS), labels(state)))
    cli = dsl_cli(mode)
    results = {}

    service = targets["conformance"]
    test(state, mode, [service], log_name="mutation-service-baseline")
    accepted = (CHECKOUT / SERVICE_EXPECTATIONS).read_bytes()
    with restoring([SERVICE_DIR]):
        replace_once(SERVICE_SPEC, 'name "workspace-proof-workflow"', 'name "workspace-proof-workflow-v2"')
        run([cli, "scaffold", f"{SERVICE_DIR}/service.keiro-workspace", "--out", f"{SERVICE_DIR}/runtime/src"],
            log=REPORTS / "mutation-service.log")
        if (CHECKOUT / SERVICE_EXPECTATIONS).read_bytes() != accepted:
            raise PilotError("scaffold rewrote the accepted Expectations.hs")
        regenerate_if_needed(state, granularity)
        expect_red(state, mode, "service workflow-name", service, [SERVICE_FAILURE], "mutation-service")
    regenerate_if_needed(state, granularity)
    test(state, mode, [service], log_name="mutation-service-restored")
    print("mutation: service workflow-name restored baseline passes", flush=True)
    results["service-workflow-name"] = SERVICE_FAILURE

    reactions = targets["keiro-dsl-conformance-process-reactions"]
    test(state, mode, [reactions], log_name="mutation-reaction-baseline")
    mutated_spec = PILOT / "tmp" / "process-reactions-guard.keiro"
    mutated_spec.parent.mkdir(parents=True, exist_ok=True)
    with restoring([REACTIONS_OUT]):
        replace_once(REACTIONS_SPEC, "input.severity == Severity.Sev1", "input.severity != Severity.Sev1",
                     target=mutated_spec)
        run([cli, "scaffold", mutated_spec, "--out", REACTIONS_OUT], log=REPORTS / "mutation-reaction.log")
        regenerate_if_needed(state, granularity)
        expect_red(state, mode, "process reaction guard", reactions, reaction_needles, "mutation-reaction")
    regenerate_if_needed(state, granularity)
    test(state, mode, [reactions], log_name="mutation-reaction-restored")
    print("mutation: process reaction guard restored baseline passes", flush=True)
    results["process-reaction-guard"] = reaction_needles
    return results


# --------------------------------------------------------------------------
# Invalidation probes


def compiled_targets(actions):
    """Targets (by short name) whose compile or link actions ran, per action category."""
    touched = {}
    for command in actions["commands"]:
        identity = command["identity"]
        match = re.search(r"//([^ ]*?):([^ ()]+)", identity)
        if not match:
            continue
        name = match.group(2)
        category = identity.split("(")[-1].rstrip(")") if "(" in identity else identity
        touched.setdefault(name, []).append(category)
    return touched


def probe(state, mode, granularity, name, edit, paths, *, regenerate=False, expect_failure=None,
          operation="build", only=None):
    # Resolve the labels before the edit: a probe that deletes a declared
    # source makes the package itself fail to load.
    targets = [label for label in labels(state) if only is None or label.endswith(":" + only)]
    with restoring(paths):
        edit()
        if regenerate:
            stale = None
            try:
                require_generated(state)
            except PilotError as error:
                stale = str(error)
            if stale is None:
                raise PilotError(f"{name}: the runner did not notice that a .cabal file changed")
            generate(state, granularity, force=True)
        code, output, elapsed = buck2(operation, "-m", mode, *targets, check=False, log=REPORTS / f"probe-{name}.log")
        actions = summarize_actions(what_ran())
    if regenerate:
        generate(state, granularity, force=True)
    # Rebuild the restored tree, unmeasured, so the next probe's action count
    # holds only what its own edit invalidated.
    buck2("build", "-m", mode, *labels(state), log=REPORTS / f"probe-{name}-settle.log")
    if expect_failure is not None:
        if code == 0:
            raise PilotError(f"{name}: the build succeeded although {expect_failure}")
        errors = [line.strip() for line in output.splitlines()
                  if ("error" in line and ".hs:" in line) or "does not exist" in line or "Fail:" in line
                  or "Source file" in line]
        print(f"invalidation: {name}: failed as required: {errors[0][:200] if errors else ''}", flush=True)
        return {"probe": name, "exit_code": code, "error": errors[:3] or output[-2000:]}
    if code != 0:
        raise PilotError(f"{name}: the build failed\n{output[-4000:]}")
    touched = compiled_targets(actions)
    print(f"invalidation: {name}: {actions['actions']} actions in {elapsed:.1f}s; rebuilt {sorted(touched)}", flush=True)
    return {"probe": name, "seconds": round(elapsed, 3), "actions": actions["actions"], "rebuilt": touched}


def append_line(relative, line):
    def edit():
        path = CHECKOUT / relative
        path.write_text(path.read_text() + line)
    return edit


def invalidation(state, mode, granularity):
    results = []
    build(state, mode, log_name="invalidation-warm")
    unchanged = summarize_actions(what_ran())
    code, _, _ = buck2("build", "-m", mode, *labels(state), log=REPORTS / "invalidation-unchanged.log", check=False)
    unchanged = summarize_actions(what_ran())
    results.append({"probe": "unchanged", "actions": unchanged["actions"],
                    "rebuilt": compiled_targets(unchanged)})
    print(f"invalidation: unchanged rebuild ran {unchanged['actions']} actions", flush=True)
    if unchanged["actions"]:
        raise PilotError("an unchanged rebuild ran actions: " + json.dumps(unchanged["commands"][:10]))

    generated = "keiro-dsl/test/conformance/Generated/HospitalCapacity/Reservation/Domain.hs"
    results.append(probe(state, mode, granularity, "generated-source",
                         append_line(generated, "\npilotProbeGenerated :: Int\npilotProbeGenerated = 1\n"),
                         [generated]))
    holes = "keiro-dsl/test/conformance/HospitalCapacity/Reservation/Holes.hs"
    results.append(probe(state, mode, granularity, "hand-owned-hole",
                         append_line(holes, "\n-- pilot invalidation probe\n"), [holes]))
    # The generated-output -Werror gate must hold under Buck2 too: an unused
    # binding in a hole module with an export list is an error, not a warning.
    results.append(probe(state, mode, granularity, "warning-gate",
                         append_line(holes, "\npilotProbeHole :: Int\npilotProbeHole = 2\n"), [holes],
                         expect_failure="-Werror should reject an unused top-level binding"))
    results.append(probe(state, mode, granularity, "expectations",
                         append_line(SERVICE_EXPECTATIONS, "\n-- pilot invalidation probe\n"),
                         [SERVICE_EXPECTATIONS]))
    runtime = "keiro/src/Keiro/Prelude.hs" if (CHECKOUT / "keiro/src/Keiro/Prelude.hs").exists() else None
    if runtime is None:
        runtime = sorted(str(path.relative_to(CHECKOUT)) for path in (CHECKOUT / "keiro" / "src").rglob("*.hs"))[0]
    results.append(probe(state, mode, granularity, "runtime-library",
                         append_line(runtime, "\n-- pilot invalidation probe\n"), [runtime]))

    def banner():
        path = CHECKOUT / generated
        text = path.read_text()
        new = re.sub(r"(-- @generated by keiro-dsl )(\d+(?:\.\d+)*)", lambda m: m.group(1) + "99.0.0.0", text, count=1)
        if new == text:
            raise PilotError(f"no version banner in {generated}")
        path.write_text(new)
    results.append(probe(state, mode, granularity, "banner-only", banner, [generated]))

    def flag():
        replace_once("keiro-dsl/keiro-dsl.cabal",
                     "test-suite keiro-dsl-conformance\n  import: warnings, generated-output\n",
                     "test-suite keiro-dsl-conformance\n  import: warnings, generated-output\n"
                     "  ghc-options: -fno-warn-unused-top-binds\n")
    results.append(probe(state, mode, granularity, "cabal-ghc-options", flag, ["keiro-dsl/keiro-dsl.cabal"],
                         regenerate=True))

    def missing_dependency():
        path = CHECKOUT / "keiro-dsl/keiro-dsl.cabal"
        text = path.read_text()
        start = text.index("\ntest-suite keiro-dsl-conformance\n")
        end = text.index("\ntest-suite ", start + 1)
        stanza = text[start:end]
        trimmed = stanza.replace("    keiki >=0.9 && <0.10,\n", "", 1)
        if trimmed == stanza:
            raise PilotError("keiro-dsl-conformance does not list keiki")
        path.write_text(text[:start] + trimmed + text[end:])
    results.append(probe(state, mode, granularity, "missing-dependency", missing_dependency,
                         ["keiro-dsl/keiro-dsl.cabal"], regenerate=True,
                         expect_failure="the component imports keiki without depending on it"))

    fixture = "keiro-dsl/test/golden-payloads/structural-conformance/ArtifactCatalog/ArtifactRecorded.v1.json"

    def missing_fixture():
        (CHECKOUT / fixture).unlink()
    results.append(probe(state, mode, granularity, "missing-fixture", missing_fixture, [fixture],
                         operation="test", only="keiro-dsl-conformance-aggregates-language6",
                         expect_failure="the Language 6 structural proof lost its current event fixture"))

    def missing_source():
        (CHECKOUT / holes).unlink()
    results.append(probe(state, mode, granularity, "missing-source", missing_source, [holes],
                         expect_failure="a declared module's source is missing"))
    return results


# --------------------------------------------------------------------------
# Matched Cabal/Buck2 comparison (milestone 7)
#
# Both backends build and test the same five components from the same pilot
# worktree. Cabal uses its default -O1 and its own build directory outside the
# worktree (so Buck2's file watcher never sees it); Buck2 uses -m opt. Each
# stage is one command so that measure-conformance.py times it on its own:
#
#   prepare  cold: remove the backend's local build products; edit cases:
#            apply the case's edit to the worktree
#   build    build the five components
#   test     run all five test binaries (never reused)
#   restore  restore the worktree from git and rebuild it, unmeasured


CABAL_BUILD = PILOT / "cabal-build"
CABAL_TARGETS = (
    "keiro-dsl:test:keiro-dsl-conformance",
    "keiro-dsl:test:keiro-dsl-conformance-structural-nominals",
    "keiro-dsl:test:keiro-dsl-conformance-aggregates-language6",
    "keiro-dsl:test:keiro-dsl-conformance-process-reactions",
    "keiro-workspace-proof-conformance:test:conformance",
)
COMPARE_FIXTURE = "keiro-dsl/test/conformance/Generated/HospitalCapacity/Reservation/Domain.hs"
COMPARE_RUNTIME = "keiro/src/Keiro/Command.hs"
COMPARE_COMPONENT_DIRS = ("keiro-dsl/test/conformance", "keiro-dsl/test/conformance-structural-nominals",
                          "keiro-dsl/test/conformance-aggregates-language6", "keiro-dsl/test/conformance-process-reactions",
                          SERVICE_DIR + "/runtime")
BANNER = re.compile(r"^(-- @generated by keiro-dsl )(\d+(?:\.\d+)+)", re.MULTILINE)
COMPARE_LOG = REPORTS / "compare.jsonl"


def provenance_files():
    """Every file a release restamp rewrites: those whose banner names a keiro-dsl version.

    That includes generated .cabal files and ledgers, so for Buck2 the case
    also pays for regenerating its build files.
    """
    _, output, _ = run(["git", "grep", "-l", "@generated by keiro-dsl", "--", *COMPARE_COMPONENT_DIRS],
                       capture=True, quiet=True)
    return [relative for relative in output.split() if BANNER.search((CHECKOUT / relative).read_text())]


def case_paths(case):
    return {"fixture": [COMPARE_FIXTURE], "runtime": [COMPARE_RUNTIME],
            "provenance": provenance_files()}.get(case, [])


def apply_case(case):
    if case == "fixture":
        append_line(COMPARE_FIXTURE, "\npilotTimingFixture :: Int\npilotTimingFixture = 1\n")()
    elif case == "runtime":
        append_line(COMPARE_RUNTIME, "\n-- pilot timing probe\n")()
    elif case == "provenance":
        files = provenance_files()
        for relative in files:
            path = CHECKOUT / relative
            text = path.read_text()
            restamped, count = BANNER.subn(lambda m: m.group(1) + m.group(2) + ".1", text, count=1)
            if count != 1:
                raise PilotError(f"no keiro-dsl version banner in {relative}")
            path.write_text(restamped)
        return len(files)
    return 1


def cabal(*arguments, log):
    return run(["cabal", *arguments, "--builddir", CABAL_BUILD, *CABAL_TARGETS], check=False, log=log)


def compare(state, mode, backend, case, stage):
    log = REPORTS / "compare" / f"{backend}-{case}-{stage}.log"
    log.parent.mkdir(parents=True, exist_ok=True)
    record = {"backend": backend, "case": case, "stage": stage, "mode": mode if backend != "cabal" else "-O1"}
    if backend.startswith("buck2"):
        granularity = backend.split("-", 1)[1]
        if state.get("granularity") != granularity:
            raise PilotError(f"{backend} needs prepare --granularity {granularity}")

    def regenerate_when_stale():
        # A case that edits a .cabal file (the provenance restamp does) pays
        # for `cabal buck2` inside its own build or restore time.
        try:
            require_generated(state)
            return 0.0
        except PilotError:
            seconds = generate(state, granularity, force=True)
            record["generation_seconds"] = round(seconds, 3)
            return seconds

    if stage == "prepare":
        if case == "cold":
            if backend == "cabal":
                shutil.rmtree(CABAL_BUILD, ignore_errors=True)
            else:
                buck2("clean", log=log)
            record["edited_files"] = 0
        else:
            record["edited_files"] = apply_case(case)
        code, elapsed = 0, 0.0
    elif stage == "build":
        if backend == "cabal":
            code, output, elapsed = cabal("build", log=log)
            record["compiled_modules"] = len(COMPILE_LINE.findall(output))
        else:
            generation = regenerate_when_stale()
            code, output, elapsed = buck2("build", "-m", mode, *labels(state), check=False, log=log)
            elapsed += generation
            actions = summarize_actions(what_ran())
            if actions["cabal_invocations"]:
                raise PilotError("a Buck2 action invoked cabal")
            record.update(actions=actions["actions"], ghc_invocations=actions["ghc_invocations"],
                          by_category=actions["by_category"])
    elif stage == "test":
        if backend == "cabal":
            code, output, elapsed = cabal("test", log=log)
        else:
            require_generated(state)
            code, output, elapsed = buck2("test", "-m", mode, *labels(state), check=False, log=log)
    elif stage == "restore":
        paths = case_paths(case)
        if paths:
            run(["git", "checkout", "HEAD", "--", *paths], quiet=True)
        if backend == "cabal":
            code, _, elapsed = cabal("build", log=log)
        else:
            generation = regenerate_when_stale()
            code, _, elapsed = buck2("build", "-m", mode, *labels(state), check=False, log=log)
            elapsed += generation
        _, status, _ = run(["git", "status", "--porcelain", "--untracked-files=no"], capture=True, quiet=True)
        if status.strip():
            raise PilotError(f"the worktree still differs from its commit after restore:\n{status}")
    else:
        raise PilotError(f"unknown stage {stage}")
    record.update(exit_code=code, seconds=round(elapsed, 3))
    with COMPARE_LOG.open("a") as handle:
        handle.write(json.dumps(record, sort_keys=True) + "\n")
    detail = {key: record[key] for key in ("compiled_modules", "actions", "edited_files") if key in record}
    print(f"compare: {backend} {case} {stage}: exit {code} in {elapsed:.1f}s {detail}", flush=True)
    if code != 0:
        raise PilotError(f"{backend} {case} {stage} failed; log {log.relative_to(ROOT)}")


# --------------------------------------------------------------------------
# Entry point

# The semantic evidence a reaction guard mutation must produce, observed under
# Cabal for the same mutation (see the plan's Surprises & Discoveries).
REACTION_GUARD_FAILURE = ["process reaction conformance failed: guarded Sev1 arm"]


def dependency_mode():
    return "--source-deps" if "source-deps" in load_state().get("generator_flags", []) else \
        "prebuilt by Cabal into its store (local-only paths)"


def write_report(name, payload):
    REPORTS.mkdir(parents=True, exist_ok=True)
    path = REPORTS / f"{name}.json"
    path.write_text(json.dumps(payload, indent=2, sort_keys=True) + "\n")
    print(f"{name}: report {path.relative_to(ROOT)}", flush=True)


def prepare(commit, granularity):
    if not (BIN / "buck2").exists() or not (BIN / "cabal-buck2").exists():
        raise PilotError("pilot tools missing; run python3 tools/buck2-conformance/bootstrap.py")
    sha, state = ensure_worktree(commit)
    generation = generate(state, granularity)
    checks = [parity(component) for component in COMPONENTS]
    spec = pins()
    rules = (CHECKOUT / "buck2" / "version.bzl").read_text()
    rules_version = re.search(r'CABAL_BUCK2_VERSION\s*=\s*"([^"]+)"', rules).group(1)
    print(f"prepare: compiler ghc {tool_identity()['ghc']} ({tool_identity()['ghc_executable']})")
    print(f"prepare: worktree {CHECKOUT.relative_to(ROOT)} at {sha}")
    print(f"prepare: buck2 {spec['buck2']['release']} ({spec['buck2']['commit'][:12]}); cabal-buck2 "
          f"{spec['cabal_buck2']['version']} ({spec['cabal_buck2']['commit'][:12]}); rules {rules_version} "
          f"({spec['rule_fork']['commit'][:12]})")
    print(f"prepare: dependencies {dependency_mode()}; compilation granularity: {granularity}; "
          f"concurrency -j {JOBS}; test results never reused (buck2 test reruns every binary)")
    failed = False
    for check in checks:
        status = "parity ok" if not check["problems"] else "PARITY FAILED"
        print(f"prepare: {check['package_dir']}:{check['component']}: {status} ({check['modules']} modules, "
              f"{check['language']}, {len(check['extensions'])} extensions, ghc-options {' '.join(check['ghc_options'])})")
        for problem in check["problems"]:
            print(f"    {problem}")
        failed = failed or bool(check["problems"])
    if rules_version != spec["rule_fork"]["cabal_buck2_version"]:
        raise PilotError(f"buck2/version.bzl says {rules_version}, pinned {spec['rule_fork']['cabal_buck2_version']}")
    write_report("prepare", {"commit": sha, "granularity": granularity, "generation_seconds": generation,
                             "parity": checks, "pins": spec, "tools": tool_identity()})
    if failed:
        raise PilotError("a generated target disagrees with its .cabal stanza")
    return state


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("operation", choices=("prepare", "build", "test", "mutation", "invalidation-check", "compare"))
    parser.add_argument("--backend", choices=("cabal", "buck2-component", "buck2-module"),
                        help="compare: the backend to time")
    parser.add_argument("--case", choices=("cold", "warm", "fixture", "runtime", "provenance"),
                        help="compare: the scenario")
    parser.add_argument("--stage", choices=("prepare", "build", "test", "restore"), help="compare: the step")
    parser.add_argument("--mode", default="opt", help="Buck2 build mode (-m); opt matches Cabal's -O1")
    parser.add_argument("--granularity", choices=("component", "module"), default="component")
    parser.add_argument("--commit", default="HEAD")
    args = parser.parse_args(argv)
    if not os.environ.get("IN_NIX_SHELL"):
        parser.error("run inside nix develop")
    try:
        if args.operation == "prepare":
            prepare(args.commit, args.granularity)
            return 0
        state = load_state()
        if args.operation == "compare":
            if not (args.backend and args.case and args.stage):
                parser.error("compare needs --backend, --case and --stage")
            compare(state, args.mode, args.backend, args.case, args.stage)
            return 0
        if state.get("granularity", "component") != args.granularity:
            raise PilotError(f"the worktree was generated for {state.get('granularity')} granularity; "
                             f"run prepare --granularity {args.granularity}")
        if args.operation == "build":
            write_report(f"build-{args.mode}-{args.granularity}", build(state, args.mode))
        elif args.operation == "test":
            code, output, elapsed = test(state, args.mode)
            summary = [line for line in output.splitlines() if re.match(r"^(Tests finished|Pass|Fail|Fatal|Skip)", line.strip())]
            print("\n".join(summary))
            write_report(f"test-{args.mode}-{args.granularity}", {"seconds": round(elapsed, 3), "summary": summary})
        elif args.operation == "mutation":
            if not REACTION_GUARD_FAILURE:
                raise PilotError("REACTION_GUARD_FAILURE is not recorded yet")
            write_report(f"mutation-{args.mode}-{args.granularity}",
                         mutation(state, args.mode, args.granularity, REACTION_GUARD_FAILURE))
        else:
            write_report(f"invalidation-{args.mode}-{args.granularity}",
                         invalidation(state, args.mode, args.granularity))
    except PilotError as error:
        print(f"buck2 pilot: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
