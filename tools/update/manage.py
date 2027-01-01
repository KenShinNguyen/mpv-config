"""Check the three checkouts and safely update or restore a local mpv config."""
import argparse
from contextlib import nullcontext
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

from inventory import (ROOT, REPOS, PROXY, PERSONAL, compatibility, config_files, digest,
                       known_versions, text_digest)
from transaction import Store, checked, checksum


def fetch(root):
    for repo in REPOS:
        # mpv-config needs its history to recognise files from older releases.
        depth = [] if repo == 'mpv-config' else ['--depth=1']
        subprocess.run(['git', 'clone', *depth,
                        f'https://github.com/KenShinNguyen/{repo}.git', str(root / repo)],
                       check=True, timeout=300)


def require_closed():
    if os.name == 'nt':
        output = subprocess.check_output(['tasklist', '/FI', 'IMAGENAME eq mpv.exe', '/FO', 'CSV'])
        running = b'"mpv.exe"' in output.lower()
    else:
        status = subprocess.run(['pgrep', '-x', 'mpv'], stdout=subprocess.DEVNULL).returncode
        if status not in (0, 1):
            raise ValueError('Cannot check for running mpv processes')
        running = status == 0
    if running:
        raise ValueError('Close mpv before applying changes')


def player_version(player, minimum):
    output = subprocess.check_output([player, '--no-config', '--version'], timeout=15)
    match = re.match(rb'mpv v?(\d+)\.(\d+)', output)
    if not match or tuple(map(int, match.groups())) < tuple(map(int, minimum.split('.'))):
        raise ValueError(f'Requires mpv {minimum} or newer')
    return output.splitlines()[0].decode()


def smoke(player, cfg):
    result = subprocess.run([player, '--config-dir=' + str(cfg), '--load-scripts=no',
                             '--vo=null', '--ao=null', '--keep-open=no', '--frames=1',
                             'av://lavfi:testsrc'], env=dict(os.environ, MPV_HOME=str(cfg)),
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=30)
    if result.returncode or re.search(rb'Error (parsing (option|config file)|setting option)', result.stdout, re.I):
        raise ValueError('mpv configuration check failed')


def build_proxy(repo):
    exe = 'http-ytproxy' + ('.exe' if os.name == 'nt' else '')
    target = repo / 'target'
    subprocess.run(['cargo', 'build', '--release', '--locked', '--target-dir', str(target)],
                   cwd=repo, check=True)
    binary = target / 'release' / exe
    if b'--generate-ca' not in subprocess.check_output([str(binary), '--help'], timeout=15):
        raise ValueError('Unexpected proxy build')
    return {PROXY + 'main.lua': (repo / 'main.lua', False), PROXY + exe: (binary, True)}


def plan(store, repo, proxy, replace, tracked=None):
    cfg = store.cfg
    if store.pending.exists():
        raise ValueError('Interrupted update. Run rollback --apply first.')
    if checked(cfg, 'scripts/ytproxy/main.lua').exists():
        raise ValueError('Move scripts/ytproxy outside scripts before updating')
    if cfg.exists() and (not cfg.is_dir() or (any(cfg.iterdir()) and
            not any((cfg / f).is_file() for f in ('mpv.conf', 'input.conf', 'profiles.conf'))
            and not (cfg / 'scripts').is_dir())):
        raise ValueError('Target must be empty or an mpv configuration')
    files, changes = config_files(repo, sys.platform, tracked)
    candidates = {name: (repo / name, name.startswith('scripts/uosc/bin/')) for name in files}
    if 'local.conf.example' in candidates and not checked(cfg, 'local.conf').exists():
        candidates['local.conf'] = candidates['local.conf.example']
    candidates.update(proxy)
    head = store.head()
    managed = store.record(head)['managed'] if head else {}
    released = known_versions(repo, files)
    updates, conflicts = {}, []
    for name, (src, executable) in candidates.items():
        dest = checked(cfg, name)
        old = checksum(dest)
        data = src.read_bytes()
        new = digest(data)
        if old != new:
            if (old is not None and old != managed.get(name)
                    and (text_digest(dest.read_bytes()), name) not in released):
                # Neither installed by us nor any released version: a local edit.
                if name in PERSONAL:
                    print('Keep your', name)
                    continue
                if name not in changes and name not in proxy and name not in managed:
                    print('Keep local', name)
                    continue
                if not replace:
                    conflicts.append(name)
                    continue
            print('Add' if old is None else 'Replace', name)
            updates[name] = (data, executable, old)
        managed[name] = new
    conf = checked(cfg, 'mpv.conf')
    if 'mpv.conf' not in updates and conf.exists() and not re.search(
            rb'(?m)^[ \t]*(?:--)?include[ \t]*=.*local\.conf', conf.read_bytes()):
        print('Warning: your mpv.conf does not load local.conf. Add this as its last line:')
        print('  include="~~/local.conf"')
    if conflicts:
        raise ValueError('Review local changes before using --replace: ' + ', '.join(conflicts))
    return updates, managed


