#!/usr/bin/env python3
"""Stage/replace one DXVK ABI pair while the caller holds the editor launch lock.

Individual atomic renames are not a two-file atomic primitive. A persistent
journal prevents a later launcher from starting with an interrupted update.
No automatic recovery after process/power failure: inspect the exact backups.
"""
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import stat
import subprocess
import sys

FILES = ("d3d11.dll", "d3d10core.dll")
JOURNAL = ".altium-dxvk-pair-transaction"


def regular(path, absent=False):
    try:
        st = path.lstat()
    except FileNotFoundError:
        if absent:
            return None
        raise
    if not stat.S_ISREG(st.st_mode) or st.st_nlink != 1:
        raise ValueError(f"Refusing non-regular or multiply-linked DLL: {path}")
    return st


def digest(path):
    h = hashlib.sha256()
    with path.open("rb") as file:
        for block in iter(lambda: file.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def manifest(source):
    path = source / "SHA256SUMS"
    if not path.exists() and not path.is_symlink():
        return None  # custom/upstream renderer directory, as before
    regular(path)
    values = {}
    for line in path.read_text(encoding="ascii").splitlines():
        match = re.fullmatch(r"([0-9a-f]{64})  (d3d11\.dll|d3d10core\.dll)", line)
        if not match or match[2] in values:
            raise ValueError("Malformed DXVK pair SHA256SUMS")
        values[match[2]] = match[1]
    if set(values) != set(FILES):
        raise ValueError("Incomplete DXVK pair SHA256SUMS")
    return values


def idle(paths):
    paths = [str(p) for p in paths if p.exists()]
    if paths:
        result = subprocess.run(["/usr/sbin/lsof", "-t", *paths],
                                capture_output=True, text=True)
        if result.returncode != 1 or result.stdout.strip() or result.stderr.strip():
            raise RuntimeError("Close Altium before changing its renderer (in-use or unverifiable DLL).")


def sync(path):
    fd = os.open(path, os.O_RDONLY)
    try:
        os.fsync(fd)
    finally:
        os.close(fd)


def install(source, dest, check_idle=idle):
    source, dest = source.resolve(strict=True), dest.resolve(strict=True)
    if not source.is_dir() or not dest.is_dir():
        raise ValueError("Renderer source and destination must be directories")
    journal = dest / JOURNAL
    if journal.exists() or journal.is_symlink():
        raise RuntimeError(f"Interrupted DXVK pair update: inspect {journal} before launching")
    expected = manifest(source)
    incoming, previous, originals = {}, {}, {}
    for name in FILES:
        regular(source / name)
        incoming[name] = digest(source / name)
        if expected is not None and incoming[name] != expected[name]:
            raise ValueError(f"Renderer checksum mismatch: {name}")
        originals[name] = regular(dest / name, absent=True)
        previous[name] = digest(dest / name) if originals[name] else None
    changed = [name for name in FILES if previous[name] != incoming[name]]
    if not changed:
        return
    check_idle([dest / name for name in FILES])
    journal.mkdir(mode=0o700)  # exclusive: another launcher must refuse
    replaced = []
    try:
        # A persistent, exact-value journal aids manual recovery after a crash.
        record = journal / "pair.json"
        record.write_text(json.dumps({"original": previous, "incoming": incoming,
                                      "changed": changed}, sort_keys=True) + "\n",
                          encoding="ascii")
        sync(record)
        # Preserve original inode and metadata via same-filesystem hard link.
        # All original files are retained until both replacements are verified.
        for name in changed:
            shutil.copy2(source / name, journal / (name + ".new"))
            if digest(journal / (name + ".new")) != incoming[name]:
                raise RuntimeError(f"Staged renderer checksum mismatch: {name}")
            sync(journal / (name + ".new"))
            if originals[name]:
                current = regular(dest / name)
                if not os.path.samestat(current, originals[name]) or digest(dest / name) != previous[name]:
                    raise RuntimeError(f"Renderer changed during staging: {name}")
                os.link(dest / name, journal / (name + ".original"), follow_symlinks=False)
            else:
                (journal / (name + ".absent")).touch(exist_ok=False)
        # Recheck the entire pair, even an unchanged sibling.
        check_idle([dest / name for name in FILES])
        for name in FILES:
            current = (dest / name).lstat() if (dest / name).exists() or (dest / name).is_symlink() else None
            old = originals[name]
            if ((old is None and current is not None) or
                (old is not None and (current is None or not os.path.samestat(old, current) or
                 current.st_nlink != (2 if name in changed else 1) or
                 digest(dest / name) != previous[name]))):
                raise RuntimeError(f"Renderer changed before commit: {name}")
        for name in changed:
            os.replace(journal / (name + ".new"), dest / name)
            replaced.append(name)
        if any(digest(dest / name) != incoming[name] for name in FILES):
            raise RuntimeError("Installed DXVK pair verification failed")
    except BaseException:
        # Never overwrite an unexpectedly modified destination during recovery.
        # On a crash or failed rollback retain journal and original backup(s).
        try:
            for name in reversed(replaced):
                regular(dest / name)
                if digest(dest / name) != incoming[name]:
                    raise RuntimeError(f"Unexpected renderer at rollback: {name}")
                if originals[name]:
                    backup = journal / (name + ".original")
                    if digest(backup) != previous[name]:
                        raise RuntimeError(f"Backup checksum mismatch: {name}")
                    os.replace(backup, dest / name)
                else:
                    (dest / name).unlink()
            for name in FILES:
                if previous[name] is None:
                    if (dest / name).exists() or (dest / name).is_symlink():
                        raise RuntimeError(f"Unexpected renderer after rollback: {name}")
                elif digest(dest / name) != previous[name]:
                    raise RuntimeError(f"Renderer changed after rollback: {name}")
        except BaseException as error:
            raise RuntimeError(f"DXVK rollback incomplete; retained {journal}: {error}") from error
        shutil.rmtree(journal)
        raise
    shutil.rmtree(journal)
    print("Installed verified DXVK d3d11/d3d10core pair for Altium")


def main():
    if len(sys.argv) != 3:
        raise ValueError("Usage: install-ad26-dxvk-pair.py SOURCE DEST")
    install(Path(sys.argv[1]), Path(sys.argv[2]))


if __name__ == "__main__":
    try:
        main()
    except Exception as error:
        print(f"DXVK pair update refused: {error}", file=sys.stderr)
        sys.exit(1)
