#!/usr/bin/env python3
"""Pure file fixtures; no vendor software, prefix, GPU, or launch."""
import hashlib
import importlib.util
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
import os

spec = importlib.util.spec_from_file_location("pair", Path(__file__).resolve().parents[1] /
                                               "tools/install-ad26-dxvk-pair.py")
pair = importlib.util.module_from_spec(spec)
spec.loader.exec_module(pair)


class PairTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        root = Path(self.tmp.name).resolve()
        self.src, self.dst = root / "src", root / "dst"
        self.src.mkdir()
        self.dst.mkdir()
        for name in pair.FILES:
            (self.src / name).write_bytes(b"new-" + name.encode())
            (self.dst / name).write_bytes(b"old-" + name.encode())
        self.before = self.snapshot()
        self.inodes = {n: (self.dst / n).stat().st_ino for n in pair.FILES}

    def tearDown(self):
        self.tmp.cleanup()

    def snapshot(self):
        return {n: (self.dst / n).read_bytes() if (self.dst / n).exists() else None for n in pair.FILES}

    def write_manifest(self):
        (self.src / "SHA256SUMS").write_text("".join(
            f"{hashlib.sha256((self.src/n).read_bytes()).hexdigest()}  {n}\n" for n in pair.FILES))

    def install(self, idle=lambda _: None):
        pair.install(self.src, self.dst, idle)

    def assert_original(self):
        self.assertEqual(self.snapshot(), self.before)
        self.assertEqual({n: (self.dst / n).stat().st_ino for n in pair.FILES}, self.inodes)
        self.assertFalse((self.dst / pair.JOURNAL).exists())

    def test_success_and_noop(self):
        self.write_manifest()
        self.install()
        after = {n: (self.dst / n).stat().st_ino for n in pair.FILES}
        self.assertEqual(self.snapshot(), {n: (self.src/n).read_bytes() for n in pair.FILES})
        self.install(lambda _: self.fail("unchanged pair should not call lsof"))
        self.assertEqual({n: (self.dst / n).stat().st_ino for n in pair.FILES}, after)

    def test_busy_checks_entire_pair(self):
        def busy(paths):
            self.assertEqual(paths, [self.dst/n for n in pair.FILES])
            raise RuntimeError("busy")
        with self.assertRaisesRegex(RuntimeError, "busy"):
            self.install(busy)
        self.assert_original()

    def test_actual_lsof_refusal(self):
        # File is opened by this test process only; no CAD process is queried.
        with (self.dst/pair.FILES[1]).open("rb"):
            with self.assertRaisesRegex(RuntimeError, "Close Altium"):
                self.install(pair.idle)
        self.assert_original()

    def test_actual_lsof_idle(self):
        self.install(pair.idle)
        self.assertEqual(self.snapshot(), {n: (self.src/n).read_bytes() for n in pair.FILES})

    def test_second_busy_check_rolls_back(self):
        calls = []
        def busy(paths):
            calls.append(paths)
            if len(calls) == 2:
                raise RuntimeError("became busy")
        with self.assertRaisesRegex(RuntimeError, "became busy"):
            self.install(busy)
        self.assert_original()

    def test_second_replace_failure_restores_exact_inode(self):
        real = os.replace
        def replace(src, dst):
            if src.name == pair.FILES[1] + ".new":
                raise OSError("injected second rename failure")
            real(src, dst)
        with patch.object(pair.os, "replace", side_effect=replace):
            with self.assertRaisesRegex(OSError, "second rename"):
                self.install()
        self.assert_original()

    def test_missing_original_removed_on_failure(self):
        (self.dst/pair.FILES[0]).unlink()
        self.before = self.snapshot()
        real = os.replace
        def replace(src, dst):
            if src.name == pair.FILES[1] + ".new":
                raise OSError("second rename")
            real(src, dst)
        with patch.object(pair.os, "replace", side_effect=replace):
            with self.assertRaisesRegex(OSError, "second rename"):
                self.install()
        self.assertEqual(self.snapshot(), self.before)
        self.assertFalse((self.dst/pair.JOURNAL).exists())

    def test_rollback_failure_retains_backup_and_refuses_next_launch(self):
        real = os.replace
        def replace(src, dst):
            if src.name in (pair.FILES[1] + ".new", pair.FILES[0] + ".original"):
                raise OSError("rename failure")
            real(src, dst)
        with patch.object(pair.os, "replace", side_effect=replace):
            with self.assertRaisesRegex(RuntimeError, "rollback incomplete"):
                self.install()
        j = self.dst/pair.JOURNAL
        self.assertEqual((j/(pair.FILES[0]+".original")).read_bytes(), self.before[pair.FILES[0]])
        self.assertTrue((j/"pair.json").is_file())
        with self.assertRaisesRegex(RuntimeError, "Interrupted"):
            self.install()

    def test_missing_source(self):
        (self.src/pair.FILES[1]).unlink()
        with self.assertRaises(FileNotFoundError):
            self.install()
        self.assert_original()

    def test_manifest_checksum_or_missing_row(self):
        self.write_manifest()
        (self.src/pair.FILES[0]).write_bytes(b"different")
        with self.assertRaisesRegex(ValueError, "checksum mismatch"):
            self.install()
        self.assert_original()
        (self.src/"SHA256SUMS").write_text("0"*64+"  "+pair.FILES[0]+"\n")
        with self.assertRaisesRegex(ValueError, "Incomplete"):
            self.install()
        self.assert_original()

    def test_symlink_and_hardlink_rejected(self):
        target = self.dst/pair.FILES[0]
        target.unlink()
        target.symlink_to(self.src/pair.FILES[0])
        with self.assertRaisesRegex(ValueError, "non-regular"):
            self.install()
        target.unlink()
        os.link(self.src/pair.FILES[0], target)
        with self.assertRaisesRegex(ValueError, "multiply-linked"):
            self.install()
        self.assertFalse((self.dst/pair.JOURNAL).exists())


if __name__ == "__main__":
    unittest.main(verbosity=2)
