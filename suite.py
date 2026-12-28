"""FirefoxTweaksVN + mpv-config + mpv-http-ytproxy, v2.0. Preview unless --apply."""
import argparse
from contextlib import ExitStack
import os
from pathlib import Path
import shutil
import subprocess
import sys
from uuid import uuid4

HERE = Path(__file__).resolve().parent
BUNDLED = (HERE / 'mpv-config/tools/update').is_dir()
SOURCES = HERE if BUNDLED else HERE.parent
FF = SOURCES / 'FirefoxTweaksVN'
MPV = SOURCES / 'mpv-config'
PROXY = SOURCES / 'mpv-http-ytproxy'
if not (FF / 'tools/firefox_profiles.py').is_file():
    sys.exit('Missing FirefoxTweaksVN. Extract the complete ZIP or place the three repos side by side.')
sys.path[:0] = [str(MPV / 'tools/update'), str(FF / 'tools')]

import browser
import firefox_profiles as profiles
import inventory
import manage
from transaction import Store, checked, checksum, read


def inputs():
    if not BUNDLED:
        return inventory.compatibility(SOURCES), None
    bundle = read(HERE / 'manifest.json')
    if bundle['version'] != '2.0':
        raise ValueError('Unsupported bundle version')
    for name, expected in bundle['sha256'].items():
        if checksum(checked(HERE, name)) != expected:
            raise ValueError('Missing or changed package file: ' + name)
    files = bundle['config']
    if any('mpv-config/' + name not in bundle['sha256'] for name in files):
        raise ValueError('Incomplete configuration inventory')
    return bundle['sources'], files


def info(versions):
    print('Firefox + mpv 2.0')
    for repo, commit in versions['commits'].items():
        print(repo, commit)
    for name in ('mpv', 'yt-dlp', 'cargo'):
        print(name, shutil.which(name) or 'not in PATH')
    suffix = ' macOS' if sys.platform == 'darwin' else ''
    name = 'Handlers Helper' + suffix
    print(name, versions['userscripts'][name], FF / 'userscript' / (name + '.user.js'))
    print('Presets:', ', '.join(profiles.load(FF)))


def status(store):
    key = read(store.pending) if store.pending.exists() else store.head()
    print('Target:', store.cfg)
    if not key:
        print('No managed installation')
        return None
    record = store.record(key)
    version = record['versions']
    if store.pending.exists():
        print('Interrupted operation. Use rollback.')
    print('Backup:', key, '·', version.get('preset') or version.get('mpv', 'mpv'))
    if version.get('suite'):
        print('Installation ID:', version['suite'])
    if 'mpv' in version:
        binary = 'http-ytproxy.exe' if os.name == 'nt' else 'http-ytproxy'
        proxy = inventory.PROXY
        installed = [checked(store.cfg, proxy + name).is_file() for name in ('main.lua', binary)]
        print('Proxy:', 'installed' if all(installed) else 'incomplete' if any(installed) else 'absent')
    files = record['managed'] or {n: entry['new'] for n, entry in record['entries'].items()}
    for name, expected in files.items():
        if checksum(checked(store.cfg, name)) != expected:
            print('Local difference:', name)
    return version.get('suite')


def restore(apps, apply):
    groups = [status(store) for store in apps.values()]
    if len(groups) > 1 and (not groups[0] or groups[0] != groups[1]):
        raise ValueError('Different update histories. Select one component at a time.')
    # Check mpv before restoring Firefox. Each store also checks before writing.
    if apply and len(apps) == 2:
        apps['mpv'].rollback(False)
    if 'firefox' in apps:
        browser.rollback(apps['firefox'], apply)
    if 'mpv' in apps:
        apps['mpv'].rollback(apply)


