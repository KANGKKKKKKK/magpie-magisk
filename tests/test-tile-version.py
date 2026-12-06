#!/usr/bin/env python3
"""Offline integration tests for the tile versionCode Git-tree gate.

Every case uses a disposable local Git repository: no network, credentials,
repository refs, Android tooling, APKs, or release artifacts are touched.
"""
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
GATE = ROOT / "scripts/ci/check-tile-version.py"
MANIFEST = '''<?xml version="1.0" encoding="utf-8"?>
<manifest xmlns:android="http://schemas.android.com/apk/res/android"
    package="com.ruin.magpie.tile" android:versionCode="{code}"
    android:versionName="{name}">
  <uses-sdk android:minSdkVersion="29" android:targetSdkVersion="37" />
</manifest>
'''


class TileVersionGateTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="tile-version-git-")
        self.addCleanup(self.tmp.cleanup)
        self.repo = Path(self.tmp.name) / "repo"
        self.repo.mkdir()
        self.git("init", "-q")
        self.git("config", "user.name", "Offline Test")
        self.git("config", "user.email", "offline@example.invalid")
        self.put("README.md", "before the tile app existed\n")
        self.commit("pre-tile history")
        self.pre_tile = self.git("rev-parse", "HEAD").stdout.strip()
        self.put("tile-app/AndroidManifest.xml", MANIFEST.format(code=10, name="1.0"))
        self.put("tile-app/src/Tile.java", "class Tile { int state = 1; }\n")
        self.put("tile-app/res/values/strings.xml", "<resources><string name=\"a\">A</string></resources>\n")
        binary_resource = self.repo / "tile-app/res/drawable-hdpi/ic_tile.png"
        binary_resource.parent.mkdir(parents=True)
        binary_resource.write_bytes(b"\x89PNG\r\n\x1a\nfixture")
        self.put("README.md", "initial docs\n")
        self.commit("baseline")

    def git(self, *args, check=True):
        p = subprocess.run(["git", "-C", str(self.repo), *args], text=True,
                           stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        if check and p.returncode:
            self.fail("git command failed: " + p.stderr)
        return p

    def put(self, rel, text):
        path = self.repo / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8")

    def commit(self, message):
        self.git("add", "-A")
        self.git("commit", "-qm", message)

    def gate(self, *args):
        return subprocess.run([sys.executable, str(GATE), "--repo", str(self.repo), *args],
                              text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)

    def tag_baseline(self):
        self.git("tag", "v1.0")

    def release(self, code, tag, state=1):
        self.put("tile-app/AndroidManifest.xml", MANIFEST.format(code=code, name=tag))
        self.put("tile-app/src/Tile.java", f"class Tile {{ int state = {state}; }}\n")
        self.commit("fixture release " + tag)
        self.git("tag", tag)

    def next_version(self, code, state=None):
        self.put("tile-app/AndroidManifest.xml", MANIFEST.format(code=code, name="next"))
        if state is not None:
            self.put("tile-app/src/Tile.java", f"class Tile {{ int state = {state}; }}\n")
        self.commit("candidate update")

    def test_runtime_change_without_bump_fails(self):
        self.tag_baseline()
        self.put("tile-app/src/Tile.java", "class Tile { int state = 2; }\n")
        self.commit("runtime change without bump")
        result = self.gate()
        self.assertNotEqual(result.returncode, 0, result.stdout)
        self.assertIn("必须高于基线", result.stderr)

    def test_runtime_change_with_bump_passes(self):
        self.tag_baseline()
        self.put("tile-app/src/Tile.java", "class Tile { int state = 2; }\n")
        self.put("tile-app/AndroidManifest.xml", MANIFEST.format(code=11, name="1.1"))
        self.commit("runtime change with bump")
        result = self.gate()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("10 → 11", result.stdout)

    def test_documentation_only_does_not_require_bump(self):
        self.tag_baseline()
        self.put("README.md", "docs only changed\n")
        self.commit("documentation only")
        result = self.gate()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("运行时内容未变", result.stdout)

    def test_first_release_without_history_tag_passes(self):
        result = self.gate()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("首次发布", result.stdout)

    def test_explicit_commit_baseline_without_release_tags_is_still_enforced(self):
        baseline = self.git("rev-parse", "HEAD").stdout.strip()
        self.next_version(10, state=2)
        result = self.gate("--base-ref", baseline)
        self.assertNotEqual(result.returncode, 0, result.stdout)
        self.assertIn("必须高于基线", result.stderr)
        self.next_version(11)
        result = self.gate("--base-ref", baseline)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("10 → 11", result.stdout)

    def test_missing_explicit_baseline_fails_closed(self):
        result = self.gate("--base-ref", "refs/heads/not-fetched")
        self.assertNotEqual(result.returncode, 0, result.stdout)
        self.assertIn("基线不可用或缺失", result.stderr)

    def test_current_release_tag_is_excluded_from_baseline(self):
        self.tag_baseline()
        self.put("tile-app/src/Tile.java", "class Tile { int state = 3; }\n")
        self.put("tile-app/AndroidManifest.xml", MANIFEST.format(code=10, name="1.1"))
        self.commit("new release tag with missing bump")
        self.git("tag", "v1.1")
        result = self.gate("--current-tag", "v1.1")
        self.assertNotEqual(result.returncode, 0, result.stdout)
        self.assertIn("基线 v1.0=10", result.stderr)

    def test_new_tag_is_valid_first_release_and_self_tag_is_not_baseline(self):
        self.git("tag", "v1.0")
        result = self.gate("--current-tag", "v1.0")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("没有可用的前序发布 tag", result.stdout)

    def test_ci_rerun_at_existing_tag_uses_same_commit_as_baseline(self):
        self.tag_baseline()
        self.put("tile-app/src/Tile.java", "class Tile { int state = 2; }\n")
        self.commit("already released tile update")
        self.git("tag", "v1.1")
        result = self.gate()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("基线 v1.1", result.stdout)

    def test_metadata_only_downgrade_18_to_17_fails(self):
        self.release(18, "v1.0")
        self.next_version(17)
        for args in ((), ("--base-ref", "v1.0")):
            with self.subTest(args=args):
                result = self.gate(*args)
                self.assertNotEqual(result.returncode, 0, result.stdout)
                self.assertIn("不得降低", result.stderr)
        self.git("tag", "v1.1")
        result = self.gate("--current-tag", "v1.1")
        self.assertNotEqual(result.returncode, 0, result.stdout)

    def test_unchanged_payload_and_code_18_with_new_version_name_passes(self):
        self.release(18, "v1.0")
        self.next_version(18)
        result = self.gate()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("18 → 18", result.stdout)

    def test_metadata_only_legal_bump_passes(self):
        self.release(18, "v1.0")
        self.next_version(19)
        result = self.gate()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("运行时内容未变", result.stdout)
        self.assertIn("18 → 19", result.stdout)

    def test_two_release_downgrade_then_payload_change_cannot_reuse_18(self):
        self.release(18, "v1.0")
        self.release(17, "v1.1")  # bad release already present in imported history
        self.next_version(18, state=2)
        for args in ((), ("--base-ref", "v1.1")):
            with self.subTest(args=args):
                result = self.gate(*args)
                self.assertNotEqual(result.returncode, 0, result.stdout)
                self.assertIn("18", result.stderr)
        self.git("tag", "v1.2")
        result = self.gate("--current-tag", "v1.2")
        self.assertNotEqual(result.returncode, 0, result.stdout)

    def test_preexisting_lowered_baseline_fails_even_without_payload_changes(self):
        self.release(18, "v1.0")
        self.release(17, "v1.1")
        self.put("README.md", "docs only after a historical downgrade\n")
        self.commit("documentation")
        for args in ((), ("--base-ref", "v1.1")):
            with self.subTest(args=args):
                result = self.gate(*args)
                self.assertNotEqual(result.returncode, 0, result.stdout)
                self.assertIn("不得降低", result.stderr)

    def test_metadata_only_recovery_cannot_reuse_high_code_for_different_payload(self):
        self.release(18, "v1.0", state=1)
        self.release(17, "v1.1", state=2)
        self.next_version(18)  # unchanged relative to 17, but incompatible with released 18
        for args in ((), ("--base-ref", "v1.1")):
            with self.subTest(args=args):
                result = self.gate(*args)
                self.assertNotEqual(result.returncode, 0, result.stdout)
                self.assertIn("18", result.stderr)

    def test_same_payload_metadata_only_recovery_can_restore_high_code(self):
        self.release(18, "v1.0")
        self.release(17, "v1.1")
        self.next_version(18)
        result = self.gate()
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_recovery_above_all_released_codes_passes(self):
        self.release(18, "v1.0", state=1)
        self.release(17, "v1.1", state=2)
        self.next_version(19, state=3)
        for args in ((), ("--base-ref", "v1.1")):
            with self.subTest(args=args):
                result = self.gate(*args)
                self.assertEqual(result.returncode, 0, result.stderr)

    def test_multiple_release_series_use_highest_code_not_highest_tag_name(self):
        self.release(24, "v1.9", state=1)
        self.release(18, "v2.0", state=2)
        self.next_version(19, state=3)
        result = self.gate()
        self.assertNotEqual(result.returncode, 0, result.stdout)
        self.assertIn("24", result.stderr)
        self.next_version(25)
        result = self.gate()
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_current_tag_is_excluded_from_historical_high_water_mark(self):
        self.tag_baseline()
        self.next_version(11, state=2)
        self.git("tag", "v1.1")
        result = self.gate("--current-tag", "v1.1")
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_another_tag_on_same_commit_remains_a_valid_rerun_baseline(self):
        self.tag_baseline()
        self.release(10, "v1.1", state=2)
        self.git("tag", "v1.2")
        result = self.gate("--current-tag", "v1.2")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("基线 v1.1", result.stdout)

    def test_unreachable_release_tag_does_not_raise_the_floor(self):
        self.tag_baseline()
        self.next_version(11, state=2)
        # Make a sibling commit/tag with Git plumbing; never checkout a branch.
        self.put("tile-app/AndroidManifest.xml", MANIFEST.format(code=99, name="other series"))
        self.git("add", "-A")
        tree = self.git("write-tree").stdout.strip()
        commit = self.git("commit-tree", tree, "-p", "v1.0", "-m", "unrelated branch").stdout.strip()
        self.git("tag", "v9.0", commit)
        result = self.gate()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("10 → 11", result.stdout)

    def test_prerelease_tag_does_not_raise_the_floor(self):
        self.tag_baseline()
        self.release(99, "v9.0-rc.1")
        self.next_version(11, state=2)
        result = self.gate()
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_pre_tile_release_tags_are_skipped_in_historical_floor(self):
        self.git("tag", "v0.1", self.pre_tile)
        self.tag_baseline()
        self.next_version(11, state=2)
        result = self.gate()
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_present_but_invalid_historical_manifest_is_not_silently_ignored(self):
        self.put("tile-app/AndroidManifest.xml", MANIFEST.format(code="broken", name="bad history"))
        self.commit("invalid historical manifest")
        self.git("tag", "v0.9")
        self.release(10, "v1.0")
        self.next_version(11, state=2)
        result = self.gate()
        self.assertNotEqual(result.returncode, 0, result.stdout)
        self.assertIn("versionCode 无效", result.stderr)

    def test_shallow_checkout_fails_instead_of_skipping_history(self):
        head = self.git("rev-parse", "HEAD").stdout.strip()
        (self.repo / ".git/shallow").write_text(head + "\n", encoding="ascii")
        result = self.gate()
        self.assertNotEqual(result.returncode, 0, result.stdout)
        self.assertIn("shallow checkout", result.stderr)


if __name__ == "__main__":
    suite = unittest.defaultTestLoader.loadTestsFromTestCase(TileVersionGateTest)
    result = unittest.TextTestRunner(verbosity=2).run(suite)
    sys.exit(not result.wasSuccessful())
