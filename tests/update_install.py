"""Cập nhật bản cài giả lập từ commit a006a1e bằng đúng gói mà package.py tạo ra.

Chạy: python3 tests/update_install.py

Trên Windows, test chạy Update-mpv.cmd với một mpv giả tại D:\\mpv và từ chối chạy
nếu thư mục đó đã có. Trên macOS và Linux, test chạy Update-mpv.command với
Homebrew giả, không chạy bằng root. Cần lịch sử git đầy đủ.
"""
import io
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tarfile
import tempfile
import zipfile

REPO = Path(__file__).resolve().parents[1]
WIN = os.name == 'nt'
BASE = 'a006a1e'
VERSION = 'mpv v0.42.0-269-gafd386480'
CONFIG = ('scripts', 'fonts', 'shaders', 'script-opts', 'mpv.conf', 'profiles.conf', 'input.conf')


def check(ok, message):
    if not ok:
        raise SystemExit('FAIL: ' + message)


def script(path, text):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text('#!/bin/bash\n' + text + '\n')
    path.chmod(0o755)


def build(tmp):
    """Tạo gói và giải nén. Trả về thư mục gói."""
    command = [sys.executable, str(REPO / 'tools/update/package.py')]
    if WIN:
        player = tmp / 'player'
        player.mkdir()
        source = tmp / 'mpv.cs'
        source.write_text('class P{static void Main(){System.Console.WriteLine("%s");}}' % VERSION)
        csc = Path(os.environ['WINDIR'], r'Microsoft.NET\Framework64\v4.0.30319\csc.exe')
        subprocess.run([csc, '/nologo', '/out:%s' % (player / 'mpv.exe'), source], check=True)
        shutil.copy(player / 'mpv.exe', player / 'mpv.com')
        (player / 'd3dcompiler_43.dll').write_bytes(b'new')
        command += ['--player', str(player)]
    subprocess.run(command, cwd=tmp, check=True)
    with zipfile.ZipFile(tmp / ('mpv-Win10.zip' if WIN else 'mpv-M1.zip')) as archive:
        archive.extractall(tmp / 'package')
    return tmp / 'package' if WIN else tmp / 'package/mpv-M1'


def install_base(cfg):
    shutil.rmtree(cfg, ignore_errors=True)
    cfg.mkdir(parents=True)
    data = subprocess.check_output(
        ['git', '-c', 'core.autocrlf=false', 'archive', BASE, *CONFIG], cwd=REPO)
    with tarfile.open(fileobj=io.BytesIO(data)) as archive:
        archive.extractall(cfg)


def update(package, home, cfg, answers):
    """Chạy trình cập nhật. Trả về (output, thư mục sao lưu cấu hình)."""
    if WIN:
        root = cfg.parent
        for name in ('mpv.exe', 'mpv.com', 'd3dcompiler_43.dll'):
            (root / name).write_bytes(b'old')
        for old in root.glob('backup-*'):
            shutil.rmtree(old)
        command, env = ['cmd', '/d', '/c', str(package / 'Update-mpv.cmd')], None
    else:
        fake = home.parent / 'fake'
        script(fake / 'brew', 'case "$1 $2" in "list --formula") echo mpv;; --prefix*) echo "%s";; esac' % fake)
        script(fake / 'bin/mpv', 'echo "%s"' % VERSION)
        script(fake / 'pgrep', 'exit 1')
        script(fake / 'uname', '[[ $1 == -s ]] && echo Darwin || echo arm64')
        path = package / 'Update-mpv.command'
        path.write_text(path.read_text().replace('/opt/homebrew/bin', str(fake)))
        for old in cfg.parent.glob('mpv-update.*'):
            shutil.rmtree(old)
        command = ['/bin/bash', str(path)]
        env = {k: v for k, v in os.environ.items() if k not in ('MPV_HOME', 'XDG_CONFIG_HOME')}
        env['HOME'] = str(home)
        env['PATH'] = str(fake) + os.pathsep + env['PATH']
    # choice.exe chỉ đọc một phím Y, các câu hỏi sau đọc cả dòng.
    keys = 'Y' + ('' if WIN else '\n') + ''.join(a + '\n' for a in answers)
    result = subprocess.run(command, input=keys.encode(), env=env,
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=300)
    output = result.stdout.decode('utf-8', 'replace')
    print(output)
    check(result.returncode == 0 and 'UPDATE OK' in output, 'trình cập nhật báo lỗi')
    if WIN:
        for name in ('mpv.exe', 'mpv.com', 'd3dcompiler_43.dll'):
            check((root / name).read_bytes() == (package / 'player' / name).read_bytes(), name)
        backup, = root.glob('backup-*')
        check((backup / 'player/mpv.exe').read_bytes() == b'old', 'thiếu bản sao mpv.exe')
        return output, backup / 'config'
    work, = cfg.parent.glob('mpv-update.*')
    return output, work / 'backup'


