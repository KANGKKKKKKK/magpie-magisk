#!/usr/bin/env python3
"""Run the installer, controller and watchdogs in private Linux module trees.

Default: current sources for both generations. --packages OLD NEW first verifies
an official v1.4.7 archive and a locally built archive against the source tree.
No ksud, mounts, Android PM, production process enumeration or real gateway.
"""
import errno
import fcntl
import hashlib
import json
import os
from pathlib import Path
import shutil
import signal
import subprocess as sp
import sys
import tempfile
import time
import unittest
import zipfile

ROOT = Path(__file__).resolve().parents[1]
FILES = ('module.prop', 'customize.sh', 'action.sh', 'service.sh', 'uninstall.sh',
         'scripts/lib.sh', 'scripts/magpie.service', 'scripts/doctor.sh', 'scripts/install.sh',
         'scripts/tile-check.sh',
         'scripts/magpie.config', 'scripts/status.sh', 'scripts/magpie-cli.sh', 'scripts/tile-app.sh',
         'system/bin/magpie', 'system/etc/resolv.conf', 'webroot/index.html')
OLD_SHA = '07f2e6a4488b42063e8e51f32cc83eb5648d9d4c59e4307a4de0f6511342b458'
BOOT_ID = '00000000-0000-0000-0000-000000000001'
STOP = f'boot={BOOT_ID}\n'
PACKAGES = None

# An actual ELF held open with O_APPEND. Only the fixture parent can feed stdin.
# Only the fixture parent marks its own launch. A controller spawn must be observable.
WRITER = r'''#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
int main(int argc, char **argv) {
    if (argc == 2 && !strcmp(argv[1], "--version")) {
        puts("fixture 1.0.0"); return getenv("FAIL_VERSION") != NULL;
    }
    if (argc != 3 || strcmp(argv[1], "serve") || strcmp(argv[2], "--web=127.0.0.1:3430") ||
        !getenv("FIXTURE_WRITER")) {
        FILE *f = fopen(getenv("ATTEMPT"), "a");
        if (f) { fputs("launch\n", f); fclose(f); }
        return 1;
    }
    char c;
    while (read(0, &c, 1) == 1) { puts("fixture-line"); fflush(stdout); }
    return 0;
}'''
PROBES = f'''
pidof() {{
  if [ "${{0##*/}}" = service.sh ] && [ -f "$LAB/pause.$GEN" ]; then
    echo waiting >"$LAB/in-probe"
    read -r step <"$LAB/step.probe"
  fi
  [ ! -e "$LAB/unknown" ] || return 2
  [ -n "$ONLY_PID" ] || return 1
  echo "$ONLY_PID"
}}
magpie_restore_serve_oom() {{ echo "$GEN" >>"$LAB/visited"; }}
lan_ip() {{
  if [ "${{0##*/}}" = status.sh ] && [ -f "$LAB/pause-status.$GEN" ]; then
    echo waiting >"$LAB/in-status"
    read -r step <"$LAB/step.status"
  fi
  return 1
}}
magpie_port_observation() {{
  if [ "$2" = "$CLOSED_PORT" ]; then echo closed; else echo 'local 127.0.0.1'; fi
}}
magpie_boot_id() {{ [ -z "$FAIL_BOOT_ID" ] && echo {BOOT_ID}; }}
'''


def eventually(check, message, timeout=6):
    end = time.monotonic() + timeout
    while not check():
        if time.monotonic() >= end:
            raise AssertionError(message)
        time.sleep(.02)


def instance(pid):
    try:
        fields = Path(f'/proc/{pid}/stat').read_text().rsplit(') ', 1)[1].split()
        return None if fields[0] in ('Z', 'X') else (pid, fields[19])
    except (FileNotFoundError, ProcessLookupError):
        return None


