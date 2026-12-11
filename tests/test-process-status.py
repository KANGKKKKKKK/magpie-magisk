#!/usr/bin/env python3
"""Offline process-state producer/doctor tests using the real lib.sh helpers.

Only filesystem roots are remapped: proc data, pidof, the binary and controller
are fixtures. The doctor prefix ends before [2/10], so no network/tile checks run.
--snapshots feeds actual status.sh JSON to test-webui.js for end-to-end coverage.
"""
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
EPOCH = 1700000000
SECRET = 'fixture-private-diagnostic'
# pidof exit, stdout, stderr, actual helper exit, expected nullable running.
CASES = {
    'running': (0, '42', '', 0, True),
    'no_process': (1, '', '', 1, False),
    'nonserve_only': (0, '43', '', 1, False),
    'pidof_failure': (2, '', SECRET, 2, None),
    'pidof_denied': (1, '', SECRET, 2, None),
    'partial_pidof_failure': (2, '42', SECRET, 2, None),
    'unreadable_cmdline': (0, '44', '', 2, None),
    'missing_exe': (0, '45', '', 2, None),
    'mixed_unknown': (0, '43 44', '', 2, None),
    # first-mode contract: a confirmed serve proves running even if another is unknown.
    'unknown_then_main': (0, '44 42', '', 0, True),
    'malformed_pidof': (0, '42 invalid', '', 2, None),
    'empty_success': (0, '', '', 2, None),
}


def doctor_process_prefix(source):
    lines = source.splitlines()
    start, end = 'echo "[1/10] 本体与进程"', 'echo "[2/10] 端口监听"'
    if any(lines.count(anchor) != 1 for anchor in (start, end)):
        raise ValueError('doctor process anchors must be unique')
    if lines.index(start) >= lines.index(end):
        raise ValueError('doctor process anchors are reversed')
    return '\n'.join(lines[:lines.index(end)]) + '\n'


