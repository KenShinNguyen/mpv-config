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
CONFIG = ('scripts', 'fonts', 'shaders', 'script-opts', 'mpv.conf', 'profiles.conf', 'input.conf',
          'local.conf.example')
VERSIONS = 'tools/update/versions.txt'  # only in ZIPs, which have no Git history
PERSONAL = {'mpv.conf', 'script-opts/protocol_hook.conf'}


def git(repo, *args):
    return subprocess.check_output(['git', *args], cwd=repo).decode('utf-8').strip('\n')


def revision(repo):
    commit = git(repo, 'rev-parse', 'HEAD')
    return commit + ('+local' if git(repo, 'status', '--porcelain', '--untracked-files=normal') else '')


def digest(data):
    return hashlib.sha256(data).hexdigest()


def text_digest(data):
    # Git may check text out with CRLF, so text is hashed without CR. NUL means binary.
    return digest(data if b'\0' in data else data.replace(b'\r', b''))


def shallow(repo):
    return git(repo, 'rev-parse', '--is-shallow-repository') != 'false'


def released_versions(repo, files):
    """Return {(text_digest, path)} for every version of files reachable from HEAD."""
    files = set(files)
    # --full-history and -m keep versions that only existed on a merged branch.
    log = git(repo, '-c', 'core.quotePath=false', 'log', '-m', '--full-history', '--raw',
              '--no-abbrev', '--no-renames', '--format=', 'HEAD', '--', *CONFIG)
    blobs = set()
    for line in log.splitlines():
        info, path = line.split('\t', 1)
        blob = info.split()[3]
        if path in files and blob.strip('0'):
            blobs.add((blob, path))
    hashes = {}
    ids = sorted({blob for blob, _ in blobs})
    out = subprocess.check_output(['git', 'cat-file', '--batch'], cwd=repo,
                                  input=('\n'.join(ids) + '\n').encode())
    start = 0
    for blob in ids:
        end = out.index(b'\n', start)
        size = int(out[start:end].split()[2])
        hashes[blob] = text_digest(out[end + 1:end + 1 + size])
        start = end + size + 2
    return {(hashes[blob], path) for blob, path in blobs}


def format_versions(versions):
    return ''.join(f'{h}  {f}\n' for h, f in sorted(versions, key=lambda v: v[::-1])).encode()


def known_versions(repo, files):
    """Released versions, from the list in a ZIP or from Git history."""
    bundled = repo / VERSIONS
    if bundled.is_file():
        return {tuple(line.split('  ', 1))
                for line in bundled.read_text(encoding='utf-8').splitlines()}
    if shallow(repo):
        print('Shallow clone: older releases look like local edits. Run git fetch --unshallow.')
    return released_versions(repo, files)


def config_files(repo, platform, tracked=None):
    files = tracked
    if files is None:
        files = git(repo, 'ls-files', '-z', *CONFIG).rstrip('\0').split('\0')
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
