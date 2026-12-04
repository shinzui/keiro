#!/usr/bin/env python3
"""Install the pinned Buck2 and cabal-buck2 executables for the conformance pilot.

Everything goes under dist-conformance/buck2-pilot/: downloads/ holds the
checksum-verified release artifacts, bin/ the two executables, and src/ the
unpacked cabal-buck2 source distribution. The pins live beside this script in
dependencies.json. Re-running is cheap: an executable whose recorded pin still
matches is kept. Buck2 is an optional pilot tool, never a release prerequisite.

Run from the repository root inside `nix develop`, so cabal-buck2 is compiled by
the shell's GHC:

    python3 tools/buck2-conformance/bootstrap.py

See docs/plans/305-reuse-dsl-conformance-builds-and-pilot-buck2.md.
"""

from __future__ import annotations

import hashlib
import json
import os
from pathlib import Path
import platform
import shutil
import subprocess
import sys
import tarfile
import urllib.request

ROOT = Path(__file__).resolve().parents[2]
PINS = Path(__file__).resolve().with_name("dependencies.json")
PILOT = ROOT / "dist-conformance" / "buck2-pilot"
BIN = PILOT / "bin"
DOWNLOADS = PILOT / "downloads"
SOURCES = PILOT / "src"


class BootstrapError(RuntimeError):
    pass


def pins():
    return json.loads(PINS.read_text())


def platform_key():
    machine = platform.machine().lower()
    machine = {"arm64": "aarch64", "amd64": "x86_64"}.get(machine, machine)
    return f"{machine}-{platform.system().lower()}"


def sha256(path):
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for block in iter(lambda: handle.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest()


def download(url, target, expected):
    if target.exists() and sha256(target) == expected:
        return target
    target.parent.mkdir(parents=True, exist_ok=True)
    partial = target.with_name(target.name + ".partial")
    print(f"bootstrap: downloading {url}", flush=True)
    with urllib.request.urlopen(url, timeout=300) as response, partial.open("wb") as handle:
        shutil.copyfileobj(response, handle)
    actual = sha256(partial)
    if actual != expected:
        partial.unlink()
        raise BootstrapError(f"checksum mismatch for {url}: expected {expected}, got {actual}")
    partial.replace(target)
    return target


def marker(name):
    return BIN / f".{name}.pin.json"


def current(name, pin):
    path = marker(name)
    return (BIN / name).exists() and path.exists() and json.loads(path.read_text()) == pin


def record(name, pin):
    marker(name).write_text(json.dumps(pin, indent=2, sort_keys=True) + "\n")


def install_buck2(spec):
    key = platform_key()
    asset = spec["assets"].get(key)
    if asset is None:
        raise BootstrapError(
            f"no pinned Buck2 binary for platform {key}; supported: {', '.join(sorted(spec['assets']))}. "
            "Add a checksum-verified asset for this platform to tools/buck2-conformance/dependencies.json.")
    pin = {"release": spec["release"], "commit": spec["commit"], **asset}
    if current("buck2", pin):
        return
    archive = download(spec["url"].format(release=spec["release"], asset=asset["asset"]),
                       DOWNLOADS / f"{spec['release']}-{asset['asset']}", asset["sha256"])
    try:
        from compression import zstd  # Python 3.14 standard library
    except ImportError as error:
        raise BootstrapError("decompressing Buck2 needs Python 3.14's compression.zstd; run inside nix develop") from error
    BIN.mkdir(parents=True, exist_ok=True)
    temporary = BIN / "buck2.partial"
    with zstd.open(archive, "rb") as source, temporary.open("wb") as target:
        shutil.copyfileobj(source, target)
    temporary.chmod(0o755)
    temporary.replace(BIN / "buck2")
    record("buck2", pin)


def install_cabal_buck2(spec, jobs):
    pin = {"version": spec["version"], "commit": spec["commit"], "sdist_sha256": spec["sdist_sha256"],
           "ghc": subprocess.check_output(["ghc", "--numeric-version"], text=True).strip(),
           "ghc_executable": os.path.realpath(shutil.which("ghc") or "ghc")}
    if current("cabal-buck2", pin):
        return
    archive = download(spec["sdist_url"], DOWNLOADS / Path(spec["sdist_url"]).name, spec["sdist_sha256"])
    source = SOURCES / f"cabal-buck2-{spec['version']}"
    if source.exists():
        shutil.rmtree(source)
    SOURCES.mkdir(parents=True, exist_ok=True)
    with tarfile.open(archive) as tar:
        tar.extractall(SOURCES, filter="data")
    # Without its own project file, cabal would find the repository's
    # cabal.project above dist-conformance and build Keiro instead.
    (source / "cabal.project").write_text("packages: .\n")
    BIN.mkdir(parents=True, exist_ok=True)
    print(f"bootstrap: building cabal-buck2 {spec['version']} with ghc {pin['ghc']}", flush=True)
    subprocess.run(["cabal", "install", "exe:cabal-buck2", f"--installdir={BIN}", "--install-method=copy",
                    "--overwrite-policy=always", f"--jobs={jobs}"], cwd=source, check=True)
    record("cabal-buck2", pin)


def main():
    if not os.environ.get("IN_NIX_SHELL"):
        print("bootstrap: run inside nix develop so cabal-buck2 is built by the project's GHC", file=sys.stderr)
        return 2
    jobs = os.environ.get("BUCK2_PILOT_BOOTSTRAP_JOBS", "$ncpus")
    spec = pins()
    try:
        install_buck2(spec["buck2"])
        install_cabal_buck2(spec["cabal_buck2"], jobs)
    except (BootstrapError, OSError, subprocess.CalledProcessError) as error:
        print(f"bootstrap: {error}", file=sys.stderr)
        return 1
    version = subprocess.run([str(BIN / "buck2"), "--version"], capture_output=True, text=True).stdout.strip()
    print(f"bootstrap: buck2 {version} ({spec['buck2']['release']}); cabal-buck2 {spec['cabal_buck2']['version']} "
          f"({spec['cabal_buck2']['commit'][:12]}) in {BIN.relative_to(ROOT)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
