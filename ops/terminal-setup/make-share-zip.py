#!/usr/bin/env python3
"""Builds terminal-setup-share.zip: unzip it into the root of the shared folder and you get <share>\\terminal-setup\\ ready to use.

    python3 ops/terminal-setup/make-share-zip.py          (run from anywhere in the repository)

Writes ops/terminal-setup/_build/terminal-setup-share_<commit>.zip (git-ignored). Contains only the scripts and docs, never data:
the live records go in <share>\\terminal-data\\, which this zip never touches. Text files get Windows line endings.
"""
import os, subprocess, sys, zipfile, datetime
here = os.path.dirname(os.path.abspath(__file__))
out_dir = os.path.join(here, '_build'); os.makedirs(out_dir, exist_ok=True)
SKIP_DIRS = {'_build', 'registered', 'terminal-data'}
SKIP_FILES = {'.gitignore', 'make-share-zip.py'}
TEXT = ('.ps1', '.vbs', '.cmd', '.txt', '.md', '.json')
try:
    rev = subprocess.check_output(['git', '-C', here, 'rev-parse', '--short', 'HEAD'], text=True).strip()
except Exception:
    rev = 'unknown'
# The commit is in the file name, so two downloads can never be mistaken for each other (a browser renames repeats to "(1)", "(2)").
out = os.path.join(out_dir, 'terminal-setup-share_%s.zip' % rev)
for old in os.listdir(out_dir):
    if old.startswith('terminal-setup-share') and old.endswith('.zip'): os.remove(os.path.join(out_dir, old))
with zipfile.ZipFile(out, 'w', zipfile.ZIP_DEFLATED) as z:
    n = 0
    for root, dirs, files in os.walk(here):
        dirs[:] = sorted(d for d in dirs if d not in SKIP_DIRS)
        for f in sorted(files):
            if f in SKIP_FILES: continue
            p = os.path.join(root, f)
            arc = 'terminal-setup/' + os.path.relpath(p, here).replace(os.sep, '/')
            data = open(p, 'rb').read()
            if f.lower().endswith(TEXT):
                data = data.replace(b'\r\n', b'\n').replace(b'\n', b'\r\n')
            z.writestr(arc, data); n += 1
    z.writestr('terminal-setup/VERSION.txt',
               ('Built %s from commit %s\r\nUnzip into the ROOT of the shared folder (so you get <share>\\terminal-setup\\).\r\n'
                'Never unzip over terminal-data\\ - this zip does not contain it.\r\n' % (datetime.date.today(), rev)).encode())
print('%d files -> %s' % (n + 1, out))
