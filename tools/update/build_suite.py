"""Assemble one source-based installer for Linux, Windows and macOS."""
import argparse
import json
import os
from pathlib import Path
import re
import sys
import zipfile

from inventory import (ROOT, VERSIONS, compatibility, config_files, digest, format_versions,
                       released_versions, shallow, text_digest)
from transaction import checked

SOURCES = ROOT.parent
FF = SOURCES / 'FirefoxTweaksVN'
PROXY = SOURCES / 'mpv-http-ytproxy'
sys.path.insert(0, str(FF / 'tools'))
import firefox_profiles


def build(output):
    # The release workflow sets this from the tag.
    version = os.environ.get('SUITE_VERSION') or 'dev'
    if not re.fullmatch(r'[0-9A-Za-z][0-9A-Za-z.-]*', version):
        raise ValueError('Invalid version: ' + version)
    if shallow(ROOT):
        raise ValueError('Full Git history is required, run: git fetch --unshallow')
    versions = compatibility(SOURCES)
    presets = firefox_profiles.load(FF)
    config = sorted(set().union(*(config_files(ROOT, platform)[0]
                                  for platform in ('darwin', 'win32', 'linux'))))
    data = {'suite.py': (ROOT / 'suite.py').read_bytes(),
            'README.md': (ROOT / 'SUITE.md').read_bytes()}

    def include(repo, names):
        for name in names:
            data[repo.name + '/' + name] = checked(repo, name).read_bytes()

    licenses = sorted('licenses/' + path.name for path in (ROOT / 'licenses').iterdir())
    include(ROOT, config + licenses + ['LICENSE', 'THIRD_PARTY.md', 'README.md', 'SUITE.md', 'tools/update/changes.txt', 'tools/update/compatibility.json',
                           'tools/update/transaction.py', 'tools/update/inventory.py',
                           'tools/update/manage.py', 'tools/update/browser.py',
                           'docs/playback-dashboard.png'])
    data[ROOT.name + '/' + VERSIONS] = format_versions(
        released_versions(ROOT, config) | {(text_digest((ROOT / f).read_bytes()), f) for f in config})
    include(FF, ['LICENSE', 'firefox/presets.json', 'tools/firefox_profiles.py', 'mpv/README.md',
                 'mpv/scripts/protocol_hook.lua', 'mpv/script-opts/protocol_hook.conf',
                 'tools/compatibility.json', 'userscript/Handlers Helper.user.js',
                 'userscript/Handlers Helper macOS.user.js', 'userscript/Handlers Helper.md'])
    for name, prefs in presets.items():
        data['presets/' + name + '/user.js'] = firefox_profiles.render(name, prefs)
    include(PROXY, ['LICENSE', 'README.md', 'Cargo.toml', 'Cargo.lock', 'compatibility.json',
                    'main.lua', 'benchmark.py', 'tests/measure-hls.lua', 'Compare-HLS-M1.command',
                    'src/main.rs', 'src/adaptive.rs', 'src/dash.rs', 'src/hls.rs'])
    manifest = {'version': version, 'sources': versions, 'config': config,
                'sha256': {name: digest(content) for name, content in data.items()}}
    data['manifest.json'] = (json.dumps(manifest, indent=2, sort_keys=True) + '\n').encode()
    with zipfile.ZipFile(output, 'x', compression=zipfile.ZIP_DEFLATED) as archive:
        for name, content in sorted(data.items()):
            entry = zipfile.ZipInfo(f'Firefox-mpv-{version}/' + name)
            entry.create_system = 3
            entry.external_attr = (0o100755 if name.endswith('.command') else 0o100644) << 16
            archive.writestr(entry, content, compress_type=zipfile.ZIP_DEFLATED)
    print(digest(output.read_bytes()), output)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('output', type=Path)
    build(parser.parse_args().output)