def install(args, apps):
    versions, tracked = inputs()
    info(versions)
    change = None
    if 'firefox' in apps:
        change = browser.plan(apps['firefox'], args.preset, profiles.load(FF)[args.preset])
    updates = {}
    if 'mpv' in apps:
        store = apps['mpv']
        player = shutil.which(args.mpv)
        if not player:
            raise ValueError('Supply --mpv PATH to mpv or mpv.com')
        versions['mpv'] = manage.player_version(player, versions['compatibility']['min_mpv'])
        versions['proxy_included'] = args.with_proxy
        proxy = {}
        if args.with_proxy:
            if args.apply:
                proxy = manage.build_proxy(PROXY)
            else:
                print('Proxy binary: build with Cargo --locked on --apply')
                proxy[inventory.PROXY + 'main.lua'] = (PROXY / 'main.lua', False)
        updates, managed = manage.plan(store, MPV, proxy, args.replace, tracked)
        print('mpv files to change:', len(updates))
    if not change and not updates:
        print('No configuration changes.')
        return
    if not args.apply:
        return
    group = uuid4().hex
    if updates:
        manage.require_closed()
        versions['suite'] = group
        store.install(updates, versions, managed, lambda: manage.smoke(player, store.cfg))
    if change:
        try:
            browser.install(apps['firefox'], change, group)
        except BaseException:
            if updates:
                store.rollback(True)
            raise
    print('Done. Keep the backup directories for rollback.')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest='action', required=True)
    sub.add_parser('profiles').add_argument('--ini', type=Path)
    sub.add_parser('check')
    for name in ('install', 'status', 'rollback'):
        cmd = sub.add_parser(name)
        cmd.add_argument('--firefox-profile', type=Path, help='existing profile folder containing prefs.js')
        cmd.add_argument('--config-dir', type=Path, help='mpv configuration folder')
        if name != 'status':
            cmd.add_argument('--apply', action='store_true')
        if name == 'install':
            cmd.add_argument('--preset', choices=profiles.PRESETS)
            cmd.add_argument('--with-proxy', action='store_true')
            cmd.add_argument('--mpv', default='mpv.com' if os.name == 'nt' else 'mpv')
            cmd.add_argument('--replace', action='store_true', help='allow conflicts in managed mpv files only')
    args = parser.parse_args()
    if args.action == 'profiles':
        found = list(profiles.discover(args.ini))
        if not found:
            print('No Firefox profiles found. Use --ini PATH or check about:profiles.')
        for label, path in found:
            print(label, path, sep='\t')
        return
    if args.action == 'check':
        info(inputs()[0])
        return
    apps = {}
    if args.config_dir:
        apps['mpv'] = Store(args.config_dir.expanduser())
    if args.firefox_profile:
        apps['firefox'] = Store(args.firefox_profile.expanduser())
    if not apps:
        parser.error('select --config-dir and/or --firefox-profile')
    if args.action == 'install':
        if bool(args.firefox_profile) != bool(args.preset):
            parser.error('use --firefox-profile and --preset together')
        if (args.with_proxy or args.replace) and not args.config_dir:
            parser.error('--with-proxy and --replace require --config-dir')
    directories = [s.cfg for s in apps.values()]
    if len(directories) == 2 and any(a.is_relative_to(b) for a, b in (directories, directories[::-1])):
        raise ValueError('Choose separate mpv and Firefox directories')
    for name, store in apps.items():
        if args.action == 'status':
            status(store)
            continue
        if name == 'firefox':
            browser.validate_profile(store)
        elif (store.cfg / 'prefs.js').exists():
            raise ValueError('The mpv directory appears to be a Firefox profile')
        if args.action == 'install' and any(store.cfg.is_relative_to(repo) for repo in (FF, MPV, PROXY)):
            raise ValueError('Keep the installation separate from its sources')
        print(name, store.cfg)
    if args.action == 'status':
        return
    with ExitStack() as stack:
        if args.apply:
            if 'firefox' in apps:
                browser.closed()
            if 'mpv' in apps:
                manage.require_closed()
            for store in apps.values():
                stack.enter_context(store.lock())
        else:
            print('PREVIEW (use --apply to write)')
        if args.action == 'rollback':
            restore(apps, args.apply)
        else:
            install(args, apps)


if __name__ == '__main__':
    try:
        main()
    except (ValueError, KeyError, OSError, subprocess.SubprocessError) as exc:
        sys.exit(f'Error: {exc}')