class Sandbox:
    def __init__(self):
        self.tmp = tempfile.TemporaryDirectory(prefix='magpie-process-status.')
        self.path = Path(self.tmp.name).resolve()
        self.scripts = self.path / 'module/scripts'
        self.web = self.path / 'module/webroot'
        for name in ('module/scripts', 'module/webroot', 'bin', 'data/bin', 'data/run',
                     'proc/42', 'proc/43', 'proc/44', 'adb'):
            (self.path / name).mkdir(parents=True, exist_ok=True)
        # An allowlisted PATH prevents accidental real pidof/network/Android probes.
        self.sh = shutil.which('sh', path=os.defpath)
        if not self.sh:
            raise RuntimeError('POSIX sh required')
        for name in ('sh', 'cat', 'grep', 'sed', 'tr', 'head', 'tail', 'awk', 'stat',
                     'mktemp', 'chmod', 'mv', 'rm', 'readlink', 'dirname'):
            command = shutil.which(name, path=os.defpath)
            if not command:
                raise RuntimeError('required test command missing: ' + name)
            (self.path / 'bin' / name).symlink_to(command)
        self.stub('bin/pidof', '''[ "$1" = magpie ] || exit 99
[ -z "$PIDOF_OUT" ] || printf '%s\n' "$PIDOF_OUT"
[ -z "$PIDOF_ERR" ] || printf '%s\n' "$PIDOF_ERR" >&2
exit "$PIDOF_RC"
''')
        self.stub('bin/date', f"printf '%s\\n' '{EPOCH} 22:13:20'\n")
        self.stub('bin/getconf', 'echo 100\n')
        self.stub('bin/ip', 'echo "2: wlan0 inet 192.0.2.5/24 scope global wlan0"\n')
        self.stub('data/bin/magpie', '[ "$1" = --version ] || exit 99\necho "magpie 1.2.3"\n')
        self.stub('adb/ksud', 'printf "%s\\n" "$*" >> "$TEST_KSU_CALLS"\n')
        self.stub('module/scripts/magpie.service', '''[ "$1" = panel-url ] || exit 99
printf 'panel-url\n' >> "$TEST_CONTROLLER_CALLS"
printf 'http://127.0.0.1:3430/\n'
''')
        self.stub('module/scripts/install.sh', '[ "$1" = status ] || exit 99\nprintf "state=%s version=1.2.3\\n" "$TEST_INSTALL_STATE"\n')
        for filename in ('status.sh', 'lib.sh'):
            self.write('module/scripts/' + filename, self.remap((ROOT / 'scripts' / filename).read_text()))
        self.write('module/scripts/doctor.sh', self.remap(doctor_process_prefix(
            (ROOT / 'scripts/doctor.sh').read_text())) +
            'printf "__PROCESS_DONE__ OK=%s BAD=%s WARN=%s\\n" "$OK" "$BAD" "$WARN"\n')
        self.write('module/scripts/magpie.config', 'magpie_path="$TEST_DATA"\n'
                   'MAGPIE_ADDR="0.0.0.0:3425"\nMAGPIE_WEB_ADDR="0.0.0.0:3430"\n')
        self.write('module/module.prop', 'id=magpie\ndescription=fixture-original\n')
        self.write('proc/uptime', '1000.00 1000.00\n')
        for pid, verb in ((42, 'serve'), (43, 'mcp'), (44, None)):
            proc = self.path / 'proc' / str(pid)
            (proc / 'exe').symlink_to(self.path / 'data/bin/magpie')
            if verb:
                (proc / 'cmdline').write_bytes(b'magpie\0' + verb.encode() + b'\0')
            (proc / 'stat').write_text(' '.join(['0'] * 21 + ['10000']) + '\n')
            (proc / 'status').write_text('VmRSS: 1024 kB\n')
            (proc / 'oom_score_adj').write_text('-1000\n')
        self.env = dict(PATH=str(self.path / 'bin'), HOME=str(self.path), TMPDIR=str(self.path),
                        LANG='C.UTF-8', LC_ALL='C.UTF-8', MAGPIE_ICON='0',
                        MAGPIE_CONF=str(self.scripts / 'magpie.config'),
                        TEST_DATA=str(self.path / 'data'), TEST_INSTALL_STATE='ready',
                        TEST_KSU_CALLS=str(self.path / 'ksu.calls'),
                        TEST_CONTROLLER_CALLS=str(self.path / 'controller.calls'))
        self.set_case('running')

    def remap(self, source):
        return source.replace('/proc/', str(self.path / 'proc') + '/').replace(
            '/data/adb', str(self.path / 'adb'))

    def write(self, name, text):
        (self.path / name).write_text(text, encoding='utf-8')

    def stub(self, name, text):
        self.write(name, '#!/bin/sh\n' + text)
        (self.path / name).chmod(0o700)

    def set_case(self, name):
        rc, out, err, _, _ = CASES[name]
        self.env.update(PIDOF_RC=str(rc), PIDOF_OUT=out, PIDOF_ERR=err)

    def run(self, *args):
        return subprocess.run([self.sh, *map(str, args)], cwd=self.path, env=self.env,
                              text=True, capture_output=True, timeout=8)

    def helper(self):
        return self.run('-c', '. "$1"; magpie_path="$TEST_DATA"; magpie_main_pid',
                        'fixture', self.scripts / 'lib.sh')

    def produce(self, *args):
        return self.run(self.scripts / 'status.sh', *args)

    def snapshot(self):
        return json.loads((self.web / 'status.json').read_text())

    def doctor(self):
        return self.run(self.scripts / 'doctor.sh')

    def override_helper(self, rc, out):
        self.env.update(TEST_HELPER_RC=str(rc), TEST_HELPER_OUT=out)
        with (self.scripts / 'lib.sh').open('a') as f:
            f.write('\nmagpie_main_pid() { printf "%s" "$TEST_HELPER_OUT"; return "$TEST_HELPER_RC"; }\n')

    def close(self):
        self.tmp.cleanup()