def update(args, store, sources, versions):
    if any((sources / name).resolve() == store.cfg for name in REPOS):
        raise ValueError('Use separate source checkouts or --latest')
    player = shutil.which(args.mpv)
    if not player:
        raise ValueError('mpv not found. Supply --mpv PATH')
    versions['mpv'] = player_version(player, versions['compatibility']['min_mpv'])
    print(versions['mpv'])
    proxy = {}
    if args.with_proxy:
        if args.apply:
            proxy = build_proxy(sources / 'mpv-http-ytproxy')
        else:
            proxy[PROXY + 'main.lua'] = (sources / 'mpv-http-ytproxy/main.lua', False)
            print('Proxy binary: build with Cargo and compare on --apply (excluded from preview count)')
    versions['proxy_included'] = bool(proxy)
    updates, managed = plan(store, sources / 'mpv-config', proxy, args.replace)
    print('Changed files:', len(updates))
    if updates and args.apply:
        require_closed()
        store.install(updates, versions, managed, lambda: smoke(player, store.cfg))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest='command', required=True)
    check = commands.add_parser('check', help='check source compatibility only')
    install = commands.add_parser('update', help='preview or apply changes')
    history = commands.add_parser('history', help='list current version and rollback chain')
    rollback = commands.add_parser('rollback', help='undo last update or recover interrupted writes')
    for command in (check, install):
        group = command.add_mutually_exclusive_group()
        group.add_argument('--sources', type=Path, default=ROOT.parent, help='parent of the 3 checkouts')
        group.add_argument('--latest', action='store_true', help='clone the three default branches temporarily')
    for command in (install, history, rollback):
        command.add_argument('--config-dir', type=Path, required=True)
    for command in (install, rollback):
        command.add_argument('--apply', action='store_true', help='write changes (default: preview)')
    install.add_argument('--mpv', default='mpv', help='mpv executable')
    install.add_argument('--with-proxy', action='store_true', help='also build and install ytproxy')
    install.add_argument('--replace', action='store_true', help='permit replacing conflicting managed files')
    args = parser.parse_args()
    if args.command != 'check':
        store = Store(args.config_dir.expanduser())
        print('Target:', store.cfg)
        if args.command == 'history':
            if store.pending.exists():
                print('Pending recovery:', store.pending.read_text())
            key = store.head()
            seen = set()
            while key:
                if key in seen:
                    raise ValueError('Invalid backup chain')
                seen.add(key)
                record = store.record(key)
                print(key, json.dumps(record['versions'], indent=2))
                key = record['parent']
            return
        if args.apply:
            require_closed()
        else:
            print('PREVIEW (use --apply to write)')
        if args.command == 'rollback':
            with store.lock() if args.apply else nullcontext():
                store.rollback(args.apply)
            return
    with tempfile.TemporaryDirectory() if args.latest else nullcontext() as tmp:
        sources = Path(tmp) if args.latest else args.sources.resolve()
        if args.latest:
            fetch(sources)
        versions = compatibility(sources)
        print(json.dumps(versions, indent=2))
        if args.command == 'update':
            with store.lock() if args.apply else nullcontext():
                update(args, store, sources, versions)


if __name__ == '__main__':
    try:
        main()
    except (ValueError, KeyError, OSError, subprocess.SubprocessError) as exc:
        sys.exit(f'Error: {exc}')
