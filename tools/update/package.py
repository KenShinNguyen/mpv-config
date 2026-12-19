"""Build the macOS package or supply --player DIR for Windows x64."""
import argparse
import hashlib
from pathlib import Path
import subprocess
import zipfile

here = Path(__file__).resolve().parent
root = here.parents[1]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--player', type=Path, help='Extracted Shinchiro build from README-Win10.txt')
player = parser.parse_args().player
win = player is not None
files = subprocess.check_output([
    'git', 'ls-files', 'scripts', 'fonts', 'shaders', 'script-opts',
    'mpv.conf', 'profiles.conf', 'input.conf'
], cwd=root, text=True).splitlines()
skip = ('ziggy-linux', 'ziggy-darwin' if win else 'ziggy-windows.exe')
files = [f for f in files if not f.endswith(skip)]
changes = (here / 'changes.txt').read_text().splitlines()
if not set(changes).issubset(files):
    raise ValueError('Missing required configuration files')
data = {'config/' + f: (root / f).read_bytes() for f in files}
if win:
    for name in ('mpv.exe', 'mpv.com', 'd3dcompiler_43.dll'):
        data['player/' + name] = (player / name).read_bytes()
    for name in changes:
        data['changes/' + name] = data['config/' + name]
else:
    data['files.txt'] = ('\n'.join(files) + '\n').encode()
    data['changes.txt'] = (here / 'changes.txt').read_bytes()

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
            archive.writestr(name, text.replace('\n', '\r\n').encode())
    else:
        archive.write(here / 'Update-mpv.command', prefix + 'Update-mpv.command')
print(output)
