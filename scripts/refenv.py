#!/usr/bin/env python3
"""Shared environment resolution for the zopfli-replicant suites.

Every script in this directory locates its moving parts through this
module, so the suites work identically in two layouts:

  * the standalone package: `zig build` puts zzopfli/zkatajainen into
    `<package>/zig-out/bin`, and the official reference CLIs are built
    into `<package>/binaries` by `binaries/build-references.sh`;
  * the enclosing zlib-fingerprint repository (this package is a path
    dependency there): the root `zig build` installs the package tools
    into the repository's `zig-out/bin`, and the reference CLIs live in
    the repository's `binaries/` (built by its `build-binaries.sh`,
    which delegates to this package's `build-references.sh`).

Resolution order (both cases): `$ZOPFLI_REF_BINARIES` if set, then the
enclosing repository's locations, then the package-local ones. Absent
references produce an actionable error instead of a crash.
"""
import os
import pathlib

PKG = pathlib.Path(__file__).resolve().parent.parent
_PARENT = PKG.parent
# The parent directory is the zlib-fingerprint repository only when it
# looks like it (own build.zig.zon + a binaries directory); otherwise the
# package was extracted standalone and there is no repository fallback.
REPO = _PARENT if (_PARENT / "build.zig.zon").is_file() and (
    _PARENT / "binaries").is_dir() else None

RESULTS = PKG / "results"
VERSIONS = ("1.0.0", "1.0.1", "1.0.2", "1.0.3")


def bases():
    return [REPO, PKG] if REPO else [PKG]


def find_tool(name):
    """Path of a built tool (zzopfli, zkatajainen, ...), or None.

    The repository's zig-out wins in-repo (its `zig build` compiles the
    package tools as dependency artifacts); a standalone package falls
    back to its own zig-out.
    """
    for base in bases():
        path = base / "zig-out" / "bin" / name
        if path.is_file():
            return path
    return None


def tool(name):
    path = find_tool(name)
    if path is None:
        where = f"`zig build` in {PKG}"
        if REPO:
            where += f" (or the repository {REPO})"
        raise SystemExit(f"{name} not built: run {where}")
    return path


def ref_dirs():
    env = os.environ.get("ZOPFLI_REF_BINARIES")
    if env:
        return [pathlib.Path(env)]
    dirs = []
    for base in bases():
        d = base / "binaries"
        if any(d.glob("zopfli-1.0.*")):
            dirs.append(d)
    return dirs


def reference(version):
    """Path of the official zopfli-<version> reference CLI, or None.

    Checked forms, in order: `$ZOPFLI_REFS/built-<ver>/zopfli-<ver>`
    (historical delivery layout), `<binaries>/zopfli-<ver>`
    (binaries/build-references.sh) and `<outputs>/zopfli-references/
    built-<ver>/zopfli-<ver>` (the on-demand build of
    zopfli_matrix_ext.py).
    """
    candidates = []
    legacy = os.environ.get("ZOPFLI_REFS")
    if legacy:
        candidates.append(pathlib.Path(legacy) / f"built-{version}" / f"zopfli-{version}")
    candidates.extend(d / f"zopfli-{version}" for d in ref_dirs())
    candidates.extend(
        base / "outputs" / "zopfli-references" / f"built-{version}" / f"zopfli-{version}"
        for base in bases())
    for candidate in candidates:
        if candidate.is_file():
            return candidate
    return None


def vendor_1_0_3():
    """The vendored untouched zopfli-1.0.3 source tree (the committed
    upstream reference distribution)."""
    for base in bases():
        d = base / "binaries" / "vendor" / "zopfli-zopfli-1.0.3"
        if d.is_dir():
            return d
    return PKG / "binaries" / "vendor" / "zopfli-zopfli-1.0.3"


def results_dir():
    RESULTS.mkdir(exist_ok=True)
    return RESULTS


def output(name):
    """Default report path inside the package's results/ directory."""
    results_dir()
    return RESULTS / name
