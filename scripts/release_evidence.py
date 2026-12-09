#!/usr/bin/env python3
"""Helpers for binding executable evidence to the candidate source tree."""

from __future__ import annotations

import hashlib
from pathlib import Path
import subprocess


_BOUND_PREFIXES = (
    "core/",
    "registry/",
    "access/",
    "conformance/",
    "benchmarks/",
    "tools/moonreflect-gen/",
    "scripts/",
    "spec/fixtures/",
)
_BOUND_FILES = {
    "moon.mod",
    "spec/contract.md",
    "spec/schema-format.md",
}


def bound_paths(root: Path) -> list[Path]:
    """Return tracked implementation/schema/tool files in canonical order.

    Release prose and ignored build evidence are intentionally excluded so a
    documentation-only commit does not invalidate executable evidence. The
    tracked file list itself is authoritative; untracked worktree files cannot
    be smuggled into a release candidate through this digest.
    """

    output = subprocess.run(
        ["git", "ls-files", "-z"],
        cwd=root,
        check=True,
        stdout=subprocess.PIPE,
    ).stdout.decode("utf-8")
    paths: list[Path] = []
    for name in output.split("\0"):
        if not name:
            continue
        if name in _BOUND_FILES or (
            name.startswith(_BOUND_PREFIXES) and not name.endswith(".md")
        ):
            path = root / name
            if path.is_file():
                paths.append(path)
    return sorted(paths, key=lambda path: path.relative_to(root).as_posix())


def candidate_manifest(root: Path) -> list[dict[str, str]]:
    """Return path/content hashes for the current tracked candidate."""

    manifest: list[dict[str, str]] = []
    for path in bound_paths(root):
        relative = path.relative_to(root).as_posix()
        manifest.append(
            {
                "path": relative,
                "sha256": hashlib.sha256(path.read_bytes()).hexdigest(),
            }
        )
    return manifest


def candidate_digest(root: Path) -> str:
    """Hash the canonical candidate manifest, including file names."""

    digest = hashlib.sha256()
    for item in candidate_manifest(root):
        digest.update(item["path"].encode("utf-8"))
        digest.update(b"\0")
        digest.update(item["sha256"].encode("ascii"))
        digest.update(b"\n")
    return digest.hexdigest()


def revision_digest(root: Path, revision: str) -> str:
    """Hash the same manifest from a committed revision, without checkout."""

    output = subprocess.run(
        ["git", "ls-tree", "-r", "--name-only", "-z", revision, "--"],
        cwd=root,
        check=True,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
    ).stdout.decode("utf-8")
    digest = hashlib.sha256()
    for name in sorted(output.split("\0")):
        if not name or not (
            name in _BOUND_FILES
            or (name.startswith(_BOUND_PREFIXES) and not name.endswith(".md"))
        ):
            continue
        content = subprocess.run(
            ["git", "show", f"{revision}:{name}"],
            cwd=root,
            check=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
        ).stdout
        digest.update(name.encode("utf-8"))
        digest.update(b"\0")
        digest.update(hashlib.sha256(content).hexdigest().encode("ascii"))
        digest.update(b"\n")
    return digest.hexdigest()
