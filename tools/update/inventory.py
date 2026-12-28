"""Shared input selection for ZIPs and the cross-platform updater."""
import hashlib
import json
from pathlib import Path
import re
import subprocess

ROOT = Path(__file__).resolve().parents[2]
REPOS = ('mpv-config', 'FirefoxTweaksVN', 'mpv-http-ytproxy')
HOOK = 'scripts/protocol_hook.lua'
PROXY = 'scripts/http-ytproxy/'
PERSONAL = {'mpv.conf', 'script-opts/protocol_hook.conf'}


def git(repo, *args):
    return subprocess.check_output(['git', *args], cwd=repo).decode('utf-8').strip('\n')


def revision(repo):
    commit = git(repo, 'rev-parse', 'HEAD')
    return commit + ('+local' if git(repo, 'status', '--porcelain', '--untracked-files=normal') else '')


def digest(data):
    return hashlib.sha256(data).hexdigest()


def config_files(repo, platform, tracked=None):
    files = tracked
    if files is None:
        files = git(repo, 'ls-files', '-z', 'scripts', 'fonts', 'shaders', 'script-opts',
                    'mpv.conf', 'profiles.conf', 'input.conf', 'local.conf.example').rstrip('\0').split('\0')
    ziggy = 'ziggy-' + {'win32': 'windows.exe', 'darwin': 'darwin', 'linux': 'linux'}[platform]
    files = [f for f in files if not f.startswith('scripts/uosc/bin/ziggy-') or f.endswith('/' + ziggy)]
    for f in files:
        if (not f or f.startswith((PROXY, 'scripts/ytproxy/')) or f.endswith('.pem')
                or (repo / f).is_symlink() or not (repo / f).is_file()):
            raise ValueError(f'Invalid configuration file: {f}')
    changes = (repo / 'tools/update/changes.txt').read_text().splitlines()
    if (not set(changes) <= set(files) or len(set(changes)) != len(changes)
            or PERSONAL.intersection(changes) or HOOK not in changes):
        raise ValueError('Invalid tools/update/changes.txt')
    return files, changes


def compatibility(sources):
    config, firefox, proxy = [sources / name for name in REPOS]
    contract = json.loads((config / 'tools/update/compatibility.json').read_text())
    browser = json.loads((firefox / 'tools/compatibility.json').read_text())
    transport = json.loads((proxy / 'compatibility.json').read_text())
    if (contract['mpv_url'] != browser['mpv_url'] or
            contract['stream_open_filename'] != transport['stream_open_filename']):
        raise ValueError('Incompatible mpv:// or stream-open-filename API')
    handler = (config / HOOK).read_bytes().replace(b'\r\n', b'\n')
    snapshot = (firefox / 'mpv' / HOOK).read_bytes().replace(b'\r\n', b'\n')
    checksum = (firefox / '_tests/protocol_hook.sha256').read_text().strip()
    if handler != snapshot or digest(handler) != checksum:
        raise ValueError('Handler mismatch. Sync FirefoxTweaksVN from mpv-config first.')
    # The handler must resolve the wrapper before the proxy and mpv's ytdl_hook.
    def priority(lua):
        hook = re.search(rb'(?m)^mp\.add_hook\(\s*["\x27]on_load["\x27]\s*,\s*(\d+)', lua)
        if not hook:
            raise ValueError('Missing on_load hook')
        return int(hook[1])

    if not priority(handler) < priority((proxy / 'main.lua').read_bytes()) < 10:
        raise ValueError('Invalid mpv hook order')
    versions = {}
    for suffix in ('', ' macOS'):
        name = 'Handlers Helper' + suffix
        script = (firefox / 'userscript' / (name + '.user.js')).read_text(encoding='utf-8')
        version = re.search(r'^//\s+@version\s+([\d.]+)\s*$', script, re.M)
        if not version:
            raise ValueError('Missing @version: ' + name)
        versions[name] = version[1]
    if len(set(versions.values())) != 1:
        raise ValueError('Handlers Helper editions have different versions')
    return {'commits': {name: revision(sources / name) for name in REPOS},
            'compatibility': contract, 'userscripts': versions, 'handler_sha256': checksum}
