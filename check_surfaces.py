#!/usr/bin/env python3
"""Check every public surface that names a build against the release it points at.

One command, no browser, exits non-zero on any failed assertion, prints one line
per surface. The build number, sizes and hashes are read from the release's own
receipt, so the same command works for build 68 without an edit:

    ./check_surfaces.py --build 67

    ./check_surfaces.py --build 68 --version 2.0.0 --release sunjinoo/ryxo-downloads

What it asserts, per surface:
  1. the build number it names is the build just cut, and the previous build is
     not named as the current one anywhere a reader would take it as current;
  2. every byte count and sha256 it prints equals the release receipt;
  3. every download link it carries returns 200 with a content-length equal to
     the size printed beside it (or, where no size is printed, to the receipt).

It cannot check whether the words around the numbers are true. That stays with
whoever writes them.
"""

import argparse
import json
import os
import re
import sys
import urllib.error
import urllib.request

UA = {'User-Agent': 'ryxo-surface-check/1.0'}


def get(url, head=False, timeout=30):
    req = urllib.request.Request(url, headers=UA, method='HEAD' if head else 'GET')
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            body = b'' if head else r.read()
            return r.status, dict(r.headers), body
    except urllib.error.HTTPError as e:
        return e.code, dict(e.headers or {}), b''
    except Exception as e:  # network, DNS, TLS
        return 0, {}, str(e).encode()


def receipt(base, version, build):
    """The release's own combined receipt: name, bytes, sha256 per file."""
    url = '%s/SHA256SUMS-%s-%s.txt' % (base, version, build)
    status, _, body = get(url)
    if status != 200:
        raise SystemExit('cannot read the release receipt %s (HTTP %s)' % (url, status))
    out = {}
    for line in body.decode('utf-8', 'replace').splitlines():
        m = re.match(r'^([0-9a-f]{64})\s+\*?(\S+)$', line.strip())
        if m:
            out[os.path.basename(m.group(2))] = m.group(1)
    if not out:
        raise SystemExit('the receipt %s holds no sha256 lines' % url)
    return out


def sizes_from_release(base, version, build, names):
    """Byte counts straight from the release: a HEAD on each file."""
    out = {}
    for name in names:
        url = '%s/%s' % (base, name)
        status, headers, _ = get(url, head=True)
        length = headers.get('Content-Length') or headers.get('content-length')
        if status == 200 and length:
            out[name] = int(length)
    return out


def check_surface(name, url, build, prev, hashes, sizes, expect_sizes=True, expect_hashes=False, require_build=True):
    status, _, body = get(url)
    if status != 200:
        return '%s: FAIL http %s' % (name, status)
    text = body.decode('utf-8', 'replace')
    problems = []

    if require_build:
        if not re.search(r'\b%d\b' % build, text):
            problems.append('does not name build %d' % build)
        # the previous build named as the current one: its archive name or its size
        if prev:
            if re.search(r'\.%d-windows-x64\.zip' % prev, text):
                problems.append('still links a .%d archive' % prev)
            for prev_size in sizes.get('prev', []):
                if '{:,}'.format(prev_size) in text:
                    problems.append('still prints the build %d size %s' % (prev, '{:,}'.format(prev_size)))

    if expect_hashes:
        missing = [f for f, sha in hashes.items() if re.search(r'\.%d-' % build, f) and sha not in text]
        if missing:
            problems.append('prints no sha256 for %s' % ', '.join(sorted(missing)))

    found = 0
    missing_sizes = []
    for fname in hashes:
        if not re.search(r'\.%d-' % build, fname):
            continue
        size = sizes.get(fname)
        if size is None:
            continue
        if '{:,}'.format(size) in text:
            found += 1
        else:
            missing_sizes.append('%s (%s)' % (fname, '{:,}'.format(size)))
    if expect_sizes and missing_sizes:
        problems.append('does not print %s' % ', '.join(missing_sizes))

    links = re.findall(r'https://github\.com/[^"\'<> ]+\.zip', text)
    links = sorted(set(links))
    for link in links:
        lstatus, headers, _ = get(link, head=True)
        length = headers.get('Content-Length') or headers.get('content-length')
        if lstatus != 200:
            problems.append('%s returns %s' % (link.rsplit('/', 1)[-1], lstatus))
            continue
        if not length:
            problems.append('%s returns no content-length' % link.rsplit('/', 1)[-1])
            continue
        printed = '{:,}'.format(int(length))
        if printed not in text:
            problems.append('%s is %s bytes and no surface size says so' % (link.rsplit('/', 1)[-1], printed))

    if problems:
        return '%s: FAIL %s' % (name, '; '.join(problems))
    return '%s: OK build %d, %d sizes, %d links 200' % (name, build, found, len(links))


def main():
    ap = argparse.ArgumentParser(description='Check every surface that names a build against the release.')
    ap.add_argument('--build', type=int, required=True, help='the build just cut, e.g. 67')
    ap.add_argument('--version', default='2.0.0')
    ap.add_argument('--release', default='sunjinoo/ryxo-downloads')
    ap.add_argument('--tag', default=None, help='release tag, defaults to v<version>')
    ap.add_argument('--site', default='https://ryxo.surge.sh')
    ap.add_argument('--downloads', default='https://dsx-downloads.surge.sh')
    args = ap.parse_args()

    tag = args.tag or 'v%s' % args.version
    base = 'https://github.com/%s/releases/download/%s' % (args.release, tag)
    prev = args.build - 1

    hashes = receipt(base, args.version, args.build)
    names = [n for n in hashes if re.search(r'\.%d-windows-x64\.zip$' % args.build, n)]
    if len(names) != 3:
        raise SystemExit('the receipt holds %d build %d archives, expected 3' % (len(names), args.build))
    sizes = sizes_from_release(base, args.version, args.build, names)
    prev_names = [n for n in receipt(base, args.version, prev) if re.search(r'\.%d-windows-x64\.zip$' % prev, n)] if prev else []
    sizes['prev'] = list(sizes_from_release(base, args.version, prev, prev_names).values())

    surfaces = [
        ('site download centre', '%s/download.html' % args.site, dict(expect_sizes=True, expect_hashes=False)),
        ('site download centre (ar)', '%s/download-ar.html' % args.site, dict(expect_sizes=True, expect_hashes=False)),
        ('site desktop download', '%s/desktop/download/windows.html' % args.site, dict(expect_sizes=True, expect_hashes=False)),
        ('site desktop download (ar)', '%s/desktop/download/windows-ar.html' % args.site, dict(expect_sizes=True, expect_hashes=False)),
        ('site faq', '%s/faq.html' % args.site, dict(expect_sizes=False, expect_hashes=False)),
        ('site changelog', '%s/changelog.html' % args.site, dict(expect_sizes=False, expect_hashes=False)),
        ('release page', args.downloads, dict(expect_sizes=True, expect_hashes=True)),
    ]

    failed = 0
    for name, url, opts in surfaces:
        line = check_surface(name, url, args.build, prev, hashes, sizes, **opts)
        print(line)
        if ': FAIL' in line:
            failed += 1

    print('---')
    print('%d surfaces checked, %d failed, build %d against %s' % (len(surfaces), failed, args.build, base))
    return 1 if failed else 0


if __name__ == '__main__':
    sys.exit(main())
