"""triage.py PartDrawings_dir out.csv PART [PART...]  -- vector stats for every PDF of the given parts."""
import sys, os, csv, re, time, glob, json
sys.path.insert(0, os.path.dirname(__file__))
import pdfloops as P
root, out = sys.argv[1], sys.argv[2]; parts = sys.argv[3:]
rows = []
for part in parts:
    for f in sorted(glob.glob(os.path.join(root, part, '*.pdf'))):
        r = {'part': part, 'file': os.path.basename(f), 'kb': os.path.getsize(f)//1024, 'mtime': time.strftime('%Y-%m-%d', time.localtime(os.path.getmtime(f)))}
        try:
            if r['kb'] > 12000: raise RuntimeError('too big')
            d = open(f, 'rb').read()
            ss = P.streams(d); text = ''.join(s.decode('latin1') for s in ss)
            segs, fills = P.parse(text)
            L = P.loops(segs)
            big = [l for l in L if l['n'] >= 12 and l['area'] > 15]
            cols = {}
            for s in segs: cols[s[4]] = cols.get(s[4], 0) + 1
            r.update(segs=len(segs), loops=len(L), bigloops=len(big), maxarea=round(max([l['area'] for l in L] or [0])), glyphs=text.count('Tj') + text.count('TJ'), topcol=','.join(k for k, v in sorted(cols.items(), key=lambda kv: -kv[1])[:3]), err='')
        except Exception as e:
            r.update(segs=0, loops=0, bigloops=0, maxarea=0, glyphs=0, topcol='', err=str(e)[:60])
        rows.append(r); print(part, r['file'], r.get('segs'), r.get('bigloops'), flush=True)
with open(out, 'w', newline='') as fh:
    w = csv.DictWriter(fh, fieldnames=list(rows[0].keys())); w.writeheader(); w.writerows(rows)
