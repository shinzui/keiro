#!/usr/bin/env python3
"""Persistent, locked build areas for repository conformance proofs.

Proof scripts that used to compile into a throw-away temporary directory keep
their build state here instead, under dist-conformance/<namespace>/<key>/. The
key names the build configuration (compiler identity, platform, and any
variant such as a Cabal flag), never a commit or source content, so ordinary
edits reuse one build area and Cabal decides what to recompile.

A namespace/key pair is guarded by an operating-system lock (fcntl.flock) held
by this process for as long as its child command runs; the kernel releases it
if the process dies, so an interrupted run never leaves a stale lock. This lock
is unrelated to the release workspace lock that `just verify` holds in the git
directory, and this helper never takes that one.

Commands:

  exec   --namespace N [--set k=v ...] [--no-wait] -- COMMAND...
         Lock the build area and run COMMAND with KEIRO_CONFORMANCE_WORKSPACE
         (the build area) and KEIRO_CONFORMANCE_LOGS (a fresh run-specific log
         directory) in its environment. Exits with the child's status.
  key    --namespace N [--set k=v ...]   print the configuration directory
  clear  --namespace N [--key K]         delete one owned namespace or area

See docs/plans/305-reuse-dsl-conformance-builds-and-pilot-buck2.md.
"""

from __future__ import annotations

import argparse
import contextlib
import dataclasses
import datetime as dt
import fcntl
import hashlib
import json
import os
from pathlib import Path
import platform
import re
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
DEFAULT_ROOT = ROOT / "dist-conformance"
KEPT_LOG_RUNS = 10
NAME = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._-]*$")


class WorkspaceBusy(RuntimeError):
    pass


class ContainmentError(RuntimeError):
    pass


@dataclasses.dataclass(frozen=True)
class SyncReport:
    copied: tuple[str, ...]
    unchanged: tuple[str, ...]
    removed: tuple[str, ...]

    def summary(self):
        return f"{len(self.copied)} copied, {len(self.unchanged)} unchanged, {len(self.removed)} removed"


@dataclasses.dataclass(frozen=True)
class Workspace:
    path: Path
    key: str
    logs: Path

    @property
    def build(self):
        return self.path / "build"


def configuration_key(metadata):
    """A readable, stable name for one build configuration.

    The metadata describes tool, platform, and variant identity only. Callers
    must not include commits or source digests: edits reuse the same area.
    """
    if not isinstance(metadata, dict) or not metadata:
        raise ValueError("configuration metadata must be a non-empty mapping")
    canonical = json.dumps(metadata, sort_keys=True, separators=(",", ":"))
    digest = hashlib.sha256(canonical.encode()).hexdigest()[:16]
    prefix = "-".join(
        str(metadata[field]) for field in ("compiler", "compiler_version", "system") if field in metadata
    )
    prefix = re.sub(r"[^A-Za-z0-9._-]+", "-", prefix).strip("-.")
    return f"{prefix}-{digest}" if prefix else digest


def contained(root, path):
    """Resolve path and refuse anything outside the resolved dist-conformance root."""
    resolved_root = Path(root).resolve()
    if resolved_root.name != "dist-conformance":
        raise ContainmentError(f"refusing a workspace root not named dist-conformance: {resolved_root}")
    resolved = Path(path).resolve()
    if resolved == resolved_root or resolved_root not in resolved.parents:
        raise ContainmentError(f"refusing path outside {resolved_root}: {resolved}")
    return resolved


def _checked_name(kind, value):
    if not NAME.match(value):
        raise ValueError(f"invalid {kind} {value!r}")
    return value


