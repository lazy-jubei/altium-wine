"""Exercise the launcher probe in a temporary directory without attaching a disk."""
import fcntl
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time
import unittest


class Probe(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name).resolve()
        self.path = self.root / 'mappings'
        self.helper = self.root / 'probe.py'
        source = (Path(__file__).resolve().parents[1] / 'tools/ram-mappings.py').read_text()
        # Never invoke disk management. Only replace the discovery and mount stage.
        self.source = source.replace('VOLUME_PATH = Path("/Volumes") / VOLUME_NAME',
                                     'VOLUME_PATH = Path(__file__).parent')
        self.source = self.source.replace('        ensure_ram_volume()', '        pass')
        self.assertNotIn('        ensure_ram_volume()', self.source)
        self.assertIn('VOLUME_PATH = Path(__file__).parent', self.source)

    def run_probe(self, source=None):
        self.helper.write_text(source or self.source)
        return subprocess.run([sys.executable, str(self.helper)], text=True, capture_output=True,
                              env=dict(os.environ, TMPDIR=str(self.root)), timeout=6)

    def test_ready(self):
        for _ in range(2):
            result = self.run_probe()
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(result.stdout.strip(), str(self.path))
            self.assertFalse(list(self.path.iterdir()))

    def test_unsafe_directory(self):
        self.path.mkdir()
        self.path.chmod(0o755)
        self.assertEqual(self.run_probe().returncode, 1)
        self.path.rmdir()
        self.path.symlink_to(self.root)
        self.assertEqual(self.run_probe().returncode, 1)

    def test_busy_lock(self):
        lock = self.root / f'altium-wine-ram-{os.getuid()}.lock'
        lock.touch(mode=0o600)
        with lock.open() as handle:
            fcntl.flock(handle, fcntl.LOCK_EX)
            self.assertEqual(self.run_probe().returncode, 1)
            self.assertFalse(self.path.exists())

    def test_timeout(self):
        for step in ['MAPPINGS_PATH.mkdir(', 'os.fsync(fd)']:
            with self.subTest(step=step):
                source = self.source.replace(step, 'import time; time.sleep(10); ' + step)
                start = time.monotonic()
                result = self.run_probe(source)
                self.assertIn("doesn't respond", result.stderr)
                self.assertLess(time.monotonic() - start, 5)
                self.assertEqual(result.returncode, 1)
                self.assertEqual(result.stdout, '')


if __name__ == '__main__':
    unittest.main()