class ProcessStatusTest(unittest.TestCase):
    def setUp(self):
        self.box = Sandbox()
        self.addCleanup(self.box.close)

    def success(self, result):
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(result.stderr, '')
        self.assertNotIn(SECRET, result.stdout)

    def assert_unknown(self, data):
        self.assertIn('running', data)
        self.assertIsNone(data['running'])
        self.assertEqual(data['updatedEpoch'], EPOCH)
        for key in ('pid', 'apiUrl', 'apiUrlRoot', 'webUrl', 'lanIp', 'lanApiUrl', 'lanWebUrl'):
            self.assertEqual(data[key], '', key)
        for key in ('mem', 'uptime'):
            self.assertEqual(data[key], '—', key)
        self.assertNotIn(SECRET, json.dumps(data))

    def test_real_helper_return_codes(self):
        for name, (_, _, _, rc, running) in CASES.items():
            with self.subTest(case=name):
                self.box.set_case(name)
                r = self.box.helper()
                self.assertEqual(r.returncode, rc, r.stderr)
                self.assertEqual(r.stdout, '42\n' if running else '')
                self.assertNotIn(SECRET, r.stdout + r.stderr)

    def test_actual_producer_preserves_all_three_states(self):
        for name, (_, _, _, _, running) in CASES.items():
            with self.subTest(case=name):
                self.box.set_case(name)
                r = self.box.produce('--webonly')
                self.success(r)
                self.assertEqual(r.stdout, '')
                data = self.box.snapshot()
                self.assertIs(data['running'], running)
                self.assertEqual(data['updatedEpoch'], EPOCH)
                if running is None:
                    self.assert_unknown(data)
                else:
                    self.assertEqual(data['pid'], '42' if running else '')
                    self.assertEqual(data['apiUrl'], 'http://127.0.0.1:3425/v1')
                    self.assertEqual(data['lanApiUrl'], 'http://192.0.2.5:3425/v1')
                    self.assertEqual(data['webUrl'], 'http://127.0.0.1:3430/' if running else '')

    def test_new_unknown_snapshot_replaces_previous_running_data(self):
        self.success(self.box.produce('--webonly'))
        self.assertEqual(self.box.snapshot()['pid'], '42')
        self.box.stub('bin/date', f"echo '{EPOCH + 5} 22:13:25'\n")
        self.box.set_case('pidof_failure')
        self.success(self.box.produce('--webonly'))
        data = self.box.snapshot()
        self.assertEqual(data['updatedEpoch'], EPOCH + 5)
        data['updatedEpoch'] = EPOCH  # The remaining assertion covers all unknown-state fields.
        self.assert_unknown(data)
        for name in ('status.json', 'lastlog.txt'):
            self.assertEqual((self.box.web / name).stat().st_mode & 0o777, 0o600)
        self.assertEqual(sorted(p.name for p in self.box.web.iterdir()), ['lastlog.txt', 'status.json'])

    def test_description_propagates_running_stopped_unknown_without_diagnostics(self):
        for name, label in (('running', '运行中'), ('no_process', '已停止'), ('pidof_denied', '状态未知')):
            with self.subTest(case=name):
                self.box.set_case(name)
                self.success(self.box.produce())
                desc = (self.box.path / 'module/module.prop').read_text()
                self.assertIn('[' + label + ']', desc)
                calls = (self.box.path / 'ksu.calls').read_text().splitlines()
                self.assertIn('[' + label + ']', calls[-1])
                self.assertNotIn(SECRET, desc + '\n'.join(calls))
                if name == 'pidof_denied':
                    self.assertNotIn('已停止', desc)
                    self.assertNotIn('192.0.2.5', desc)

    def test_leftover_uninstall_marker_offers_conditional_recovery(self):
        self.box.set_case('no_process')
        marker = self.box.scripts.parent / '.uninstalling'
        marker.touch()
        for result in (self.box.doctor(), self.box.produce('-q'), self.box.produce()):
            self.success(result)
            hints = [line for line in result.stdout.splitlines() if f"rm '{marker}'" in line]
            self.assertEqual(len(hints), 1, result.stdout)
            self.assertIn('卸载已中止且模块未被移除', hints[0])
        self.assertTrue(marker.exists())  # Diagnostics must not lift the interlock.
        marker.unlink()
        for result in (self.box.doctor(), self.box.produce('-q')):
            self.success(result)
            self.assertNotIn(str(marker), result.stdout)

    def test_unknown_emoji_description_is_not_stopped(self):
        self.box.env['MAGPIE_ICON'] = '1'
        self.box.set_case('unreadable_cmdline')
        self.success(self.box.produce())
        desc = (self.box.path / 'module/module.prop').read_text()
        self.assertIn('🟠 状态未知', desc)
        self.assertNotIn('已停止', desc)

    def test_quiet_aliases_never_write_snapshots_descriptions_or_call_controller(self):
        for name, label in (('running', '运行中'), ('no_process', '已停止'), ('mixed_unknown', '状态未知')):
            for flag in ('-q', '--quiet'):
                with self.subTest(case=name, flag=flag):
                    self.box.set_case(name)
                    r = self.box.produce(flag)
                    self.success(r)
                    self.assertIn('[' + label + ']', r.stdout)
                    self.assertEqual(list(self.box.web.iterdir()), [])
                    self.assertEqual(list((self.box.path / 'data/run').iterdir()), [])
                    self.assertEqual((self.box.path / 'module/module.prop').read_text(),
                                     'id=magpie\ndescription=fixture-original\n')
                    for target in ('ksu.calls', 'controller.calls'):
                        self.assertFalse((self.box.path / target).exists())

    def test_webonly_skips_manager_and_only_running_checks_panel(self):
        for name in ('pidof_failure', 'no_process', 'running', 'mixed_unknown'):
            self.box.set_case(name)
            self.success(self.box.produce('--webonly'))
        self.assertFalse((self.box.path / 'ksu.calls').exists())
        self.assertEqual((self.box.path / 'module/module.prop').read_text(),
                         'id=magpie\ndescription=fixture-original\n')
        self.assertEqual((self.box.path / 'controller.calls').read_text(), 'panel-url\n')

    def test_helper_partial_output_is_not_a_confirmed_pid(self):
        self.box.override_helper(2, '42')
        self.success(self.box.produce('--webonly'))
        self.assert_unknown(self.box.snapshot())
        r = self.box.doctor()
        self.success(r)
        self.assertIn('! 服务状态未知', r.stdout)
        self.assertNotIn('PID 42', r.stdout)
        self.assertNotIn('服务未运行', r.stdout)

    def test_malformed_helper_success_is_unknown_and_not_public(self):
        for out in ('', '0', '042', '42\n43', SECRET):
            with self.subTest(output=out):
                self.box.override_helper(0, out)
                self.success(self.box.produce('--webonly'))
                self.assert_unknown(self.box.snapshot())
                r = self.box.doctor()
                self.success(r)
                self.assertIn('! 服务状态未知', r.stdout)
                self.assertNotIn('服务在运行', r.stdout)

    def test_missing_library_does_not_guess_from_pidof(self):
        (self.box.scripts / 'lib.sh').unlink()
        self.success(self.box.produce('--webonly'))
        self.assert_unknown(self.box.snapshot())
        r = self.box.doctor()
        self.success(r)
        self.assertIn('! 服务状态未知', r.stdout)
        self.assertNotIn('服务在运行', r.stdout)
        self.assertNotIn('服务未运行', r.stdout)

    def test_doctor_uses_real_helper_unknown_instead_of_stopped(self):
        for name, (_, _, _, _, running) in CASES.items():
            if running is not None:
                continue
            for installed in ('ready', 'missing'):
                with self.subTest(case=name, installed=installed):
                    self.box.set_case(name)
                    self.box.env['TEST_INSTALL_STATE'] = installed
                    r = self.box.doctor()
                    self.success(r)
                    self.assertIn('! 服务状态未知', r.stdout)
                    self.assertNotIn('服务未运行', r.stdout)
                    self.assertNotIn('服务在运行', r.stdout)
                    self.assertIn('WARN=1', r.stdout)
                    self.assertIn('BAD=' + ('0' if installed == 'ready' else '1'), r.stdout)

    def test_doctor_confirmed_stopped_is_still_an_error_when_installed(self):
        for name in ('no_process', 'nonserve_only'):
            with self.subTest(case=name):
                self.box.set_case(name)
                r = self.box.doctor()
                self.success(r)
                self.assertIn('✗ 服务未运行', r.stdout)
                self.assertIn('OK=1 BAD=1 WARN=0', r.stdout)
                self.assertNotIn('状态未知', r.stdout)

    def test_doctor_confirmed_stopped_without_binary_is_expected_warning(self):
        self.box.set_case('no_process')
        self.box.env['TEST_INSTALL_STATE'] = 'missing'
        r = self.box.doctor()
        self.success(r)
        self.assertIn('! 服务未运行（本体未就绪，属预期）', r.stdout)
        self.assertIn('OK=0 BAD=1 WARN=1', r.stdout)

    def test_doctor_confirmed_running_retains_pid_and_oom_checks(self):
        for name in ('running', 'unknown_then_main'):
            with self.subTest(case=name):
                self.box.set_case(name)
                r = self.box.doctor()
                self.success(r)
                self.assertIn('✓ 服务在运行（PID 42）', r.stdout)
                self.assertIn('✓ oom_score_adj -1000', r.stdout)
                self.assertIn('OK=3 BAD=0 WARN=0', r.stdout)

    def test_doctor_prefix_extraction_fails_closed(self):
        source = (ROOT / 'scripts/doctor.sh').read_text()
        start, end = 'echo "[1/10] 本体与进程"', 'echo "[2/10] 端口监听"'
        for anchor in (start, end):
            for edited in (source.replace(anchor, '', 1), source + '\n' + anchor):
                with self.assertRaises(ValueError):
                    doctor_process_prefix(edited)
        with self.assertRaises(ValueError):
            doctor_process_prefix(end + '\n' + start)
        self.assertNotIn(end, doctor_process_prefix(source))
        self.assertNotIn('gateway-key list', doctor_process_prefix(source))


def snapshots():
    box = Sandbox()
    try:
        result = []
        for name in CASES:
            box.set_case(name)
            produced = box.produce('--webonly')
            if produced.returncode != 0 or produced.stdout or produced.stderr:
                raise RuntimeError('fixture producer failed: ' + name)
            result.append(dict(scenario=name, snapshot=box.snapshot()))
        print(json.dumps(result, ensure_ascii=False))
    finally:
        box.close()


if __name__ == '__main__':
    if sys.argv[1:] == ['--snapshots']:
        snapshots()
    else:
        unittest.main(verbosity=2)