def differing(package, cfg):
    files = (package / 'files.txt').read_text().splitlines()
    return [f for f in files if not (cfg / f).is_file()
            or (cfg / f).read_bytes() != (package / 'config' / f).read_bytes()]


def main():
    if WIN:
        check(not Path(r'D:\mpv').exists(), r'D:\mpv đã có, test không ghi đè bản cài thật')
    with tempfile.TemporaryDirectory() as tmp:
        tmp = Path(tmp).resolve()
        home = tmp / 'home'
        cfg = Path(r'D:\mpv\portable_config') if WIN else home / '.config/mpv'
        package = build(tmp)

        print('== Bản cài a006a1e chưa sửa, một tệp dùng CRLF ==')
        install_base(cfg)
        crlf = (cfg / 'mpv.conf').read_bytes().replace(b'\n', b'\r\n')
        (cfg / 'mpv.conf').write_bytes(crlf)
        changed = differing(package, cfg)
        check('scripts/sub-fallback.lua' in changed, 'bản cài giả lập phải cũ hơn gói')
        output, backup = update(package, home, cfg, [])
        check('[y/N]' not in output, 'hỏi về tệp người dùng chưa sửa')
        check(not differing(package, cfg), 'còn tệp khác gói: %s' % differing(package, cfg))
        check((backup / 'mpv.conf').read_bytes() == crlf, 'thiếu bản sao mpv.conf')
        check((cfg / 'local.conf').read_bytes() == (cfg / 'local.conf.example').read_bytes(),
              'chưa tạo local.conf')

        print('== Từ chối input.conf, đồng ý mpv.conf, thiếu một tệp, có script riêng ==')
        install_base(cfg)
        mine = b'# my own line\n'
        for name in ('input.conf', 'mpv.conf'):
            with open(cfg / name, 'ab') as file:
                file.write(mine)
        kept, replaced = (cfg / 'input.conf').read_bytes(), (cfg / 'mpv.conf').read_bytes()
        (cfg / 'scripts/pip.lua').unlink()
        (cfg / 'scripts/mine.lua').write_bytes(mine)
        (cfg / 'local.conf').write_bytes(mine)
        output, backup = update(package, home, cfg, ['n', 'y'])
        check(output.count('[y/N]') == 2, 'phải hỏi đúng hai tệp')
        check(differing(package, cfg) == ['input.conf'], 'sai tệp: %s' % differing(package, cfg))
        check((cfg / 'input.conf').read_bytes() == kept, 'input.conf tự sửa bị thay đổi')
        check((cfg / 'scripts/mine.lua').read_bytes() == mine, 'script riêng bị thay đổi')
        check((cfg / 'local.conf').read_bytes() == mine, 'local.conf bị ghi đè')
        check((backup / 'mpv.conf').read_bytes() == replaced, 'thiếu bản sao mpv.conf tự sửa')
        if WIN:
            shutil.rmtree(cfg.parent)
    print('PASS')


if __name__ == '__main__':
    main()
