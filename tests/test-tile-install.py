#!/usr/bin/env python3
"""Exercise the real flash script and tile helper; no device, real pm, permissions or APKs."""
import json
import os
from pathlib import Path
import shlex
import shutil
import stat
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
PKG = "com.ruin.magpie.tile"
UP = "/dev/input/event2: EV_KEY  KEY_VOLUMEUP  DOWN\n"
DOWN = "EV_KEY  KEY_VOLUMEDOWN  DOWN\n"
NOISE = ("EV_SYN SYN_REPORT 00000000\nEV_KEY KEY_POWER DOWN\n"
         "EV_KEY KEY_VOLUMEUP UP\nEV_KEY KEY_VOLUMEDOWN REPEAT\n"
         "EV_KEY KEY_VOLUMEUP DOWNSTREAM\nEV_ABS KEY_VOLUMEUP DOWN\n")


class TileInstallTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="magpie-tile-install-")
        self.addCleanup(tmp.cleanup)
        self.fx = Path(tmp.name).resolve()
        self.bin = self.fx / "bin"
        self.mod = self.fx / "module with spaces"
        self.mp = self.fx / "user data"
        self.run_dir = self.mp / "run"
        self.pending = self.run_dir / ".tile_pending"
        self.apk = self.mod / "magpie-tile.apk"
        self.version = self.mod / "tile-version"
        self.calls = self.fx / "pm-calls"
        self.keys = self.fx / "events"
        self.pids = self.fx / "input-pids"
        self.bin.mkdir()
        (self.mod / "scripts").mkdir(parents=True)
        inputs = self.fx / "dev/input"
        inputs.mkdir(parents=True)
        (inputs / "event0").touch()
        # Relocate the device roots in fixture copies only. Never expose ambient
        # PATH, su, real getevent/pm, /dev/input or a manager's install functions.
        for name in ("customize.sh", "scripts/lib.sh", "scripts/tile-app.sh"):
            src = (ROOT / name).read_text(encoding="utf-8")
            (self.mod / name).write_text(src.replace("/data/adb", str(self.fx / "data/adb"))
                                       .replace("/dev/input", str(inputs)), encoding="utf-8")
        self.conf = self.fx / "user.config"
        self.conf.write_text(f'magpie_path="{self.mp}"\nMAGPIE_DNS=\n')
        self.apk.write_bytes(b"inert fixture, not an APK")
        self.version.write_text("2\n")
        self.env = dict(PATH=str(self.bin), HOME=str(self.fx), TMPDIR=str(self.fx),
                        FX=str(self.fx), MODPATH=str(self.mod), MAGPIE_CONF=str(self.conf),
                        LC_ALL="C", PYTHONDONTWRITEBYTECODE="1")
        for name in ("sh", "awk", "sed", "tr", "head", "grep", "stat", "mktemp", "mkfifo", "mkdir", "mv", "rmdir"):
            tool = shutil.which(name, path=os.defpath)
            if not tool:
                self.fail("missing fixture tool: " + name)
            (self.bin / name).symlink_to(tool)
        # Even if production code regresses, rm can only unlink files under FX.
        self.python_stub("rm", '''import os, sys
from pathlib import Path
root = Path(os.environ['FX'])
for arg in sys.argv[1:]:
    if arg == '-f': continue
    p = Path(arg)
    p.parent.resolve().relative_to(root)
    if p.name in ('', '.', '..') or arg.startswith('-'): sys.exit(90)
    if p.name == '.tile_pending' and os.environ.get('FAIL_CLEAR'): sys.exit(1)
    p.unlink(missing_ok=True)
''')
        self.python_stub("pm", '''import json, os, sys
from pathlib import Path
args = sys.argv[1:]
fx = Path(os.environ['FX'])
with (fx / 'pm-calls').open('a') as f: print(json.dumps(args), file=f)
verb = args[0].upper()
if verb not in ('LIST', 'INSTALL', 'UNINSTALL'): sys.exit(90)
state_file = fx / 'pm-state'
state = json.loads(state_file.read_text()) if state_file.exists() else {
    'user0': os.environ.get('USER0_CODE', ''),
    'other': os.environ.get('OTHER_CODE', ''),
    'retained': os.environ.get('RETAINED_CODE', ''),
    'attempted': False,
}
user0 = '--user' in args and args[args.index('--user') + 1] == '0'
if verb == 'LIST':
    if user0:
        codes = [state['user0']]
        stage = 'READBACK' if state['attempted'] else 'LIST'
        if '-u' in args:
            # A full secondary user is NOT a User 0 profile. With no associated
            # profile AOSP need not add MATCH_ANY_USER for --user 0 -u, so this
            # scope can stay empty even when another full user has the package.
            codes.append(os.environ.get('USER0_RETAINED_CODE', ''))
            stage = 'USER0_UNINSTALLED'
    elif '--user' not in args:
        # Implicit USER_ALL enumerates each user. Preserve separate rows so the
        # production parser, not this stub, must select the maximum valid code.
        codes = [state['user0'], state['other']]
        if '-u' in args:
            codes.append(state['retained'])
        stage = 'GLOBAL_LIST'
    else:
        sys.exit(90)
    default = ''.join(f'package:com.ruin.magpie.tile versionCode:{c}\\n'
                      for c in dict.fromkeys(codes) if c)
    out = os.environ.get(stage, default)
    err = os.environ.get(stage + '_ERR', '')
    rc = int(os.environ.get(stage + '_RC', 0))
else:
    default, default_rc = 'Success\\n', 0
    if verb == 'INSTALL':
        wanted = (Path(os.environ['MODPATH']) / 'tile-version').read_text().strip()
        known = max((int(state[k]) for k in ('user0', 'other', 'retained') if state[k]), default=0)
        if known > int(wanted) and '-d' not in args:
            default, default_rc = 'Failure [INSTALL_FAILED_VERSION_DOWNGRADE]\\n', 1
    out = os.environ.get(verb, default)
    err = os.environ.get(verb + '_ERR', '')
    rc = int(os.environ.get(verb + '_RC', default_rc))
    if verb == 'INSTALL':
        state['attempted'] = True
        lines = [s.strip() for s in out.splitlines() if s.strip()]
        if user0 and rc == 0 and lines and lines[-1] == 'Success' and not os.environ.get('INSTALL_NO_EFFECT'):
            state['user0'] = wanted
        state_file.write_text(json.dumps(state))
sys.stdout.write(out)
sys.stderr.write(err)
sys.exit(rc)
''')
        self.python_stub("getevent", '''import os, sys, time
from pathlib import Path
fx = Path(os.environ['FX'])
if '-lp' in sys.argv:
    print('KEY_VOLUMEUP KEY_VOLUMEDOWN'); sys.exit(0)
with (fx / 'input-pids').open('a') as f: print(os.getpid(), file=f)
s = (fx / 'events').read_text()
if '-qlc' in sys.argv: s = ''.join(s.splitlines(True)[:1])
sys.stdout.write(s); sys.stdout.flush()
mode = os.environ.get('EVENT_MODE', '')
if mode == 'quiet': time.sleep(4)  # a valid choice must not wait for another event/EOF
if mode == 'noise':
    for _ in range(150):
        print('EV_SYN SYN_REPORT 0', flush=True); time.sleep(.02)
''')
        # Assert the *production* budget is 15s; shorten it only in this sandbox.
        timer = shlex.quote(shutil.which("timeout", path=os.defpath))
        self.stub("timeout", '#!/bin/sh\n[ "$1" = 15 ] || exit 90\n'
                  'echo "$1" >> "$FX/windows"; shift\n'
                  f'exec {timer} "${{SHORT_WINDOW:-2}}" "$@"\n')

    def stub(self, name, text):
        path = self.bin / name
        path.write_text(text)
        path.chmod(0o700)

    def python_stub(self, name, source):
        self.stub(name, "#!" + sys.executable + "\n" + source)

    def shell(self, script, **env):
        return subprocess.run([str(self.bin / "sh"), "-c", script], env={**self.env, **env},
                              cwd=self.fx, text=True, encoding="utf-8", capture_output=True, timeout=7)

    def flash(self, events="", **env):
        self.keys.write_text(events)
        result = self.shell('umask 000; set_perm() { :; }; set_perm_recursive() { :; }; '
                            'ui_print() { printf "%s\\n" "$*"; }; . "$MODPATH/customize.sh"', **env)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertFalse(list(self.fx.glob(".tile-keys.*")), "temporary input FIFO leaked")
        if self.pids.exists():
            for pid in self.pids.read_text().splitlines():
                with self.assertRaises(ProcessLookupError):
                    os.kill(int(pid), 0)  # existence check only, no signal
        return result.stdout

    def helper(self, function, **env):
        return self.shell('. "$MODPATH/scripts/tile-app.sh"; ' + function, **env)

    def pm_calls(self):
        return [json.loads(line) for line in self.calls.read_text().splitlines()] if self.calls.exists() else []

    def list_call(self, *options):
        return ["list", "packages", "--show-versioncode", "--user", "0", *options, PKG]

    def global_list_call(self):
        return ["list", "packages", "--show-versioncode", "-u", PKG]

    def assert_install_only(self, readback=True):
        expected = [self.list_call(), self.global_list_call(),
                    ["install", "-r", "--user", "0", str(self.apk)]]
        if readback:
            expected.append(self.list_call())
        self.assertEqual(self.pm_calls(), expected)

    def reset_pm(self):
        self.calls.unlink(missing_ok=True)
        (self.fx / "pm-state").unlink(missing_ok=True)

    def old_marker(self):
        self.run_dir.mkdir(parents=True, exist_ok=True)
        self.pending.write_text("old explicit intent\n")

    def test_noise_then_up_installs_once_and_clears_old_marker(self):
        self.old_marker()
        out = self.flash(NOISE + UP + DOWN, EVENT_MODE="quiet")
        self.assertIn("磁贴 App 已安装", out)
        self.assert_install_only()
        self.assertFalse(self.pending.exists())

    def test_down_revokes_only_pending_no_install_or_uninstall(self):
        self.old_marker()
        for other in (".tile_launcher_hidden", ".tile-install.flock"):
            (self.run_dir / other).write_text("keep")
        self.assertIn("已跳过", self.flash(DOWN + UP))
        self.assertEqual(self.pm_calls(), [])
        self.assertFalse(self.pending.exists())
        self.assertEqual([p.read_text() for p in self.run_dir.iterdir()], ["keep", "keep"])

    def test_noise_and_eof_never_install_or_create_a_run_directory(self):
        self.flash(NOISE)
        self.assertEqual(self.pm_calls(), [])
        self.assertFalse(self.run_dir.exists())

    def test_repeated_noise_does_not_restart_the_deadline(self):
        self.flash(NOISE, EVENT_MODE="noise", SHORT_WINDOW="0.5")
        self.assertEqual((self.fx / "windows").read_text().splitlines(), ["15"])
        self.assertEqual(self.pm_calls(), [])
        self.assertFalse(self.pending.exists())

    def test_no_new_choice_does_not_overwrite_previous_explicit_consent(self):
        self.old_marker()
        self.flash("", EVENT_MODE="quiet", SHORT_WINDOW="0.5")
        self.assertEqual(self.pending.read_text(), "old explicit intent\n")
        self.assertEqual(self.pm_calls(), [])

    def test_missing_getevent_or_timeout_defaults_to_no_new_request(self):
        for name in ("getevent", "timeout"):
            with self.subTest(name=name):
                tool = self.bin / name
                tool.rename(self.bin / "held")
                self.flash(UP)
                self.assertFalse(self.pids.exists())
                self.assertFalse(self.run_dir.exists())
                self.assertEqual(self.pm_calls(), [])
                (self.bin / "held").rename(tool)

    def test_pm_fails_positive_choice_creates_private_regular_marker(self):
        out = self.flash(UP, INSTALL="Success\n", INSTALL_RC="1")
        self.assert_install_only(readback=False)
        self.assertIn("已记为", out)
        self.assertNotIn("磁贴 App 已安装", out)
        st = self.pending.lstat()
        self.assertTrue(stat.S_ISREG(st.st_mode))
        self.assertEqual((stat.S_IMODE(st.st_mode), st.st_nlink, st.st_size), (0o600, 1, 0))
        self.assertEqual(stat.S_IMODE(self.run_dir.stat().st_mode), 0o700)

    def test_failure_creating_run_not_reported_as_deferred(self):
        self.mp.mkdir()
        self.run_dir.write_text("not a directory")
        out = self.flash(UP, INSTALL="Failure [rejected]\n")
        self.assertIn("未能记录", out)
        self.assertNotIn("已记为", out)
        self.assertEqual(self.run_dir.read_text(), "not a directory")

    def test_failure_publishing_marker_preserves_old_file_and_cleans_temp(self):
        self.old_marker()
        (self.bin / "mv").unlink()
        self.stub("mv", "#!/bin/sh\nexit 1\n")
        out = self.flash(UP, INSTALL_RC="1")
        self.assertIn("未能记录", out)
        self.assertNotIn("已记为", out)
        self.assertEqual(list(self.run_dir.iterdir()), [self.pending])
        self.assertEqual(self.pending.read_text(), "old explicit intent\n")

    def test_failure_revoking_marker_warns_not_silent_skip(self):
        self.old_marker()
        self.assertIn("未能清除", self.flash(DOWN, FAIL_CLEAR="1"))
        self.assertTrue(self.pending.exists())
        self.assertEqual(self.pm_calls(), [])

    def test_symlinked_run_does_not_redirect_marker_updates(self):
        self.mp.mkdir()
        target = self.fx / "other run"
        target.mkdir()
        other = target / self.pending.name
        other.write_text("keep")
        self.run_dir.symlink_to(target)
        self.assertIn("未能记录", self.flash(UP, INSTALL_RC="1"))
        self.assertIn("未能清除", self.flash(DOWN))
        self.assertEqual(other.read_text(), "keep")

    def test_special_markers_are_never_followed_or_truncated(self):
        self.run_dir.mkdir(parents=True)
        target = self.fx / "other file"
        target.write_text("keep")
        target.chmod(0o640)
        for kind in ("symlink", "hardlink", "fifo", "directory"):
            with self.subTest(kind=kind):
                if kind == "symlink": self.pending.symlink_to(target)
                elif kind == "hardlink": os.link(target, self.pending)
                elif kind == "fifo": os.mkfifo(self.pending)
                else: self.pending.mkdir()
                self.assertIn("未能记录", self.flash(UP, INSTALL_RC="1"))
                self.assertEqual((target.read_text(), stat.S_IMODE(target.stat().st_mode)), ("keep", 0o640))
                if kind == "directory": self.pending.rmdir()
                else: self.pending.unlink()

    def test_missing_apk_does_not_ask_or_invoke_pm(self):
        self.apk.unlink()
        self.flash(UP)
        self.assertFalse(self.pids.exists())
        self.assertEqual(self.pm_calls(), [])
        self.assertFalse(self.run_dir.exists())

    def test_damaged_optional_helper_does_not_abort_the_module_flash(self):
        (self.mod / "scripts/tile-app.sh").write_text("broken_helper() {\n")
        out = self.flash(UP)
        self.assertIn("已记为", out)
        self.assertNotIn("磁贴 App 已安装", out)
        self.assertTrue(self.pending.is_file())
        self.assertEqual(self.pm_calls(), [])

    def test_literal_package_and_complete_version_field_only(self):
        listings = (f"package:{PKG}.debug versionCode:9\n"
                    "package:comXruinXmagpieXtile versionCode:8\n"
                    f"package:{PKG} versionCode:7junk\n"
                    f"package:{PKG}\tversionCode:1\tuid:10123\r\n")
        parsed = self.helper('tile_installed_code', LIST=listings)
        self.assertEqual((parsed.returncode, parsed.stdout), (0, "1\n"))
        self.calls.unlink()
        result = self.helper('tile_install "$MODPATH"', LIST=listings)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assert_install_only()

    def test_exact_current_or_newer_version_skips_pm_install(self):
        for code in ("2", "200"):
            with self.subTest(code=code):
                self.reset_pm()
                self.old_marker()
                out = self.flash(UP, LIST=f"package:{PKG} versionCode:{code}\r\n")
                self.assertIn("磁贴 App 已安装", out)
                self.assertEqual(self.pm_calls(), [self.list_call()])
                self.assertFalse(self.pending.exists())

    def test_failed_list_does_not_accept_its_plausible_partial_output(self):
        result = self.helper('tile_install "$MODPATH"', LIST=f"package:{PKG} versionCode:99\n",
                             LIST_RC="9", GLOBAL_LIST_RC="9")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assert_install_only()  # one safe -r attempt; readback, not the initial failed list, succeeds

    def test_installed_query_never_returns_another_users_version(self):
        result = self.helper('tile_installed_code', OTHER_CODE="200")
        self.assertEqual((result.returncode, result.stdout), (0, ""))
        self.assertEqual(self.pm_calls(), [self.list_call()])

    def test_other_full_user_is_found_when_both_user0_scopes_are_empty(self):
        # Independent fixture assertion: --user 0 -u is not an alias for USER_ALL.
        for options in ((), ("-u",)):
            result = self.shell("pm " + shlex.join(self.list_call(*options)), OTHER_CODE="200")
            self.assertEqual((result.returncode, result.stdout), (0, ""))
        self.reset_pm()
        result = self.helper('tile_install "$MODPATH"', OTHER_CODE="200")
        self.assertNotEqual(result.returncode, 0, result.stdout)
        self.assertEqual(self.pm_calls(), [self.list_call(), self.global_list_call()])

    def test_global_query_selects_maximum_valid_code_of_exact_package(self):
        rows = [f"package:{PKG}.debug versionCode:9999\n",
                "package:comXruinXmagpieXtile versionCode:9998\n",
                f"package:{PKG} versionCode:800junk\n",
                f"package:{PKG} versionCode:9\n",
                f"package:{PKG}\tversionCode:0000100\tuid:10123\r\n",
                f"package:{PKG} versionCode:20\n"]
        for ordered in (rows, list(reversed(rows))):
            with self.subTest(reverse=ordered != rows):
                self.reset_pm()
                result = self.helper('tile_global_code', GLOBAL_LIST="".join(ordered))
                self.assertEqual((result.returncode, result.stdout), (0, "100\n"))
                self.assertEqual(self.pm_calls(), [self.global_list_call()])
                self.reset_pm()
                result = self.helper('tile_install "$MODPATH"', GLOBAL_LIST="".join(ordered))
                self.assertNotEqual(result.returncode, 0, result.stdout)
                self.assertEqual(self.pm_calls(), [self.list_call(), self.global_list_call()])

    def test_global_long_version_maximum_is_not_rounded_by_awk(self):
        # pm reports longVersionCode, not just the manifest's low 32 bits.
        rows = (f"package:{PKG} versionCode:9223372036854775806\n"
                f"package:{PKG} versionCode:9223372036854775808\n"
                f"package:{PKG} versionCode:9223372036854775807\n"
                f"package:{PKG} versionCode:9223372036854775805\n")
        result = self.helper('tile_global_code', GLOBAL_LIST=rows)
        self.assertEqual((result.returncode, result.stdout), (0, "9223372036854775807\n"))
        self.reset_pm()
        result = self.helper('tile_install "$MODPATH"', GLOBAL_LIST=rows)
        self.assertNotEqual(result.returncode, 0, result.stdout)
        self.assertEqual(self.pm_calls(), [self.list_call(), self.global_list_call()])

    def test_global_query_with_no_valid_code_cannot_establish_installation(self):
        rows = (f"package:{PKG}.debug versionCode:9\n"
                f"package:{PKG} versionCode:2junk\n"
                f"package:{PKG} versionCode:-2\n"
                f"package:{PKG} versionCode:9223372036854775808\n"
                f"package:{PKG} versionCode:2.0\n")
        result = self.helper('tile_global_code', GLOBAL_LIST=rows)
        self.assertEqual((result.returncode, result.stdout), (0, ""))
        self.reset_pm()
        result = self.helper('tile_install "$MODPATH"', GLOBAL_LIST=rows, INSTALL_NO_EFFECT="1")
        self.assertNotEqual(result.returncode, 0, result.stdout)
        self.assertNotIn("已安装", result.stdout)
        self.assert_install_only()

    def test_failed_global_query_discards_plausible_partial_output(self):
        result = self.helper('tile_global_code', GLOBAL_LIST=f"package:{PKG} versionCode:200\n",
                             GLOBAL_LIST_RC="9")
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(result.stdout, "")
        self.assertEqual(self.pm_calls(), [self.global_list_call()])

    def test_unsupported_or_failed_global_query_allows_only_verified_safe_attempt(self):
        errors = ({"GLOBAL_LIST": "Error: Unknown option: -u\n", "GLOBAL_LIST_RC": "2"},
                  {"GLOBAL_LIST": f"package:{PKG} versionCode:200\n", "GLOBAL_LIST_RC": "9"},
                  {"GLOBAL_LIST": "", "GLOBAL_LIST_ERR": f"package:{PKG} versionCode:200\n"})
        for error in errors:
            for effect in (True, False):
                with self.subTest(error=error, effect=effect):
                    self.reset_pm()
                    self.old_marker()
                    out = self.flash(UP, INSTALL_NO_EFFECT="" if effect else "1", **error)
                    self.assertEqual("磁贴 App 已安装" in out, effect)
                    self.assertEqual(self.pending.exists(), not effect)
                    self.assert_install_only()

    def test_unknown_global_version_still_leaves_downgrade_rejection_to_pm(self):
        self.old_marker()
        out = self.flash(UP, OTHER_CODE="200", GLOBAL_LIST="", GLOBAL_LIST_RC="9")
        self.assertNotIn("磁贴 App 已安装", out)
        self.assertTrue(self.pending.exists())
        self.assert_install_only(readback=False)  # simulated pm rejects -r without -d
        self.assertEqual(json.loads((self.fx / "pm-state").read_text())["other"], "200")

    def test_only_other_user_has_same_version_does_not_satisfy_user0(self):
        self.old_marker()
        out = self.flash(UP, OTHER_CODE="2", INSTALL="Failure [not installed for user 0]\n")
        self.assertTrue(self.pending.exists())
        self.assertNotIn("磁贴 App 已安装", out)
        self.assert_install_only(readback=False)

    def test_only_other_user_has_newer_version_never_installs_older_bundle(self):
        self.old_marker()
        out = self.flash(UP, OTHER_CODE="200")
        self.assertTrue(self.pending.exists())
        self.assertNotIn("磁贴 App 已安装", out)
        self.assertEqual(self.pm_calls(), [self.list_call(), self.global_list_call()])
        self.reset_pm()
        result = self.helper('tile_install "$MODPATH"', OTHER_CODE="200")
        self.assertNotEqual(result.returncode, 0)
        self.assertNotIn("已安装", result.stdout)
        self.assertEqual(self.pm_calls(), [self.list_call(), self.global_list_call()])

    def test_same_version_for_other_user_is_restored_from_bundled_apk(self):
        self.old_marker()
        out = self.flash(UP, OTHER_CODE="2")
        self.assertIn("磁贴 App 已安装", out)
        self.assertFalse(self.pending.exists())
        self.assert_install_only()  # no install-existing, -d, -g or cross-user install
        self.assertEqual(json.loads((self.fx / "pm-state").read_text())["other"], "2")

    def test_user0_uninstalled_retained_package_requires_real_verified_install(self):
        for code in ("2", "200"):
            with self.subTest(retained_code=code):
                self.reset_pm()
                result = self.helper('tile_install "$MODPATH"', RETAINED_CODE=code)
                self.assertEqual(result.returncode == 0, code == "2", result.stdout)
                if code == "2":
                    self.assert_install_only()
                else:
                    self.assertEqual(self.pm_calls(), [self.list_call(), self.global_list_call()])

    def test_success_text_without_user0_install_keeps_pending(self):
        self.old_marker()
        out = self.flash(UP, OTHER_CODE="2", INSTALL_NO_EFFECT="1")
        self.assertTrue(self.pending.exists())
        self.assertNotIn("磁贴 App 已安装", out)
        self.assert_install_only()
        self.reset_pm()
        result = self.helper('tile_install "$MODPATH"', OTHER_CODE="2", INSTALL_NO_EFFECT="1")
        self.assertNotEqual(result.returncode, 0)
        self.assertNotIn("已安装", result.stdout)
        self.assert_install_only()

    def test_readback_must_succeed_and_meet_bundled_version(self):
        cases = ({"READBACK": ""},
                 {"READBACK": f"package:{PKG} versionCode:1\n"},
                 {"READBACK": f"package:{PKG} versionCode:200\n", "READBACK_RC": "9"},
                 {"READBACK": f"package:{PKG}.debug versionCode:200\n"})
        for env in cases:
            with self.subTest(env=env):
                self.reset_pm()
                result = self.helper('tile_install "$MODPATH"', **env)
                self.assertNotEqual(result.returncode, 0, result.stdout)
                self.assertNotIn("已安装", result.stdout)
                self.assert_install_only()
                self.reset_pm()
                self.old_marker()
                out = self.flash(UP, **env)
                self.assertTrue(self.pending.exists())
                self.assertNotIn("磁贴 App 已安装", out)

    def test_failed_initial_queries_allow_only_one_non_downgrading_attempt(self):
        for verified in (True, False):
            with self.subTest(verified=verified):
                self.reset_pm()
                result = self.helper('tile_install "$MODPATH"', LIST_RC="9", GLOBAL_LIST_RC="9",
                                     READBACK_RC="0" if verified else "9")
                self.assertEqual(result.returncode == 0, verified, result.stdout)
                self.assert_install_only()

    def test_failed_user0_query_still_respects_known_newer_global_version(self):
        result = self.helper('tile_install "$MODPATH"', LIST_RC="9", OTHER_CODE="200")
        self.assertNotEqual(result.returncode, 0, result.stdout)
        self.assertEqual(self.pm_calls(), [self.list_call(), self.global_list_call()])

    def test_newer_version_observed_after_install_is_not_downgraded(self):
        result = self.helper('tile_install "$MODPATH"', READBACK=f"package:{PKG} versionCode:200\n")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("versionCode 200", result.stdout)
        self.assert_install_only()

    def test_invalid_or_missing_sidecar_does_not_install_unverifiable_version(self):
        for raw in (None, "", "1.2\n", "2147483648\n"):
            with self.subTest(raw=raw):
                self.reset_pm()
                if raw is None:
                    self.version.unlink()
                else:
                    self.version.write_text(raw)
                result = self.helper('tile_install "$MODPATH"')
                self.assertNotEqual(result.returncode, 0, result.stdout)
                self.assertEqual(self.pm_calls(), [])

    def test_version_sidecar_is_one_bounded_decimal_not_digit_scraping(self):
        for raw in ("1.2\n", "v2\n", "3extra", "2\n3\n", "2\n\n", "0\n", "2147483648\n", ""):
            with self.subTest(raw=raw):
                self.version.write_text(raw)
                result = self.helper('tile_bundled_code "$MODPATH"')
                self.assertNotEqual(result.returncode, 0)
                self.assertEqual(result.stdout, "")
        self.version.write_bytes(b"2147483647\r\n")
        result = self.helper('tile_bundled_code "$MODPATH"')
        self.assertEqual((result.returncode, result.stdout), (0, "2147483647\n"))

    def test_install_and_uninstall_need_pm_status_and_terminal_success(self):
        cases = (("Performing Streamed Install\nSuccess\r\n\n", "", "0", True),
                 ("Success\n", "", "3", False), ("Failure [Not Success]\n", "", "0", False),
                 ("Success\nFailure [error]\n", "", "0", False), ("", "Success\n", "0", False),
                 ("", "", "0", False))
        for verb, func in (("INSTALL", 'tile_install "$MODPATH"'), ("UNINSTALL", "tile_uninstall")):
            for out, err, code, success in cases:
                with self.subTest(verb=verb, out=out, err=err, code=code):
                    self.reset_pm()
                    result = self.helper(func, **{verb: out, verb + "_ERR": err, verb + "_RC": code})
                    self.assertEqual(result.returncode == 0, success)
                    if verb == "INSTALL":
                        self.assert_install_only(readback=success)
                        self.assertEqual("已安装" in result.stdout, success)
                    else:
                        self.assertEqual(self.pm_calls(), [["uninstall", PKG]])


if __name__ == "__main__":
    unittest.main(verbosity=2)