@contextlib.contextmanager
def locked_workspace(root, namespace, metadata, *, wait=True, announce=print):
    """Hold the lock for one configuration's build area while the body runs."""
    _checked_name("namespace", namespace)
    key = configuration_key(metadata)
    area = contained(root, Path(root) / namespace / key)
    area.parent.mkdir(parents=True, exist_ok=True)
    lock_path = area.parent / f"{key}.lock"
    with lock_path.open("a+") as handle:
        try:
            fcntl.flock(handle, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            holder = lock_path.read_text().strip() or "another process"
            if not wait:
                raise WorkspaceBusy(
                    f"{namespace}/{key} is in use by {holder}; wait for it to finish (the lock is released "
                    f"automatically when that process exits), or retry without --no-wait to queue behind it"
                ) from None
            announce(f"conformance-workspace: waiting for {namespace}/{key}, held by {holder}")
            fcntl.flock(handle, fcntl.LOCK_EX)
        try:
            handle.seek(0)
            handle.truncate()
            handle.write(f"pid {os.getpid()}\n")
            handle.flush()
            area.mkdir(parents=True, exist_ok=True)
            (area / "configuration.json").write_text(json.dumps(metadata, indent=2, sort_keys=True) + "\n")
            logs = _new_log_directory(area / "logs")
            yield Workspace(path=area, key=key, logs=logs)
        finally:
            handle.seek(0)
            handle.truncate()
            handle.flush()
            fcntl.flock(handle, fcntl.LOCK_UN)


def _new_log_directory(parent):
    parent.mkdir(parents=True, exist_ok=True)
    stamp = dt.datetime.now(dt.timezone.utc).strftime("%Y%m%dT%H%M%S%fZ")
    logs = parent / f"{stamp}-{os.getpid()}"
    logs.mkdir()
    runs = sorted((entry for entry in parent.iterdir() if entry.is_dir()), key=lambda entry: entry.name)
    for stale in runs[:-KEPT_LOG_RUNS]:
        shutil.rmtree(stale, ignore_errors=True)
    return logs


def _source_files(source):
    files = []
    for directory, subdirectories, names in os.walk(source):
        subdirectories.sort()
        for name in sorted(names):
            path = Path(directory) / name
            if path.is_file() and not path.is_symlink():
                files.append(path.relative_to(source).as_posix())
    return files


def sync_owned_tree(source, destination, manifest):
    """Make destination's owned files byte-identical to source.

    Equal files are not touched, so their timestamps (and Cabal's view of them)
    survive. Files that differ are rewritten. Files recorded in the manifest by
    an earlier sync but no longer present in source are removed. Files the
    manifest never recorded, such as build output or scaffold additions, are
    left alone. The manifest is rewritten last; an interrupted sync is repaired
    by the next one because it compares bytes rather than trusting the manifest.
    """
    source = Path(source)
    destination = Path(destination)
    manifest = Path(manifest)
    if not source.is_dir():
        raise FileNotFoundError(f"fixture source {source} is not a directory")
    owned_before = []
    if manifest.exists():
        owned_before = json.loads(manifest.read_text())["files"]
    current = _source_files(source)
    copied, unchanged, removed = [], [], []
    for relative in current:
        origin = source / relative
        target = destination / relative
        data = origin.read_bytes()
        if target.is_file() and not target.is_symlink() and target.read_bytes() == data:
            unchanged.append(relative)
            continue
        target.parent.mkdir(parents=True, exist_ok=True)
        if target.is_symlink() or target.exists():
            target.unlink()
        temporary = target.with_name(target.name + ".sync-tmp")
        temporary.write_bytes(data)
        temporary.replace(target)
        copied.append(relative)
    keep = set(current)
    destination_root = destination.resolve()
    for relative in owned_before:
        if relative in keep:
            continue
        target = destination / relative
        if destination_root not in target.resolve().parents:
            raise ContainmentError(f"manifest entry escapes the destination: {relative}")
        if target.is_file() or target.is_symlink():
            target.unlink()
            removed.append(relative)
    manifest.parent.mkdir(parents=True, exist_ok=True)
    temporary = manifest.with_name(manifest.name + ".tmp")
    temporary.write_text(json.dumps({"schema": 1, "source": str(source), "files": current}, indent=2) + "\n")
    temporary.replace(manifest)
    return SyncReport(tuple(copied), tuple(unchanged), tuple(removed))


def clear(root, namespace, key=None):
    _checked_name("namespace", namespace)
    target = Path(root) / namespace
    if key is not None:
        target = target / _checked_name("key", key)
    target = contained(root, target)
    if target.exists():
        shutil.rmtree(target)
        return True
    return False


def tool_metadata(extra=()):
    """Compiler and platform identity for the shell this helper runs in."""
    ghc = shutil.which("ghc")
    if ghc is None:
        raise RuntimeError("ghc is not on PATH; run inside nix develop")
    version = subprocess.check_output([ghc, "--numeric-version"], text=True).strip()
    metadata = {
        "compiler": "ghc",
        "compiler_version": version,
        # The resolved executable path changes whenever the Nix shell's GHC
        # changes, even at the same version number.
        "compiler_executable": os.path.realpath(ghc),
        "system": f"{platform.machine()}-{platform.system().lower()}",
    }
    for item in extra:
        name, separator, value = item.partition("=")
        if not separator or not NAME.match(name):
            raise ValueError(f"--set expects name=value, got {item!r}")
        metadata[name] = value
    return metadata


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("command", choices=("exec", "key", "clear"))
    parser.add_argument("--root", type=Path, default=DEFAULT_ROOT)
    parser.add_argument("--namespace", required=True)
    parser.add_argument("--set", action="append", default=[], metavar="NAME=VALUE",
                        help="configuration variant recorded in the key")
    parser.add_argument("--key", help="clear: one configuration directory instead of the whole namespace")
    parser.add_argument("--no-wait", action="store_true", help="exec: fail instead of waiting for the lock")
    args, remaining = parser.parse_known_args(argv)
    try:
        if args.command == "clear":
            if remaining:
                parser.error("clear takes no command")
            print("cleared" if clear(args.root, args.namespace, args.key) else "nothing to clear")
            return 0
        metadata = tool_metadata(args.set)
        if args.command == "key":
            print(contained(args.root, args.root / args.namespace / configuration_key(metadata)))
            return 0
        command = remaining[1:] if remaining[:1] == ["--"] else remaining
        if not command:
            parser.error("exec requires a command after --")
        with locked_workspace(args.root, args.namespace, metadata, wait=not args.no_wait,
                              announce=lambda message: print(message, file=sys.stderr, flush=True)) as workspace:
            environment = dict(os.environ)
            environment["KEIRO_CONFORMANCE_WORKSPACE"] = str(workspace.path)
            environment["KEIRO_CONFORMANCE_LOGS"] = str(workspace.logs)
            try:
                return subprocess.run(command, env=environment).returncode
            except KeyboardInterrupt:
                return 130
    except (WorkspaceBusy, ContainmentError, ValueError, RuntimeError, OSError) as error:
        print(f"conformance-workspace: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
