"""Offline checks of the updater, using real files and disposable Git sources."""
import contextlib
import io
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch
import zipfile

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'tools/update'))
import inventory
import manage
import transaction as tx


def put(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data)


class Update(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.base = Path(tmp.name)
        self.store = tx.Store(self.base / 'my mpv')
        self.cfg = self.store.cfg
        self.enterContext(contextlib.redirect_stdout(io.StringIO()))

    def install(self, files, verify=lambda: None):
        updates = {n: (data, False, tx.checksum(self.cfg / n)) for n, data in files.items()}
        with self.store.lock():
            self.store.install(updates, {}, {}, verify)

    def test_chain_and_cleanup(self):
        self.install({'scripts/a.lua': b'one'})
        self.install({'scripts/a.lua': b'two', 'input.conf': b'keys'})
        self.store.rollback(False)
        self.assertEqual((self.cfg / 'scripts/a.lua').read_bytes(), b'two')
        self.store.rollback(True)
        self.assertEqual((self.cfg / 'scripts/a.lua').read_bytes(), b'one')
        self.assertFalse((self.cfg / 'input.conf').exists())
        self.store.rollback(True)
        self.assertFalse(self.cfg.exists())
        self.assertIsNone(self.store.head())

    def test_preserve_existing_and_new_unrelated_files(self):
        put(self.cfg / 'input.conf', b'old')
        key = self.cfg / 'scripts/http-ytproxy/key.pem'
        put(key, b'private')
        self.install({'input.conf': b'new', 'scripts/http-ytproxy/main.lua': b'proxy'})
        put(self.cfg / 'scripts/user.lua', b'user')
        self.assertFalse(list(self.store.root.rglob('*.pem')))
        self.store.rollback(True)
        self.assertEqual((self.cfg / 'input.conf').read_bytes(), b'old')
        self.assertEqual(key.read_bytes(), b'private')
        self.assertEqual((self.cfg / 'scripts/user.lua').read_bytes(), b'user')

    def test_smoke_failure_auto_restores(self):
        put(self.cfg / 'input.conf', b'old')
        with self.assertRaisesRegex(ValueError, 'bad config'):
            self.install({'input.conf': b'new', 'scripts/new.lua': b'x'},
                         self.fail_smoke)
        self.assertEqual((self.cfg / 'input.conf').read_bytes(), b'old')
        self.assertFalse((self.cfg / 'scripts').exists())
        self.assertFalse(self.store.pending.exists())

    @staticmethod
    def fail_smoke():
        raise ValueError('bad config')

    def test_resume_after_interruption(self):
        self.install({'input.conf': b'new', 'scripts/new.lua': b'x'})
        tx.save(self.store.pending, self.store.head())
        (self.cfg / 'input.conf').unlink()
        self.store.rollback(True)
        self.assertFalse(self.cfg.exists())

    def test_modified_after_update_or_corrupted_backup(self):
        put(self.cfg / 'input.conf', b'old')
        self.install({'input.conf': b'new', 'scripts/new.lua': b'x'})
        put(self.cfg / 'scripts/new.lua', b'edited')
        with self.assertRaisesRegex(ValueError, 'Changed after'):
            self.store.rollback(True)
        self.assertEqual((self.cfg / 'input.conf').read_bytes(), b'new')
        put(self.cfg / 'scripts/new.lua', b'x')
        put(self.store.root / self.store.head() / 'before/input.conf', b'corrupt')
        with self.assertRaisesRegex(ValueError, 'checksum'):
            self.store.rollback(True)
        self.assertTrue((self.cfg / 'scripts/new.lua').exists())

    def test_unsafe_paths_and_legacy(self):
        for name in ('../escape', 'scripts/../x', 'C:/mpv', 'key.pem', '/tmp/a', '.git/config'):
            with self.assertRaises(ValueError):
                tx.checked(self.cfg, name)
        put(self.cfg / 'scripts/ytproxy/main.lua', b'old')
        with self.assertRaisesRegex(ValueError, 'ytproxy'):
            manage.plan(self.store, ROOT, {}, False)

    @unittest.skipIf(os.name == 'nt', 'Windows symlinks may require privileges')
    def test_symlink(self):
        self.cfg.mkdir()
        (self.cfg / 'scripts').symlink_to(self.base)
        with self.assertRaisesRegex(ValueError, 'Link'):
            tx.checked(self.cfg, 'scripts/main.lua')

    def test_preview_protection_and_noop(self):
        put(self.cfg / 'mpv.conf', b'personal')
        put(self.cfg / 'script-opts/protocol_hook.conf', b'personal')
        put(self.cfg / 'input.conf', b'local')
        with self.assertRaisesRegex(ValueError, '--replace'):
            manage.plan(self.store, ROOT, {}, False)
        updates, files = manage.plan(self.store, ROOT, {}, True)
        self.assertFalse(self.store.root.exists())
        self.assertFalse(inventory.PERSONAL.intersection(updates))
        with self.store.lock():
            self.store.install(updates, {}, files, lambda: None)
        self.assertFalse(manage.plan(self.store, ROOT, {}, False)[0])
        put(self.cfg / 'input.conf', b'edited')
        with self.assertRaisesRegex(ValueError, '--replace'):
            manage.plan(self.store, ROOT, {}, False)

    def test_released_files_are_not_local_edits(self):
        def old(name):
            # The release before local.conf existed.
            return subprocess.check_output(['git', 'show', 'd45c7dc:' + name], cwd=ROOT)

        names = ('mpv.conf', 'input.conf', 'scripts/reload.lua')
        put(self.cfg / 'mpv.conf', old('mpv.conf').replace(b'\n', b'\r\n'))
        put(self.cfg / 'input.conf', old('input.conf'))
        put(self.cfg / 'scripts/reload.lua', old('scripts/reload.lua'))
        updates, _ = manage.plan(self.store, ROOT, {}, False)
        for name in names:
            self.assertEqual(updates[name][0], (ROOT / name).read_bytes())
        # An edited mpv.conf stays, with a hint when it does not load local.conf.
        out = io.StringIO()
        put(self.cfg / 'mpv.conf', old('mpv.conf') + b'volume=50\n')
        with contextlib.redirect_stdout(out):
            updates, _ = manage.plan(self.store, ROOT, {}, True)
        self.assertNotIn('mpv.conf', updates)
        self.assertIn('does not load local.conf', out.getvalue())
        put(self.cfg / 'mpv.conf', b'volume=50\ninclude="~~/local.conf"\n')
        out.truncate(0)
        with contextlib.redirect_stdout(out):
            manage.plan(self.store, ROOT, {}, True)
        self.assertNotIn('does not load local.conf', out.getvalue())

    def test_compatibility(self):
        config, browser, proxy = [self.base / name for name in inventory.REPOS]
        hook = b'mp.add_hook("on_load", 1, callback)'
        put(config / inventory.HOOK, hook)
        put(config / 'tools/update/compatibility.json', (ROOT / 'tools/update/compatibility.json').read_bytes())
        put(browser / 'mpv' / inventory.HOOK, hook)
        put(browser / '_tests/protocol_hook.sha256', inventory.digest(hook).encode())
        put(browser / 'tools/compatibility.json', b'{"mpv_url":1}')
        for suffix in ('', ' macOS'):
            put(browser / 'userscript' / ('Handlers Helper' + suffix + '.user.js'), b'// @version 1.2.0')
        put(proxy / 'compatibility.json', b'{"stream_open_filename":1}')
        put(proxy / 'main.lua', b'mp.add_hook("on_load", 9, init)')
        with patch.object(inventory, 'revision', return_value='test'):
            self.assertEqual(inventory.compatibility(self.base)['handler_sha256'], inventory.digest(hook))
        put(proxy / 'main.lua', b'mp.add_hook("on_load", 10, init)')
        with self.assertRaisesRegex(ValueError, 'order'):
            inventory.compatibility(self.base)
        put(browser / 'mpv' / inventory.HOOK, b'other')
        with self.assertRaisesRegex(ValueError, 'mismatch'):
            inventory.compatibility(self.base)
        put(proxy / 'compatibility.json', b'{"stream_open_filename":2}')
        with self.assertRaisesRegex(ValueError, 'Incompatible'):
            inventory.compatibility(self.base)

    def test_failed_write_reverts_previous_file(self):
        put(self.cfg / 'input.conf', b'old')
        real_write = tx.write

        def fail_second(path, *args):
            if path == self.cfg / 'profiles.conf':
                raise OSError('no space')
            real_write(path, *args)

        with patch.object(tx, 'write', fail_second), self.assertRaisesRegex(OSError, 'no space'):
            self.install({'input.conf': b'new', 'profiles.conf': b'never'})
        self.assertEqual((self.cfg / 'input.conf').read_bytes(), b'old')
        self.assertFalse(self.store.pending.exists())

    def test_minimum_player_and_running_guard(self):
        with patch.object(subprocess, 'check_output', return_value=b'mpv v0.39.0'):
            with self.assertRaisesRegex(ValueError, '0.40'):
                manage.player_version('mpv', '0.40')
        with patch.object(subprocess, 'check_output', return_value=b'"mpv.exe"'), \
                patch.object(subprocess, 'run', return_value=subprocess.CompletedProcess([], 0)):
            with self.assertRaisesRegex(ValueError, 'Close mpv'):
                manage.require_closed()

    def test_archives(self):
        for name in ('mpv.exe', 'mpv.com', 'd3dcompiler_43.dll'):
            put(self.base / name, b'fixture')
        for win in (False, True):
            cmd = [sys.executable, str(ROOT / 'tools/update/package.py')]
            if win:
                cmd.extend(['--player', str(self.base)])
            output = subprocess.check_output(cmd, cwd=self.base, text=True).strip()
            prefix = '' if win else 'mpv-M1/'
            with zipfile.ZipFile(self.base / output) as z:
                metadata = json.loads(z.read(prefix + 'version.json'))
                installer = 'Update-mpv.cmd' if win else prefix + 'Update-mpv.command'
                script = z.read(installer).decode()
                self.assertIn(metadata['revision'][:10], script)
                self.assertNotIn('@CHANGES@', script)
                lines = z.read(prefix + 'SHA256.txt').decode().splitlines()
                if win:
                    self.assertIn('Count -ne ' + str(len(lines)), script)
                else:
                    self.assertTrue(z.getinfo(installer).external_attr >> 16 & 0o100)
                for line in lines:
                    expected, name = line.split('  ', 1)
                    self.assertEqual(inventory.digest(z.read(prefix + name.replace(chr(92), '/'))), expected)


if __name__ == '__main__':
    unittest.main()
