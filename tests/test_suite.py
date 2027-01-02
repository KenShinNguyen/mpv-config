"""Integration tests. Run with the three repositories checked out side by side."""
from contextlib import redirect_stdout
from io import StringIO
from pathlib import Path
import os
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch
import zipfile

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
if not (ROOT.parent / 'FirefoxTweaksVN/tools/firefox_profiles.py').is_file():
    raise unittest.SkipTest('Requires the sibling FirefoxTweaksVN checkout')
import suite
import build_suite
from suite import browser, profiles, Store


class SuiteTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.store = Store(self.root / 'Firefox profile')
        self.store.cfg.mkdir()
        self.prefs = self.store.cfg / 'prefs.js'
        self.user = self.store.cfg / 'user.js'
        self.original = b'user_pref("personal.key", "test");\r\n'
        self.prefs.write_bytes(self.original)
        self.presets = profiles.load()
        self.enterContext(redirect_stdout(StringIO()))
        self.enterContext(patch.object(browser, 'closed'))
        self.enterContext(patch.object(suite.manage, 'require_closed'))

    def apply(self, name):
        change = browser.plan(self.store, name, self.presets[name])
        with self.store.lock():
            browser.install(self.store, change, 'demo')

    def test_switch_and_restore(self):
        personal = b'user_pref("browser.search.suggest.enabled", true);\r\n' * 2
        self.user.write_bytes(personal)
        self.apply('privacy')
        self.assertEqual(self.user.read_bytes().count(b'browser.search.suggest.enabled'), 2)
        self.assertIsNone(browser.plan(self.store, 'privacy', self.presets['privacy']))
        added = b'user_pref("privacy.globalprivacycontrol.enabled", true);\n'
        self.prefs.write_bytes(self.original + added)
        self.apply('balanced')
        self.assertEqual(self.prefs.read_bytes(), self.original)
        browser.rollback(self.store, True)
        self.assertEqual(self.prefs.read_bytes(), self.original + added)
        browser.rollback(self.store, True)
        self.assertEqual(self.user.read_bytes(), personal)
        self.assertEqual(self.prefs.read_bytes(), self.original)

    def test_preserve_local_prefs_and_restore_omitted_defaults(self):
        self.prefs.write_bytes(self.original + b'user_pref("browser.cache.memory.enable", false);\n')
        self.apply('performance')
        self.prefs.write_bytes(self.original + b'user_pref("browser.cache.memory.capacity", 100);\n')
        browser.rollback(self.store, True)
        self.assertFalse(self.user.exists())
        values = profiles.parse(self.prefs.read_bytes())
        self.assertIs(values['browser.cache.memory.enable'], False)
        self.assertEqual(values['browser.cache.memory.capacity'], 100)

    def test_refuse_concurrent_prefs_change(self):
        with self.store.lock():
            change = browser.plan(self.store, 'balanced', self.presets['balanced'])
            self.prefs.write_bytes(self.original + b'user_pref("added", 1);\n')
            with self.assertRaisesRegex(ValueError, 'changed during installation'):
                browser.install(self.store, change, 'demo')
        self.assertFalse(self.user.exists())

    def test_refuse_modified_user_js(self):
        self.apply('balanced')
        self.user.write_bytes(self.original)
        with self.assertRaisesRegex(ValueError, 'changed since'):
            browser.plan(self.store, 'privacy', self.presets['privacy'])
        with self.assertRaisesRegex(ValueError, 'refusing to overwrite'):
            browser.rollback(self.store, True)
        self.assertEqual(self.user.read_bytes(), self.original)

    def test_preview_and_running_browser(self):
        command = ['suite.py', 'install', '--firefox-profile', str(self.store.cfg), '--preset', 'privacy']
        with patch.object(sys, 'argv', command):
            suite.main()
        self.assertFalse(self.store.root.exists())
        self.assertFalse(self.user.exists())
        browser.closed.side_effect = ValueError('Close Firefox')
        with patch.object(sys, 'argv', command + ['--apply']), self.assertRaisesRegex(ValueError, 'Close Firefox'):
            suite.main()
        self.assertFalse(self.user.exists())

    def test_two_component_failure_undoes_mpv(self):
        config = self.root / 'mpv'
        command = ['suite.py', 'install', '--config-dir', str(config), '--mpv', sys.executable,
                   '--firefox-profile', str(self.store.cfg), '--preset', 'privacy', '--apply']
        self.enterContext(patch.object(suite.manage, 'player_version', return_value='mpv 0.40'))
        self.enterContext(patch.object(suite.manage, 'smoke'))
        self.enterContext(patch.object(browser, 'install', side_effect=OSError('disk full')))
        with patch.object(sys, 'argv', command), self.assertRaisesRegex(OSError, 'disk full'):
            suite.main()
        self.assertFalse(config.exists())
        self.assertIsNone(Store(config).head())
        self.assertFalse(self.user.exists())

    def test_bundle_runs_without_git_and_detects_changes(self):
        self.enterContext(patch.dict(os.environ, SUITE_VERSION='9.8'))
        archive = self.root / 'suite.zip'
        build_suite.build(archive)
        with zipfile.ZipFile(archive) as z:
            for name in z.namelist():
                self.assertFalse(name.endswith(('.pem', '.log', 'prefs.js', '.pyc')))
            z.extractall(self.root)
        bundle = self.root / 'Firefox-mpv-9.8'
        for name, prefs in self.presets.items():
            self.assertEqual(profiles.parse((bundle / 'presets' / name / 'user.js').read_bytes()), prefs)
        # The ZIP has no Git history, so it carries the list of released files.
        released = suite.inventory.known_versions(bundle / 'mpv-config', [])
        old = subprocess.check_output(['git', 'show', 'd45c7dc:mpv.conf'], cwd=ROOT)
        self.assertIn((suite.inventory.text_digest(old), 'mpv.conf'), released)
        command = [sys.executable, 'suite.py', 'check']
        checked = subprocess.run(command, cwd=bundle, check=True, capture_output=True)
        self.assertIn(b'Firefox + mpv 9.8', checked.stdout)
        (bundle / 'mpv-config/input.conf').write_bytes(b'changed')
        failed = subprocess.run(command, cwd=bundle, capture_output=True)
        self.assertNotEqual(failed.returncode, 0)
        self.assertIn(b'changed package file', failed.stderr)


if __name__ == '__main__':
    unittest.main()
