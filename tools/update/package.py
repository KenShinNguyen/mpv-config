"""Build the macOS package or supply --player DIR for Windows x64."""
import argparse
import hashlib
import json
from inventory import config_files, format_versions, released_versions, revision, shallow, text_digest
from pathlib import Path
import zipfile

here = Path(__file__).resolve().parent
root = here.parents[1]

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--player', type=Path, help='Extracted Shinchiro build from README-Win10.txt')
player = parser.parse_args().player
win = player is not None
if shallow(root):
    parser.error('full Git history is required, run: git fetch --unshallow')
files, changes = config_files(root, 'win32' if win else 'darwin')
data = {'config/' + f: (root / f).read_bytes() for f in files}
versions = released_versions(root, files) | {(text_digest(data['config/' + f]), f) for f in files}
data['files.txt'] = ('\n'.join(files) + '\n').encode()
data['versions.txt'] = format_versions(versions)
if win:
    data['update-config.ps1'] = (here / 'update-config.ps1').read_bytes()
    for name in ('mpv.exe', 'mpv.com', 'd3dcompiler_43.dll'):
        data['player/' + name] = (player / name).read_bytes()

full_revision = revision(root)
commit = full_revision[:10] + ('+local' if full_revision.endswith('+local') else '')
metadata = {'revision': full_revision, 'changes': changes, 'config_files': len(files),
            'compatibility': json.loads((here / 'compatibility.json').read_text())}
data['version.json'] = (json.dumps(metadata, indent=2) + '\n').encode()
separator = '\\' if win else '/'
manifest = ''.join(hashlib.sha256(content).hexdigest() + '  ' +
                   name.replace('/', separator) + '\n' for name, content in data.items())
prefix = '' if win else 'mpv-M1/'
output = 'mpv-Win10.zip' if win else 'mpv-M1.zip'
with zipfile.ZipFile(output, 'x', zipfile.ZIP_DEFLATED) as archive:
    for name, content in data.items():
        archive.writestr(prefix + name, content)
    archive.writestr(prefix + 'SHA256.txt', manifest)
    archive.write(root / 'README.md', prefix + 'README-config.md')
    if win:
        for name in ('Update-mpv.cmd', 'README-Win10.txt'):
            text = (here / name).read_text(encoding='utf-8')
            text = text.replace('Count -lt 14', 'Count -ne ' + str(len(data)))
            text = text.replace('@COMMIT@', commit)
            archive.writestr(name, text.replace('\n', '\r\n').encode())
    else:
        entry = zipfile.ZipInfo(prefix + 'Update-mpv.command')
        entry.create_system = 3
        entry.external_attr = 0o100755 << 16
        script = (here / 'Update-mpv.command').read_text(encoding='utf-8')
        archive.writestr(entry, script.replace('@COMMIT@', commit).encode())
print(output)
