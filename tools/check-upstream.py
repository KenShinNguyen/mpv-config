#!/usr/bin/env python3
"""Báo khi bản gốc của các script và shader đi kèm thay đổi so với lần xem gần nhất.

Chạy: python3 tools/check-upstream.py            in Markdown nếu có thay đổi
      python3 tools/check-upstream.py --update   ghi nhận bản gốc hiện tại là đã xem

tools/upstream.json lưu địa chỉ bản gốc và giá trị đã xem: số phiên bản nếu có
"version" (biểu thức chính quy), nếu không thì SHA-256 của tệp. Nhiều tệp trong
repo đã được sửa riêng, nên chỉ báo bản gốc thay đổi, không tự cập nhật.
Exit code 1 nếu có bản gốc không đọc được.
"""
from concurrent.futures import ThreadPoolExecutor
import hashlib
import json
from pathlib import Path
import re
import sys
import urllib.request

LIST = Path(__file__).resolve().parent / 'upstream.json'


def current(item):
    try:
        request = urllib.request.Request(item['url'], headers={'User-Agent': 'check-upstream'})
        with urllib.request.urlopen(request, timeout=30) as response:
            data = response.read()
        if 'version' not in item:
            return hashlib.sha256(data.replace(b'\r', b'')).hexdigest(), None
        match = re.search(item['version'], data.decode('utf-8'), re.M)
        return (match[1], None) if match else (None, 'không tìm thấy số phiên bản')
    except (OSError, UnicodeDecodeError) as error:
        return None, str(error)


def main():
    items = json.loads(LIST.read_text(encoding='utf-8'))
    with ThreadPoolExecutor(8) as pool:
        results = list(pool.map(current, items.values()))
    lines, failed = [], False
    for (name, item), (value, error) in zip(items.items(), results):
        if error:
            failed = True
            print(f"{name}: không kiểm tra được {item['url']}: {error}", file=sys.stderr)
        elif value != item.get('seen'):
            change = f": {item['seen']} → **{value}**" if 'version' in item and 'seen' in item else ''
            lines.append(f"- `{name}`{change} ([trang gốc]({item['page']}))")
            item['seen'] = value
    if '--update' in sys.argv[1:]:
        LIST.write_text(json.dumps(items, indent=2, ensure_ascii=False) + '\n', encoding='utf-8')
        print(f'Đã ghi nhận {len(lines)} thay đổi')
    elif lines:
        print('Bản gốc của các tệp sau đã thay đổi:\n')
        print('\n'.join(lines))
        print('\nXem thay đổi nào đáng lấy, rồi chạy `python3 tools/check-upstream.py --update` '
              'và commit `tools/upstream.json`.')
    return failed


if __name__ == '__main__':
    sys.exit(main())
