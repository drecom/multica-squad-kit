"""Scan distributed paths and content without disclosing matched terms."""
import argparse
import os
import re
import subprocess
import sys
from pathlib import Path

UUID = re.compile(r'[\da-f]{8}-[\da-f]{4}-[\da-f]{4}-[\da-f]{4}-[\da-f]{12}', re.I)
MAX_BLOB_BYTES = 16 * 1024 * 1024
MAX_TREE_BYTES = 128 * 1024 * 1024


def read_patterns(source):
    words = [line.strip().casefold() for line in source.read_text().splitlines() if line.strip()]
    if not words:
        raise ValueError('一覧が空です')
    # Short alphabetic terms denote names, not fragments inside ordinary words.
    return [
        re.compile(r'(?<![a-z])' + re.escape(word) + r'(?![a-z])')
        if word.isascii() and word.isalpha() and len(word) <= 3
        else re.compile(re.escape(word))
        for word in words
    ]


def count_matches(entries, patterns):
    count = 0
    for name, data, supported in entries:
        if not supported:
            count += 1
            continue
        name_folded = name.casefold()
        if any(pattern.search(name_folded) for pattern in patterns):
            count += 1
        elif data is not None:
            content = data.decode('utf-8', errors='replace').casefold()
            if UUID.search(name) or UUID.search(content) or any(pattern.search(content) for pattern in patterns):
                count += 1
    return count


def filesystem_entries(root):
    for path in root.rglob('*'):
        relative = path.relative_to(root)
        if relative.parts[0] in ('.git', 'tmp'):
            continue
        if path.is_symlink():
            yield str(relative), None, False
        elif path.is_file():
            yield str(relative), path.read_bytes(), True
        else:
            yield str(relative), None, True


def git_entries(root, commit):
    if not re.fullmatch(r'[0-9a-f]{40}', commit):
        raise ValueError('コミットの SHA が違います')
    git = ['git', '--git-dir', str(root), '--no-replace-objects']
    entries = subprocess.check_output(
        [*git, 'ls-tree', '-r', '-t', '-l', '-z', commit], stderr=subprocess.DEVNULL
    )
    total = 0
    for entry in entries.split(b'\0')[:-1]:
        header, name = entry.split(b'\t', 1)
        mode, kind, oid, size = header.split()
        name = os.fsdecode(name)
        if kind == b'tree':
            yield name, None, True
        elif kind != b'blob' or mode not in (b'100644', b'100755'):
            yield name, None, False
        else:
            length = int(size)
            total += length
            if length > MAX_BLOB_BYTES or total > MAX_TREE_BYTES:
                raise ValueError('検査対象がサイズの上限を超えています')
            data = subprocess.check_output(
                [*git, 'cat-file', 'blob', oid.decode('ascii')], stderr=subprocess.DEVNULL
            )
            yield name, data, True


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--public', action='store_true')
    parser.add_argument('--commit', help='Scan Git objects by SHA without checking out the tree')
    parser.add_argument('root', type=Path)
    parser.add_argument('source', type=Path, nargs='?')
    args = parser.parse_args()
    root = args.root.resolve()
    patterns = []
    try:
        if not args.public:
            if args.source is None:
                parser.error('禁止語の一覧ファイルを指定してください')
            source = args.source.resolve()
            if source.is_relative_to(root) and not source.is_relative_to(root / 'tmp'):
                raise ValueError('一覧ファイルは原本の外か tmp に置いてください')
            patterns = read_patterns(source)
        entries = git_entries(root, args.commit) if args.commit else filesystem_entries(root)
        count = count_matches(entries, patterns)
    except (OSError, subprocess.CalledProcessError):
        print('FAIL content: 検査対象か一覧を読み取れません', file=sys.stderr)
        return 2
    except ValueError as error:
        # A malformed Git record or encoding error can have input in its exception.
        if args.commit:
            print('FAIL content: 一覧か Git の検査対象が無効です', file=sys.stderr)
            return 2
        if type(error) is not ValueError:
            print('FAIL content: 一覧を読み取れません', file=sys.stderr)
            return 2
        print(f'FAIL content: {error}', file=sys.stderr)
        return 1
    if count:
        outcome = '混入を検出しました' if args.commit else f'混入 {count} 件（検出した値は表示しません）'
        print(f'FAIL content: {outcome}', file=sys.stderr)
        return 1
    if args.public:
        print('PASS content: 公開の検査で混入 0 件（秘密の語は見ていない）')
    else:
        print('PASS content: 混入 0 件')
    return 0


if __name__ == '__main__':
    sys.exit(main())
