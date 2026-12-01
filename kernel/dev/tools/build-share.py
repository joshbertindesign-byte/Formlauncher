#!/usr/bin/env python3
"""Build the master share zip: the whole shared folder in one package.

  python3 kernel/dev/tools/build-share.py [dist dir]     (default: dist/ at the repository root)

Needs dist/<version>/ and dist/kernel-<version>.zip made first by:  cd kernel && node dev/tools/build-package.js ../dist
Writes dist/FormPlatform-Share-<version>.zip. Nothing from the repository is read except the folders named below, so a file
that is not meant for the share cannot slip in. See docs/SHARE-LAYOUT.md.
"""
import sys, os, json, zipfile, hashlib, subprocess, datetime, re, glob

REPO = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..', '..'))
DIST = os.path.abspath(sys.argv[1]) if len(sys.argv) > 1 else os.path.join(REPO, 'dist')
vers = sorted(d for d in os.listdir(DIST) if re.fullmatch(r'\d+\.\d+\.\d+', d) and os.path.isdir(os.path.join(DIST, d)))
if len(vers) != 1:
    sys.exit('dist must hold exactly one built version folder, found: %s' % vers)
V = vers[0]
PKG = os.path.join(DIST, V)
KZIP = os.path.join(DIST, 'kernel-%s.zip' % V)
if not os.path.isfile(KZIP):
    sys.exit('missing ' + KZIP)

TOP = 'FormShare/'
files = {}   # path in the zip -> bytes

def add_file(arc, path):
    with open(path, 'rb') as f:
        files[arc] = f.read()

def add_tree(arc_root, src, skip=lambda rel: False):
    for root, dirs, names in os.walk(src):
        dirs.sort()
        for n in sorted(names):
            p = os.path.join(root, n)
            rel = os.path.relpath(p, src).replace(os.sep, '/')
            if skip(rel) or n in ('.DS_Store', 'Thumbs.db'):
                continue
            add_file(arc_root + rel, p)

# the platform, exactly as build-package.js made it
add_file('launch.html', os.path.join(PKG, 'launch.html'))
add_tree('runtime/', os.path.join(PKG, 'runtime'))
add_tree('packs/', os.path.join(PKG, 'packs'))
add_file('updates/kernel-%s.zip' % V, KZIP)
add_file('READ ME FIRST - PLATFORM.txt', os.path.join(PKG, 'READ ME FIRST.txt'))
add_file('READ ME FIRST.txt', os.path.join(REPO, 'kernel/dev/tools/SHARE-README.txt'))
# the terminal set-up kit (PowerShell), the host's scripts, the bridge kits, documents and samples
bad = lambda rel: rel.startswith('registered/') or rel.endswith('.cred') or rel == '.gitignore' or re.search(r'RackLogger_config_.*\.json$', rel)
add_tree('terminal-setup/', os.path.join(REPO, 'ops/terminal-setup'), bad)
add_tree('host-tools/backup/', os.path.join(REPO, 'ops/backup'))
add_tree('host-tools/bridges/', os.path.join(REPO, 'ops/bridges'))
add_tree('docs/', os.path.join(REPO, 'docs'))
# the data containers: empty on purpose (zip directory entries)
EMPTY = ['data', 'library', 'users', 'sites', 'media', 'outbox', 'status', 'schedule', '_stats', '_clock', '_changes', 'terminal-setup/registered']

try:
    commit = subprocess.check_output(['git', '-C', REPO, 'rev-parse', '--short', 'HEAD'], text=True).strip()
except Exception:
    commit = 'unknown'
layout = json.load(open(os.path.join(REPO, 'docs/share-layout.json'))) if os.path.exists(os.path.join(REPO, 'docs/share-layout.json')) else {}
meta = {
    'what': 'The complete shared folder for the Form Platform',
    'platformRelease': V,
    'shareLayout': layout.get('layout', 1),
    'builtFrom': commit,
    'builtOn': datetime.date.today().isoformat(),
    'emptyDataFolders': EMPTY,
    'files': len(files) + 1,
}
files['SHARE-VERSION.json'] = (json.dumps(meta, indent=2) + '\n').encode()

# refuse anything that looks like production data or a secret
for arc in files:
    if re.search(r'\.(cred|pfx|key)$|password|registered/[^/]+\.json$', arc, re.I):
        sys.exit('refusing to package: ' + arc)

out = os.path.join(DIST, 'FormPlatform-Share-%s.zip' % V)
if os.path.exists(out): os.remove(out)
with zipfile.ZipFile(out, 'w', zipfile.ZIP_DEFLATED) as z:
    for d in EMPTY:
        zi = zipfile.ZipInfo(TOP + d + '/', (2026, 1, 1, 0, 0, 0)); zi.external_attr = (0o40755 << 16) | 0x10
        z.writestr(zi, b'')
    for arc in sorted(files):
        zi = zipfile.ZipInfo(TOP + arc, (2026, 1, 1, 0, 0, 0)); zi.compress_type = zipfile.ZIP_DEFLATED; zi.external_attr = 0o644 << 16
        z.writestr(zi, files[arc])
print('built', out, '(%d files, %.1f MB)' % (len(files), os.path.getsize(out) / 1e6))
