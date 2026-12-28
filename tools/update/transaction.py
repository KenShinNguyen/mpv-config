"""Per-file atomic writes with a persistent, resumable undo journal."""
from contextlib import contextmanager
from datetime import datetime, timezone
import json
import os
from pathlib import Path
import re
import stat
import tempfile
from uuid import uuid4

from inventory import digest


def linked(path):
    if path.is_symlink():
        return True
    if os.name == 'nt' and path.exists():
        return bool(path.lstat().st_file_attributes & stat.FILE_ATTRIBUTE_REPARSE_POINT)
    return False


def checked(root, name, *, directory=False):
    parts = name.split('/')
    if (not name or any(p in ('', '.', '..') or '\\' in p or ':' in p for p in parts)
            or name.lower().endswith('.pem') or parts[0] == '.git'):
        raise ValueError('Invalid path: ' + name)
    path = root
    for part in parts:
        path = path / part
        if linked(path):
            raise ValueError(f'Link in managed path: {path}')
    if not directory and path.exists() and not path.is_file():
        raise ValueError(f'Not a regular file: {path}')
    return path


def checksum(path):
    return digest(path.read_bytes()) if path.exists() else None


def write(path, data, mode=0o600):
    path.parent.mkdir(parents=True, exist_ok=True)
    f = tempfile.NamedTemporaryFile(dir=path.parent, delete=False)
    tmp = Path(f.name)
    try:
        with f:
            f.write(data)
            f.flush()
            os.fsync(f.fileno())
        tmp.chmod(mode)
        os.replace(tmp, path)
    finally:
        tmp.unlink(missing_ok=True)


def save(path, obj):
    write(path, json.dumps(obj, indent=2, sort_keys=True).encode())


def read(path):
    return json.loads(path.read_bytes())


class Store:
    def __init__(self, cfg):
        if linked(cfg):
            raise ValueError('Select the real config directory, not a link')
        self.cfg = cfg.resolve()
        if self.cfg in (Path(self.cfg.anchor), Path.home(), Path.home() / '.config'):
            raise ValueError('Select a dedicated mpv configuration directory')
        self.root = self.cfg.with_name('.' + self.cfg.name + '.updates')
        if linked(self.root):
            raise ValueError('Backup directory cannot be a link')
        self.current = checked(self.root, 'current.json')
        self.pending = checked(self.root, 'pending.json')

    @contextmanager
    def lock(self):
        self.root.mkdir(mode=0o700, parents=True, exist_ok=True)
        with checked(self.root, 'lock').open('a+b') as f:
            if os.name == 'nt':
                import msvcrt
                f.seek(0)
                msvcrt.locking(f.fileno(), msvcrt.LK_NBLCK, 1)
            else:
                import fcntl
                fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB)
            yield

    def head(self):
        return read(self.current) if self.current.exists() else None

    def record(self, key):
        if not re.fullmatch(r'\d{8}T\d{6}Z-[a-f0-9]{12}', key):
            raise ValueError('Invalid backup identifier')
        result = read(checked(self.root, key + '/record.json'))
        if result['config'] != str(self.cfg):
            raise ValueError('Backup belongs to a different installation')
        return result

    def install(self, updates, versions, managed, verify):
        key = datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%SZ-') + uuid4().hex[:12]
        directory = self.root / key
        directory.mkdir(mode=0o700)
        entries = {}
        created = set()
        for name, (data, executable, expected) in updates.items():
            dest = checked(self.cfg, name)
            parent = dest.parent
            while parent != self.cfg.parent and not parent.exists():
                created.add(parent.relative_to(self.cfg).as_posix())
                parent = parent.parent
            old = dest.read_bytes() if dest.exists() else None
            if (digest(old) if old is not None else None) != expected:
                raise ValueError(f'File changed while preparing update: {name}')
            mode = stat.S_IMODE(dest.stat().st_mode) & 0o777 if old is not None else 0o600
            if old is not None:
                write(directory / 'before' / name, old)
            entries[name] = {'old': expected, 'new': digest(data), 'mode': mode}
        record = dict(config=str(self.cfg), parent=self.head(), versions=versions,
                      managed=managed, entries=entries, created=sorted(created))
        save(directory / 'record.json', record)
        save(self.pending, key)
        try:
            for name, (data, executable, expected) in updates.items():
                path = checked(self.cfg, name)
                if checksum(path) != expected:
                    raise ValueError(f'File changed during update: {name}')
                write(path, data, 0o700 if executable else entries[name]['mode'])
                if checksum(path) != entries[name]['new']:
                    raise ValueError(f'Failed verification: {name}')
            verify()
            save(self.current, key)
            self.pending.unlink()
        except BaseException:
            self.rollback(True)
            raise
        print('Backup:', directory)

    def rollback(self, apply, before_restore=None):
        interrupted = self.pending.exists()
        key = read(self.pending) if interrupted else self.head()
        if not key:
            raise ValueError('No update to roll back')
        record = self.record(key)
        plan = {}
        # Validate ALL files before restoring any. A partial restore can be retried.
        for name, entry in record['entries'].items():
            path = checked(self.cfg, name)
            now = checksum(path)
            if interrupted and now == entry['old']:
                continue
            if now != entry['new']:
                raise ValueError(f'Changed after update, refusing to overwrite: {path}')
            data = None
            if entry['old'] is not None:
                data = checked(self.root, key + '/before/' + name).read_bytes()
                if digest(data) != entry['old']:
                    raise ValueError('Backup checksum failed: ' + name)
            plan[name] = data
            print('Restore' if data is not None else 'Remove added file', name)
        if apply:
            save(self.pending, key)
            if before_restore:
                before_restore(record)
            for name, data in plan.items():
                dest = checked(self.cfg, name)
                entry = record['entries'][name]
                if checksum(dest) != entry['new']:
                    raise ValueError(f'File changed during restore: {name}')
                if data is None:
                    dest.unlink()
                else:
                    write(dest, data, entry['mode'])
            # Remove only directories we created, and only while still empty.
            for name in sorted(record['created'], key=lambda n: len(Path(n).parts), reverse=True):
                directory = self.cfg if name == '.' else checked(self.cfg, name, directory=True)
                if directory.is_dir() and not any(directory.iterdir()):
                    directory.rmdir()
            save(self.current, record['parent'])
            self.pending.unlink()
            print('Restored previous version:', record['parent'] or 'initial')
