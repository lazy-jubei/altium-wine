#!/usr/bin/env python3
"""Test stock macOS shell transaction on disposable ordinary file fixtures."""
import hashlib
from pathlib import Path
import tempfile
import unittest
import os
import subprocess

HELPER = Path(__file__).resolve().parents[1] / "tools/install-ad26-dxvk-pair.sh"
FILES = ("d3d11.dll", "d3d10core.dll")
JOURNAL = ".altium-dxvk-pair-transaction"


class PairTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        root = Path(self.tmp.name).resolve()
        self.src, self.dst = root / "src", root / "dst"
        self.src.mkdir()
        self.dst.mkdir()
        for name in FILES:
            (self.src / name).write_bytes(b"new-" + name.encode())
            (self.dst / name).write_bytes(b"old-" + name.encode())
        self.before = self.snapshot()
        self.inodes = {n: (self.dst / n).stat().st_ino for n in FILES}

    def tearDown(self):
        self.tmp.cleanup()

    def snapshot(self):
        return {n: (self.dst / n).read_bytes() if (self.dst / n).exists() else None for n in FILES}

    def write_manifest(self):
        (self.src / "SHA256SUMS").write_text("".join(
            f"{hashlib.sha256((self.src/n).read_bytes()).hexdigest()}  {n}\n" for n in FILES))

    def run_install(self, override="", success=True, contains=None):
        if override:
            # Source only for tests, then override one fault-injection seam.
            cmd = ["/bin/bash", "-c", '. "$1"\n'+override+'\nad26_pair_install "$2" "$3"',
                   "fixture", str(HELPER), str(self.src), str(self.dst)]
        else:
            # Exercise exact stock macOS launcher helper entry point.
            cmd = ["/bin/bash", str(HELPER), str(self.src), str(self.dst)]
        result = subprocess.run(cmd, capture_output=True, text=True)
        if success:
            self.assertEqual(result.returncode, 0, result.stderr+result.stdout)
        else:
            self.assertNotEqual(result.returncode, 0, result.stderr+result.stdout)
        if contains:
            self.assertIn(contains, result.stderr+result.stdout)
        return result

    def assert_original(self):
        self.assertEqual(self.snapshot(), self.before)
        self.assertEqual({n: (self.dst / n).stat().st_ino for n in FILES}, self.inodes)
        self.assertFalse((self.dst / JOURNAL).exists())

    def test_success_and_noop(self):
        self.write_manifest()
        self.run_install()
        after = {n: (self.dst / n).stat().st_ino for n in FILES}
        self.assertEqual(self.snapshot(), {n: (self.src/n).read_bytes() for n in FILES})
        self.run_install('ad26_pair_idle() { exit 99; }')
        self.assertEqual({n: (self.dst / n).stat().st_ino for n in FILES}, after)

    def test_busy_checks_entire_pair(self):
        self.run_install('''ad26_pair_idle() {
            [ "$#" = 2 ] && [ "${1##*/}" = d3d11.dll ] && [ "${2##*/}" = d3d10core.dll ] ||
                exit 99
            ad26_pair_error busy
        }''', success=False, contains="busy")
        self.assert_original()

    def test_actual_lsof_refusal(self):
        with (self.dst/FILES[1]).open("rb"):
            self.run_install(success=False, contains="Close Altium")
        self.assert_original()

    def test_actual_lsof_idle(self):
        self.run_install()
        self.assertEqual(self.snapshot(), {n: (self.src/n).read_bytes() for n in FILES})

    def test_second_busy_check_rolls_back(self):
        self.run_install('''calls=0
        ad26_pair_idle() { calls=$((calls + 1)); [ "$calls" = 1 ] || ad26_pair_error "became busy"; }
        ''', success=False, contains="became busy")
        self.assert_original()

    def test_second_replace_failure_restores_exact_inode(self):
        self.run_install('''ad26_pair_replace() {
            case "$1" in */d3d10core.dll.new) return 73;; esac
            /bin/mv -f "$1" "$2"
        }''', success=False, contains="Cannot replace")
        self.assert_original()

    def test_missing_original_removed_on_failure(self):
        (self.dst/FILES[0]).unlink()
        self.before = self.snapshot()
        self.run_install('''ad26_pair_replace() {
            case "$1" in */d3d10core.dll.new) return 73;; esac
            /bin/mv -f "$1" "$2"
        }''', success=False, contains="Cannot replace")
        self.assertEqual(self.snapshot(), self.before)
        self.assertFalse((self.dst/JOURNAL).exists())

    def test_both_originals_missing(self):
        for name in FILES:
            (self.dst/name).unlink()
        self.run_install()
        self.assertEqual(self.snapshot(), {n: (self.src/n).read_bytes() for n in FILES})
        self.assertFalse((self.dst/JOURNAL).exists())

    def test_rollback_failure_retains_backup_and_refuses_next_launch(self):
        self.run_install('''ad26_pair_replace() {
            case "$1" in */d3d10core.dll.new|*/d3d11.dll.original) return 73;; esac
            /bin/mv -f "$1" "$2"
        }''', success=False, contains="rollback incomplete")
        j = self.dst/JOURNAL
        self.assertEqual((j/(FILES[0]+".original")).read_bytes(), self.before[FILES[0]])
        self.assertTrue((j/"pair.txt").is_file())
        self.run_install(success=False, contains="Interrupted")

    def test_missing_source(self):
        (self.src/FILES[1]).unlink()
        self.run_install(success=False, contains="Missing")
        self.assert_original()

    def test_manifest_checksum_or_missing_row(self):
        self.write_manifest()
        (self.src/FILES[0]).write_bytes(b"different")
        self.run_install(success=False, contains="checksum mismatch")
        self.assert_original()
        (self.src/"SHA256SUMS").write_text("0"*64+"  "+FILES[0]+"\n")
        self.run_install(success=False, contains="Malformed")
        self.assert_original()

    def test_symlink_and_hardlink_rejected(self):
        target = self.dst/FILES[0]
        target.unlink()
        target.symlink_to(self.src/FILES[0])
        self.run_install(success=False, contains="Non-regular")
        target.unlink()
        os.link(self.src/FILES[0], target)
        self.run_install(success=False, contains="multiply-linked")
        self.assertFalse((self.dst/JOURNAL).exists())

    def test_stale_journal_refuses_even_unchanged(self):
        for name in FILES:
            (self.dst/name).write_bytes((self.src/name).read_bytes())
        journal = self.dst/JOURNAL
        journal.mkdir()
        (journal/"untouched").write_bytes(b"retain")
        self.run_install(success=False, contains="Interrupted")
        self.assertEqual((journal/"untouched").read_bytes(), b"retain")

    def test_unchanged_sibling_busy_refusal(self):
        (self.dst/FILES[1]).write_bytes((self.src/FILES[1]).read_bytes())
        before = self.snapshot()
        with (self.dst/FILES[1]).open("rb"):
            self.run_install(success=False, contains="Close Altium")
        self.assertEqual(self.snapshot(), before)
        self.assertFalse((self.dst/JOURNAL).exists())

    def test_became_busy_after_first_rename_retains_journal(self):
        self.run_install('''calls=0
        ad26_pair_idle() { calls=$((calls + 1)); [ "$calls" -lt 3 ] || ad26_pair_error "became busy"; }
        ad26_pair_replace() {
            case "$1" in */d3d10core.dll.new) return 73;; esac
            /bin/mv -f "$1" "$2"
        }''', success=False, contains="rollback incomplete")
        self.assertEqual((self.dst/JOURNAL/(FILES[0]+".original")).read_bytes(), self.before[FILES[0]])
        self.run_install(success=False, contains="Interrupted")

    def test_source_stage_failure_untouched(self):
        self.run_install('''ad26_pair_copy() {
            case "$1" in */d3d10core.dll) return 73;; esac
            /bin/cp -p "$1" "$2"
        }''', success=False, contains="Staged renderer checksum mismatch")
        self.assert_original()

    def test_signal_after_rename_restores_even_without_recorded_success(self):
        self.run_install('''ad26_pair_replace() {
            /bin/mv -f "$1" "$2" || return 1
            case "$1" in */d3d11.dll.new) exit 143;; esac
        }''', success=False)
        self.assert_original()

    def test_unexpected_destination_refuses_rollback_no_overwrite(self):
        self.run_install('''ad26_pair_replace() {
            case "$1" in */d3d10core.dll.new)
                printf unexpected > "$dest/d3d11.dll"
                return 73;;
            esac
            /bin/mv -f "$1" "$2"
        }''', success=False, contains="rollback incomplete")
        self.assertEqual((self.dst/FILES[0]).read_bytes(), b"unexpected")
        self.assertEqual((self.dst/JOURNAL/(FILES[0]+".original")).read_bytes(), self.before[FILES[0]])
        self.run_install(success=False, contains="Interrupted")


if __name__ == "__main__":
    unittest.main(verbosity=2)
