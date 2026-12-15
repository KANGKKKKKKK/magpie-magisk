"""Exercise production storage CLI and uninstaller in a private fake adb tree."""
import fcntl
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]


class Storage(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.base = Path(tmp.name)
        self.mod = self.base / 'modules/magpie'
        self.data = self.base / 'magpie'
        self.bin = self.data / 'bin/magpie'
        self.cache = self.data / 'data/.cache/magpie/bun/install-cache'
        self.usage = self.data / 'data/.config/magpie/usage.jsonl'
        self.conf = self.data / 'scripts/magpie.config'
        self.stop = self.data / 'run/.user_stopped'
        self.marker = self.data / '.uninstall-policy'
        self.data.mkdir(mode=0o700)
        for path in (self.bin, self.usage, self.cache / 'package', self.conf, self.stop,
                     self.data / 'run/magpie.log', self.data / 'unrelated'):
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text('sample')
        self.conf.write_text(f'magpie_path="{self.data}"\n')
        self.stop.write_text('boot=' + Path('/proc/sys/kernel/random/boot_id').read_text())
        for file in ('action.sh', 'uninstall.sh', 'scripts/lib.sh'):
            out = self.mod / file
            out.parent.mkdir(exist_ok=True, parents=True)
            text = (ROOT / file).read_text().replace('/data/adb/', str(self.base) + '/')
            text = text.replace('0:700|0:750|0:755', f'{os.getuid()}:700').replace(' = 0:600', f' = {os.getuid()}:600')
            out.write_text(text)
        (self.mod / 'scripts/magpie.service').write_text('exit "${STOP_RC:-0}"\n')
        for name, script in [('pm', 'exit 0'), ('pidof', 'exit "${PID_RC:-1}"')]:
            path = self.base / name
            path.write_text('#!/bin/sh\n' + script + '\n')
            path.chmod(0o755)

    def call(self, op, success=True, **env):
        command = ['uninstall.sh'] if op == 'uninstall' else ['action.sh', 'storage', op]
        result = subprocess.run(['sh', *command], cwd=self.mod, capture_output=True, text=True,
                                env=dict(PATH=str(self.base) + ':' + os.environ['PATH'], **env), timeout=10)
        self.assertEqual(result.returncode == 0, success, (op, result.stdout, result.stderr))
        return result.stdout

    def test_report_and_keep(self):
        d = json.loads(self.call('report'))
        self.assertEqual(d['mode'], 'keep')
        self.assertGreaterEqual(d['total'], d['config'] + d['binary'] + d['cache'])
        self.assertGreater(d['bun'], 0)
        self.call('purge')
        self.assertEqual(json.loads(self.call('report'))['mode'], 'purge')
        self.call('keep')
        self.call('uninstall')
        self.assertTrue(self.bin.exists() and self.usage.exists() and self.cache.exists())

    def test_config(self):
        self.call('config')
        self.call('uninstall')
        self.assertFalse(self.bin.exists() or self.cache.exists() or self.marker.exists())
        self.assertTrue(self.usage.exists() and self.conf.exists())

    def test_purge(self):
        (self.cache / 'link').symlink_to(self.data / 'unrelated')
        self.call('purge')
        self.call('uninstall')
        for path in [self.bin, self.usage, self.cache, self.conf, self.data / 'run/magpie.log']:
            self.assertFalse(path.exists(), path)
        self.assertEqual((self.data / 'unrelated').read_text(), 'sample')

    def test_upgrade(self):
        self.call('purge')
        self.bin.write_text('new version')
        self.assertEqual(json.loads(self.call('report'))['mode'], 'keep')
        self.call('uninstall')
        self.assertTrue(self.bin.exists() and self.usage.exists())

    def test_policy_expires_after_same_size_in_place_binary_change(self):
        self.call('purge')
        old = self.bin.stat()
        self.bin.write_bytes(b'change')
        os.utime(self.bin, ns=(old.st_atime_ns, old.st_mtime_ns))
        self.assertEqual(json.loads(self.call('report'))['mode'], 'keep')
        self.call('uninstall')
        self.assertEqual(self.bin.read_bytes(), b'change')
        self.assertTrue(self.usage.exists() and self.marker.exists())

    def test_lock_and_process(self):
        for name in ['.install.flock', 'run/.service.flock']:
            with (self.data / name).open('w') as lock:
                fcntl.flock(lock, fcntl.LOCK_EX)
                self.call('clean-bun', False)
        for rc in ('0', '2'):
            self.call('clean-bun', False, PID_RC=rc)
        self.stop.write_text('bad')
        self.call('clean-bun', False)
        self.assertTrue(self.cache.exists())

    def test_stop_failure(self):
        self.call('purge')
        self.call('uninstall', False, STOP_RC='2')
        self.assertTrue(self.bin.exists() and self.usage.exists())

    def test_paths(self):
        self.call('purge')
        self.usage.unlink()
        self.usage.symlink_to(self.data / 'unrelated')
        self.call('uninstall', False)
        self.assertTrue(self.bin.exists() and self.cache.exists() and self.marker.exists())
        self.conf.write_text('magpie_path=/tmp\n')
        self.call('clean-usage', False)

    def test_items(self):
        for op, path in [('backup', self.bin.with_suffix('.bak')), ('rejected', self.bin.with_suffix('.rejected')),
                         ('bun', self.cache), ('usage', self.usage)]:
            if not path.exists():
                path.write_text('sample')
            self.call('clean-' + op)
            self.assertFalse(path.exists())
            self.assertTrue(self.bin.exists() and self.conf.exists())


if __name__ == '__main__':
    unittest.main()