def checked_packages(old, new):
    if hashlib.sha256(old.read_bytes()).hexdigest() != OLD_SHA:
        raise ValueError('not the verified v1.4.7 ZIP')
    sp.run([sys.executable, '-I', ROOT / 'scripts/ci/release-artifacts.py', 'verify',
            '--source', ROOT, '--file', new], check=True)
    archives = []
    for package in (old, new):
        with zipfile.ZipFile(package) as z:
            archives.append({name: z.read(name) for name in FILES})
        print(package.name, hashlib.sha256(package.read_bytes()).hexdigest(), flush=True)
    return archives


class KsuHotInstallTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        shared = tempfile.TemporaryDirectory(prefix='magpie-ksu-elf-')
        cls.addClassCleanup(shared.cleanup)
        cls.agent = Path(shared.name) / 'fixture'
        sp.run(['cc', '-x', 'c', '-o', cls.agent, '-'], input=WRITER, text=True, check=True, timeout=30)
        current = {name: (ROOT / name).read_bytes() for name in FILES}
        cls.old, cls.new = PACKAGES or (current, current)

    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix='magpie-ksu-hot-')
        self.addCleanup(tmp.cleanup)
        self.base = Path(tmp.name).resolve()
        self.adb = self.base / 'data/adb'
        self.live = self.adb / 'modules/magpie'
        self.staged = self.adb / 'modules_update/magpie'
        self.user = self.adb / 'magpie'
        self.run_dir = self.user / 'run'
        self.conf = self.user / 'scripts/magpie.config'
        self.cli = self.user / 'bin/magpie'
        self.log = self.run_dir / 'magpie.log'
        self.stop = self.run_dir / '.user_stopped'
        self.snapshot = self.live / 'webroot/status.json'
        self.zip = self.base / 'fixture.zip'
        stubs = self.base / 'stubs'
        for directory in (self.run_dir, self.user / 'data', self.cli.parent, self.conf.parent, stubs):
            directory.mkdir(parents=True)
        self.mounted = self.base / 'init/system'
        self.populate(self.live, self.old)
        shutil.copytree(self.live / 'system', self.mounted)
        self.populate(self.staged, self.new)
        shutil.copyfile(self.live / 'scripts/magpie.config', self.conf)
        shutil.copy(self.agent, self.cli)
        self.key = self.user / 'data/web.key'
        self.key.write_text('fixture-only\n')
        self.log.touch()
        (self.run_dir / '.service.flock').touch()
        self.stop.write_text(STOP)
        # Block each real watchdog at the sleep boundary. This makes assertions
        # before the first poll deterministic and allows overlapping generations.
        for name, body in {'getprop': 'echo 1', 'sleep': '''
if [ "$1" = 17 ]; then
  echo "$PPID" >>"$LAB/ticks.$GEN"
  read -r step <"$LAB/step.$GEN"
else
  exec /bin/sleep "$@"
fi''', 'pm': 'exit 1', 'settings': 'exit 1'}.items():
            tool = stubs / name
            tool.write_text('#!/bin/sh\n' + body + '\n')
            tool.chmod(0o755)
        self.env = dict(PATH=f'{stubs}:{os.defpath}', HOME=str(self.base), LAB=str(self.base),
                        ATTEMPT=str(self.base / 'attempt'), MAGPIE_WATCH_INTERVAL='17',
                        KSU='true', MAGPIE_CONF=str(self.conf), LC_ALL='C')
        self.groups = []
        self.writer = None
        self.addCleanup(self.shutdown)

    def populate(self, module, payload):
        for name, raw in payload.items():
            target = module / name
            target.parent.mkdir(parents=True, exist_ok=True)
            # Keep the pinned v1.4.7 entry byte-exact. Its valid, explicit MAGPIE_CONF
            # resolves to the relocated data root. No fallback is used in boot tests.
            if not (PACKAGES and module == self.live and name == 'service.sh'):
                raw = raw.replace(b'/data/adb', str(self.adb).encode())
            if name == 'customize.sh':
                raw = raw.replace(b'/proc/1/root/system', str(self.mounted).encode())
            if name == 'scripts/lib.sh':
                raw += PROBES.encode()
            target.write_bytes(raw)
            if name in ('service.sh', 'system/bin/magpie', 'scripts/magpie-cli.sh'):
                target.chmod(0o755)
        if module == self.staged:
            self.package_fixture()

    def package_fixture(self):
        # Compare the relocated staged bytes with the same relocated ZIP members.
        with zipfile.ZipFile(self.zip, 'w') as z:
            for name in FILES:
                z.write(self.staged / name, name)

    def shutdown(self):
        for proc in self.groups:
            try:
                os.killpg(proc.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
            proc.wait(timeout=3)
        if self.writer:
            self.writer.stdin.close()
            self.writer.wait(timeout=3)

    def flash(self, **overrides):
        env = dict(self.env, MODPATH=str(self.staged), ZIPFILE=str(self.zip),
                   KSU_HAS_HOT_INSTALL='true', BOOTMODE='true')
        env.update(overrides)
        command = '''set_perm() { :; }; set_perm_recursive() { :; }
ui_print() { echo "$*"; }
. "$MODPATH/customize.sh"
printf 'RESULT:%s:%s\\n' "${MODULE_HOT_INSTALL_REQUEST:-}" "${MODULE_HOT_RUN_SCRIPT:-}"
'''
        result = sp.run(['sh', '-c', command], cwd=self.base, env=env,
                        text=True, capture_output=True, timeout=10)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        return result.stdout.splitlines()[-1]

    def fallback(self, **overrides):
        self.assertEqual(self.flash(**overrides), 'RESULT::')

    def request(self):
        self.assertEqual(self.flash(), 'RESULT:true:service.sh')

    def test_active_unchanged_ksu_update_requests_hot_install(self):
        before = {p: (p.stat().st_ino, p.read_bytes()) for p in self.user.rglob('*') if p.is_file()}
        self.request()
        self.assertEqual(before, {p: (p.stat().st_ino, p.read_bytes())
                                  for p in self.user.rglob('*') if p.is_file()})

    def test_fresh_install_and_non_ksu_managers_do_not_request(self):
        for key in ('KSU', 'BOOTMODE', 'KSU_HAS_HOT_INSTALL'):
            with self.subTest(key=key):
                self.fallback(**{key: 'false'})
        self.fallback(BOOTMODE='false', MODULE_HOT_INSTALL_REQUEST='true', MODULE_HOT_RUN_SCRIPT='old.sh')
        self.live.rename(self.adb / 'modules/old-magpie')
        self.fallback()

    def test_generated_dns_and_cli_changes(self):
        with self.conf.open('a') as out:
            out.write('MAGPIE_DNS=1.1.1.1\n')
        self.fallback()
        shutil.copyfile(self.staged / 'system/etc/resolv.conf', self.live / 'system/etc/resolv.conf')
        self.fallback()  # staged and live bytes now match, init still sees the old DNS
        shutil.copyfile(self.live / 'system/etc/resolv.conf', self.mounted / 'etc/resolv.conf')
        self.request()
        (self.live / 'system/bin/magpie').write_text('old wrapper')
        self.fallback()

    def test_visible_overlay_must_match_even_with_identical_modules(self):
        self.request()
        for name in ('bin/magpie', 'etc/resolv.conf'):
            with self.subTest(name=name):
                mounted = self.mounted / name
                mounted.unlink()
                try:
                    self.fallback()
                    mounted.write_text('stale')
                    mounted.chmod(0o755)
                    self.fallback()
                finally:
                    shutil.copy(self.live / 'system' / name, mounted)
        (self.mounted / 'bin/magpie').chmod(0o644)
        self.fallback()

    def test_changed_partition_overlay_falls_back_to_reboot(self):
        (self.live / 'system/etc/resolv.conf').write_text('nameserver 8.8.8.8\n')
        self.fallback()
        shutil.copyfile(self.staged / 'system/etc/resolv.conf', self.live / 'system/etc/resolv.conf')
        extra = self.staged / 'system/etc/extra'
        extra.touch()
        self.fallback()
        extra.unlink()
        (self.live / 'system/bin/magpie').chmod(0o644)
        self.fallback()

    def test_disabled_removing_or_legacy_active_module_falls_back(self):
        for marker in ('disable', 'remove', 'update', '.uninstalling', 'skip_mount'):
            with self.subTest(marker=marker):
                path = self.live / marker
                path.touch()
                self.fallback()
                path.unlink()
        for stub in ('# legacy\n', 'BOOT_DIR_ID=fixture\n', '# MAGPIE_WATCHDOG_HANDOFF=directory-v1\n'):
            (self.live / 'service.sh').write_text(stub)
            self.fallback()

    def test_legacy_data_directory_inside_replaced_module_falls_back(self):
        saved = self.base / 'saved'
        shutil.copytree(self.user, saved)
        persistent = self.user / 'persistent'
        saved.rename(persistent)
        original = self.conf.read_text()
        self.conf.write_text(original + f'\nmagpie_path="{persistent}"\n')
        self.request()
        old_data = self.live / 'data'
        persistent.rename(old_data)
        self.conf.write_text(original + f'\nmagpie_path="{old_data}"\n')
        self.fallback()

    def test_boot_stage_scripts_are_not_hot_activated(self):
        for name in ('post-fs-data.sh', 'preinit', 'vendor', 'system.prop', 'sepolicy.rule'):
            path = self.staged / name
            path.touch()
            self.fallback()
            path.unlink()

    def test_invalid_or_incomplete_staged_script(self):
        for name, body in [('service.sh', 'if true; then\n'), ('scripts/magpie.service', ''),
                           ('scripts/lib.sh', 'if\n'), ('scripts/status.sh', 'exit 0\n'),
                           ('scripts/magpie-cli.sh', '# missing exec\n')]:
            with self.subTest(name=name):
                path = self.staged / name
                original = path.read_bytes()
                path.write_text(body)
                self.fallback()
                path.write_bytes(original)
        self.fallback(ZIPFILE='')
        # Even a matching ZIP cannot make an invalid script syntactically valid.
        (self.staged / 'scripts/status.sh').write_text('if true; then\n')
        self.package_fixture()
        self.fallback()

    def test_incomplete_management_files_fall_back(self):
        self.request()
        for name in ('action.sh', 'uninstall.sh', 'scripts/doctor.sh', 'scripts/install.sh',
                     'scripts/tile-check.sh', 'webroot/index.html', 'module.prop'):
            with self.subTest(name=name):
                target = self.staged / name
                keep = self.base / 'saved-file'
                target.rename(keep)
                try:
                    self.fallback()
                    target.write_bytes(keep.read_bytes() + b'\n')
                    self.fallback()
                finally:
                    keep.replace(target)
        self.request()

    def test_bad_config_and_unusable_binary(self):
        original = self.conf.read_text()
        for bad in ('if true; then', 'MAGPIE_ADDR=invalid', 'MAGPIE_WEB_ADDR=localhost:3425',
                    'MAGPIE_WATCH_INTERVAL=0', 'MAGPIE_BOOT_WAIT_SECS=no', 'MAGPIE_DNS=bad',
                    'MAGPIE_WATCH_INTERVAL=9999999999999999999999',
                    'MAGPIE_BOOT_WAIT_SECS=8888888888888888888888'):
            with self.subTest(bad=bad):
                self.conf.write_text(original + '\n' + bad + '\n')
                self.fallback()
        self.conf.write_text(original)
        self.fallback(FAIL_VERSION='1')
        self.cli.unlink()
        self.fallback()

    def test_unsafe_logs_locks_or_missing_run(self):
        target = self.base / 'keep'
        target.write_text('untouched')
        for name in ('watchdog.log', 'magpie.log.1', '.stop-intent.flock', 'magpie.pid'):
            with self.subTest(name=name):
                path = self.run_dir / name
                path.symlink_to(target)
                self.fallback()
                path.unlink()
        os.link(target, self.run_dir / 'watchdog.log.1')
        self.fallback()
        self.assertEqual(target.read_text(), 'untouched')
        self.run_dir.rename(self.user / 'saved')
        self.fallback()
        self.assertFalse(self.run_dir.exists())

    def test_unknown_busy_or_stale_stop_requires_reboot(self):
        with (self.run_dir / '.service.flock').open() as held:
            fcntl.flock(held, fcntl.LOCK_EX)
            self.fallback()
        (self.base / 'unknown').touch()
        self.fallback()
        (self.base / 'unknown').unlink()
        self.stop.write_text(STOP.replace('1\n', '2\n'))
        self.fallback()
        self.stop.unlink()
        self.fallback()

    def test_stopped_handoff_requires_exact_current_boot_record(self):
        self.fallback(FAIL_BOOT_ID='1')
        for record in ('', 'legacy\n', 'boot=unknown\n', STOP.rstrip(), STOP + 'extra\n'):
            with self.subTest(record=record):
                self.stop.write_text(record)
                self.fallback()
                self.assertEqual(self.stop.read_text(), record)
        self.stop.write_text(STOP)
        self.request()

    def ticks(self, gen):
        path = self.base / f'ticks.{gen}'
        return path.read_text().splitlines() if path.exists() else []

    def step(self, gen):
        def wake():
            try:
                fd = os.open(self.base / f'step.{gen}', os.O_WRONLY | os.O_NONBLOCK)
            except OSError as exc:
                if exc.errno == errno.ENXIO:
                    return False
                raise
            with os.fdopen(fd, 'w') as pipe:
                pipe.write('tick\n')
            return True
        eventually(wake, f'{gen} not sleeping')

    def boot(self, gen, expected=0):
        os.mkfifo(self.base / f'step.{gen}')
        # Old service.sh predates hot installs and is called only as a boot script.
        sink = sp.DEVNULL if gen == 'old' else sp.PIPE
        proc = sp.Popen(['sh', self.live / 'service.sh'], cwd=self.live, env=dict(self.env, GEN=gen),
                        stdin=sp.DEVNULL, stdout=sink, stderr=sink, start_new_session=True)
        self.groups.append(proc)
        start = time.monotonic()
        out, err = proc.communicate(timeout=10)  # also requires EOF on BOTH installer pipes
        self.assertEqual(proc.returncode, expected, (out, err))
        if expected:
            self.assertFalse(self.ticks(gen))
            return
        elapsed = round((time.monotonic() - start) * 1000)
        eventually(lambda: self.ticks(gen), 'no watchdog')
        pid = int(self.ticks(gen)[0])
        self.assertIsNotNone(instance(pid))
        if PACKAGES and gen != 'old':
            print(f'{self._testMethodName} {gen} watchdog={pid} hook+EOF={elapsed}ms', flush=True)
        return pid

    def begin(self, running=True):
        if running:
            self.stop.unlink()
            with self.log.open('ab') as output:
                self.writer = sp.Popen([self.cli, 'serve', '--web=127.0.0.1:3430'], stdin=sp.PIPE,
                                       stdout=output, stderr=sp.DEVNULL,
                                       env=dict(self.env, FIXTURE_WRITER='1'))
            self.env['ONLY_PID'] = str(self.writer.pid)
            self.identity = instance(self.writer.pid)
        pid = self.boot('old')
        if running:
            self.check_snapshot(True)
        else:
            sp.run(['sh', self.live / 'scripts/status.sh', '--webonly'], env=self.env, check=True, timeout=5)
            self.check_snapshot(False)
        return pid

    def wait_controller_idle(self):
        # The status writer can publish its JSON before the controller releases fd 9.
        def idle():
            with (self.run_dir / '.service.flock').open() as lock:
                try:
                    fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
                except BlockingIOError:
                    return False
                return True
        eventually(idle, 'controller still holding the service lock')

    def replace(self, gen):
        self.wait_controller_idle()
        self.request()
        # installer.sh marks the old dir and copies module.prop before ksud performs two renames.
        (self.live / 'update').touch()
        shutil.copyfile(self.staged / 'module.prop', self.live / 'module.prop')
        (self.staged / 'customize.sh').unlink()
        self.live.rename(self.base / f'stash.{gen}')
        self.staged.rename(self.live)
        self.assertFalse(self.snapshot.exists())

    def retire(self, gen, pid):
        self.step(gen)
        eventually(lambda: instance(pid) is None, f'{gen} watchdog still active')
        self.assertEqual(self.ticks(gen), [str(pid)])

    def check_snapshot(self, running):
        eventually(self.snapshot.is_file, 'no snapshot before the first poll')
        status = json.loads(self.snapshot.read_text())
        self.assertIs(status['running'], running)
        if running:
            self.assertIsNone(self.writer.poll())
            self.assertEqual(status['pid'], str(self.writer.pid))
            self.assertEqual(status['webUrl'], 'http://127.0.0.1:3430/')
            self.assertEqual(instance(self.writer.pid), self.identity)
        self.assertFalse((self.base / 'attempt').exists())
        self.assertEqual(self.key.read_text(), 'fixture-only\n')

    def test_live_large_log_keeps_writer_and_limits_size(self):
        old = self.begin()
        with self.log.open('ab') as out:
            out.write((b'x' * 1023 + b'\n') * 5121)
        original = self.log.stat()
        self.replace('new')
        new = self.boot('new')
        self.check_snapshot(True)
        self.retire('old', old)
        self.step('new')
        eventually(lambda: len(self.ticks('new')) == 2, 'no second watchdog sleep')
        self.assertEqual(self.ticks('new'), [str(new)] * 2)
        self.assertGreaterEqual((self.run_dir / 'magpie.log.1').stat().st_size, original.st_size)
        self.assertLess(self.log.stat().st_size, 5242880)
        self.assertTrue(os.path.samestat(original, self.log.stat()))
        self.assertTrue(os.path.samefile(self.log, f'/proc/{self.writer.pid}/fd/1'))
        self.writer.stdin.write(b'1')
        self.writer.stdin.flush()
        eventually(lambda: self.log.read_bytes().endswith(b'fixture-line\n'), 'lost append')
        self.check_snapshot(True)

    def test_stopped_snapshot_precedes_first_poll(self):
        old = self.begin(False)
        self.replace('new')
        new = self.boot('new')
        self.check_snapshot(False)
        self.assertEqual(self.ticks('new'), [str(new)])
        self.retire('old', old)
        self.step('new')
        eventually(lambda: len(self.ticks('new')) == 2, 'stopped watchdog lost')
        self.assertEqual(self.stop.read_text(), STOP)
        self.check_snapshot(False)

    def test_stop_intent_does_not_imply_stopped_process(self):
        old = self.begin()
        self.stop.write_text(STOP)
        self.replace('new')
        self.boot('new')
        self.retire('old', old)
        self.check_snapshot(True)
        self.assertEqual(self.stop.read_text(), STOP)

    def test_broken_run_does_not_request_swap(self):
        old = self.begin()
        self.run_dir.rename(self.user / 'saved')
        self.run_dir.write_text('not a directory\n')
        self.fallback()
        self.assertIsNotNone(instance(old))
        self.assertEqual(instance(self.writer.pid), self.identity)

    def test_recheck_after_swap_refuses_unsafe_path(self):
        old = self.begin()
        self.replace('new')
        (self.run_dir / 'watchdog.log.1').symlink_to(self.key)
        self.boot('new', expected=1)
        self.retire('old', old)
        self.assertEqual(instance(self.writer.pid), self.identity)
        self.assertEqual(self.key.read_text(), 'fixture-only\n')

    def test_unconfirmed_live_listeners_require_reboot(self):
        self.begin()
        for port in ('3425', '3430'):
            with self.subTest(port=port):
                self.fallback(CLOSED_PORT=port)
        self.fallback(ONLY_PID=f'{self.writer.pid} {self.writer.pid}')
        self.assertEqual(instance(self.writer.pid), self.identity)

    def test_live_gateway_can_keep_a_proven_expired_stop_record(self):
        self.begin()
        self.wait_controller_idle()
        self.stop.write_text('boot=unknown\n')
        self.fallback()
        stale = STOP.replace('1\n', '2\n')
        self.stop.write_text(stale)
        self.replace('new')
        self.boot('new')
        self.check_snapshot(True)
        self.assertEqual(self.stop.read_text(), stale)

    def test_interchanged_api_and_web_ports_do_not_reuse_gateway(self):
        self.begin()
        self.wait_controller_idle()
        self.request()
        with self.conf.open('a') as out:
            out.write('\nMAGPIE_ADDR=127.0.0.1:3430\nMAGPIE_WEB_ADDR=127.0.0.1:3425\n')
        self.fallback()
        self.assertEqual(instance(self.writer.pid), self.identity)

    def test_swap_after_status_sample_does_not_publish_to_successor(self):
        old = self.begin()
        self.replace('middle')
        middle = self.boot('middle')
        self.check_snapshot(True)
        self.wait_controller_idle()
        self.retire('old', old)
        os.mkfifo(self.base / 'step.status')
        (self.base / 'pause-status.middle').touch()
        for tick in range(2, 6):
            self.step('middle')
            eventually(lambda: len(self.ticks('middle')) == tick, 'poll did not finish')
        self.step('middle')
        eventually(lambda: (self.base / 'in-status').exists(), 'no in-flight snapshot')
        self.populate(self.staged, self.new)
        self.replace('last')
        # Simulate the user stopping the fixture after the old writer sampled running=true.
        self.stop.write_text(STOP)
        self.writer.stdin.close()
        self.writer.wait(timeout=3)
        self.writer = None
        del self.env['ONLY_PID']
        self.boot('last')
        self.check_snapshot(False)
        self.step('status')
        eventually(lambda: instance(middle) is None, 'old status producer failed to retire')
        self.check_snapshot(False)

    def test_swap_during_probe_suppresses_stale_maintenance(self):
        old = self.begin()
        self.replace('middle')
        middle = self.boot('middle')
        self.check_snapshot(True)
        self.retire('old', old)
        os.mkfifo(self.base / 'step.probe')
        (self.base / 'pause.middle').touch()
        self.step('middle')
        eventually(lambda: (self.base / 'in-probe').exists(), 'watchdog did not enter probe')
        self.populate(self.staged, self.new)
        self.replace('last')
        self.boot('last')
        self.check_snapshot(True)
        self.step('probe')
        eventually(lambda: instance(middle) is None, 'superseded worker failed to retire')
        self.assertFalse((self.base / 'visited').exists(), 'stale worker performed maintenance')

    def test_non_ksu_boot_preserves_stopped_state(self):
        self.env.pop('KSU')
        self.fallback()
        self.live.rename(self.base / 'previous')
        self.staged.rename(self.live)
        self.boot('cold')
        self.check_snapshot(False)
        self.assertEqual(self.stop.read_text(), STOP)

    def test_apatch_cold_boot_reuses_gateway(self):
        self.env.update(KSU='false', APATCH='true')
        self.fallback()
        self.live.rename(self.base / 'previous')
        self.staged.rename(self.live)
        self.begin()
        self.wait_controller_idle()
        self.check_snapshot(True)

    def test_two_updates_and_duplicate_hook(self):
        config = self.conf.read_bytes()
        old = self.begin()
        self.replace('middle')
        middle = self.boot('middle')
        self.check_snapshot(True)
        self.populate(self.staged, self.new)
        self.replace('last')
        last = self.boot('last')
        self.check_snapshot(True)
        self.boot('duplicate', expected=1)
        self.retire('old', old)
        self.retire('middle', middle)
        self.step('last')
        eventually(lambda: len(self.ticks('last')) == 2, 'last watchdog lost')
        self.assertEqual(self.ticks('last'), [str(last)] * 2)
        self.assertEqual((self.base / 'visited').read_text().splitlines(), ['last'])
        self.assertEqual(config, self.conf.read_bytes())
        self.check_snapshot(True)


if __name__ == '__main__':
    if sys.argv[1:2] == ['--packages']:
        PACKAGES = checked_packages(Path(sys.argv[2]), Path(sys.argv[3]))
        del sys.argv[1:4]
    unittest.main(verbosity=2)
