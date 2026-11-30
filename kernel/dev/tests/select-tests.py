#!/usr/bin/env python3
"""Choose which regression tests to run.

  select-tests.py check                          every lNN test is in at least one category; no unknown names
  select-tests.py files <changed-files...>        tests for these changed files (paths relative to the repo or to kernel/)
  select-tests.py diff <base> <head>              tests for the files changed between two commits
  select-tests.py categories a,b                  every test linked to those categories
  select-tests.py tests l54,l57                   exactly those tests
  select-tests.py full                            every test

Options: --names  print only the test names, space separated (for `regress.sh $(...)`)
         --json   print the whole decision as JSON (default: a readable summary)

A test belongs to every category it really exercises (categories.json, `tests`), so closely linked features cross over.
When test-map.json exists (measured: which kernel files each test actually runs; built by `build-map`), the tests it lists
for a changed file are added to the declared ones. When in doubt the answer is more tests, never fewer.
"""
import json, os, re, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, '..', '..', '..'))   # the repository
CATS = json.load(open(os.path.join(HERE, 'categories.json')))
MAP_PATH = os.path.join(HERE, 'test-map.json')
MEASURED = json.load(open(MAP_PATH)) if os.path.exists(MAP_PATH) else None


def discovered():
    """The tests regress.sh runs by itself: lNN.js with N >= 42 (letters after the number are part of the name)."""
    out = []
    for f in os.listdir(HERE):
        m = re.match(r'^(l(\d+)[a-z]?)\.js$', f)
        if m and int(m.group(2)) >= 42:
            out.append(m.group(1))
    return sorted(out, key=lambda n: (int(re.match(r'l(\d+)', n).group(1)), n))


def by_category():
    out = {c: [] for c in CATS['categories']}
    for t, cs in CATS['tests'].items():
        for c in cs:
            out.setdefault(c, []).append(t)
    return out


def check():
    problems = []
    found = discovered()
    for t in found:
        cs = CATS['tests'].get(t)
        if not cs:
            problems.append(f'{t}: not in any category (add it to categories.json, "tests")')
    for t, cs in CATS['tests'].items():
        if t not in found:
            problems.append(f'{t}: listed in categories.json but there is no such test file')
        for c in cs:
            if c not in CATS['categories']:
                problems.append(f'{t}: unknown category {c}')
    for c, v in CATS['categories'].items():
        for s in v.get('smoke', []):
            if c not in CATS['tests'].get(s, []):
                problems.append(f'category {c}: smoke test {s} is not linked to {c}')
    for f, v in CATS['touches'].items():
        for c in v.get('primary', []) + v.get('ripple', []):
            if c not in CATS['categories']:
                problems.append(f'touches {f}: unknown category {c}')
    return problems


def smoke_of(cats):
    return {s for c in cats for s in CATS['categories'][c].get('smoke', [])}


def tests_of(cats):
    bc = by_category()
    return {t for c in cats for t in bc.get(c, [])}


def decide(changed):
    """Returns { tests, categories, reasons, full }."""
    reasons, prim, ripple, extra = [], set(), set(), set()
    full = False
    wide = set(CATS['wide'])
    for path in changed:
        p = path[len('kernel/'):] if path.startswith('kernel/') else path
        base = os.path.basename(p)
        m = re.match(r'^(l\d+[a-z]?)\.js$', base) if p.startswith('dev/tests/') else None
        if m:
            t = m.group(1)
            extra.add(t)
            ripple.update(CATS['tests'].get(t, []))
            reasons.append(f'{p}: that test, and a smoke test of each category it is linked to')
            continue
        if path.endswith('workflows/regression.yml'):
            ripple.update(CATS['categories'].keys())
            reasons.append(f'{path}: the workflow itself changed, so a smoke test of every category runs')
            continue
        hit = None
        for pre, rule in CATS['prefixes'].items():
            if p == pre or p.startswith(pre):
                hit = rule
                break
        if hit == 'full':
            full = True
            reasons.append(f'{p}: the test harness itself changed, so every test runs')
            continue
        if isinstance(hit, dict):
            prim.update(hit.get('primary', []))
            ripple.update(hit.get('ripple', []))
            reasons.append(f'{p}: ' + (', '.join(hit.get('primary', [])) or 'no category') + (' (smoke: ' + ', '.join(hit.get('ripple', [])) + ')' if hit.get('ripple') else ''))
            continue
        if '/' in p and not p.startswith('fp-'):
            # docs, other dev files: nothing to test
            reasons.append(f'{p}: not code the tests exercise')
            continue
        if base in wide:
            prim.update(['core'])
            ripple.update(CATS['categories'].keys())
            reasons.append(f'{base}: a foundation file: core, and a smoke test of every category')
        elif base in CATS['touches']:
            t = CATS['touches'][base]
            measured = MEASURED.get('files', {}).get(base) if MEASURED else None
            if measured:
                # Evidence beats a guess: the tests that really run this file, the tests listed for it by hand, and a smoke test of each ripple category.
                extra.update(measured)
                extra.update(t.get('tests', []))
                ripple.update(t.get('ripple', []))
                reasons.append(f'{base}: {len(measured)} test(s) the measured map says run it' + (' + ' + ', '.join(t.get('tests', [])) + ' (listed by hand)' if t.get('tests') else '') + (' (smoke: ' + ', '.join(t.get('ripple', [])) + ')' if t.get('ripple') else ''))
            else:
                prim.update(t.get('primary', []))
                extra.update(t.get('tests', []))
                ripple.update(t.get('ripple', []))
                reasons.append(f'{base}: ' + (', '.join(t.get('primary', [])) or 'no category of its own') + (' (smoke: ' + ', '.join(t.get('ripple', [])) + ')' if t.get('ripple') else ''))
        elif MEASURED and base in MEASURED.get('files', {}):
            extra.update(MEASURED['files'][base])
            reasons.append(f'{base}: not in the map by hand; {len(MEASURED["files"][base])} test(s) the measured map says run it')
        elif base.startswith('fp-') and base.endswith('.js'):
            prim.update(['core'])
            ripple.update(CATS['categories'].keys())
            reasons.append(f'{base}: not in the map yet, so treated as a foundation file')
        else:
            reasons.append(f'{p}: not code the tests exercise')
    found = discovered()
    if full:
        return {'full': True, 'categories': sorted(CATS['categories']), 'tests': found, 'reasons': reasons}
    tests = tests_of(prim) | smoke_of(ripple - prim) | extra
    tests = {t for t in tests if t in found}
    cats = sorted(prim | ripple)
    return {'full': False, 'categories': cats, 'tests': sorted(tests, key=lambda n: (int(re.match(r'l(\d+)', n).group(1)), n)), 'reasons': reasons}


def changed_between(a, b):
    out = subprocess.run(['git', 'diff', '--name-only', a, b], cwd=ROOT, capture_output=True, text=True)
    if out.returncode != 0:
        return None
    return [l for l in out.stdout.splitlines() if l.strip()]


def show(res, names, as_json):
    if names:
        print(' '.join(res['tests']))
    elif as_json:
        print(json.dumps(res, indent=2))
    else:
        found = len(discovered())
        print(f"{'FULL RUN' if res['full'] else 'Selected'}: {len(res['tests'])} of {found} tests")
        print('Categories: ' + ', '.join(res['categories']))
        for r in res['reasons']:
            print(' - ' + r)
        print('Tests: ' + ' '.join(res['tests']))


def main():
    a = [x for x in sys.argv[1:] if not x.startswith('--')]
    names, as_json = '--names' in sys.argv, '--json' in sys.argv
    if not a:
        print(__doc__)
        return 2
    cmd = a[0]
    if cmd == 'check':
        pr = check()
        if pr:
            print('\n'.join(pr))
            return 1
        print(f'ok: {len(discovered())} tests, each in at least one of {len(CATS["categories"])} categories')
        return 0
    if cmd == 'full':
        res = {'full': True, 'categories': sorted(CATS['categories']), 'tests': discovered(), 'reasons': ['everything was asked for']}
    elif cmd == 'categories':
        cs = [c for c in a[1].split(',') if c]
        bad = [c for c in cs if c not in CATS['categories']]
        if bad:
            print('unknown category: ' + ', '.join(bad) + '; known: ' + ', '.join(CATS['categories']))
            return 2
        res = {'full': False, 'categories': cs, 'tests': sorted(tests_of(cs), key=lambda n: (int(re.match(r'l(\d+)', n).group(1)), n)), 'reasons': ['categories asked for: ' + ', '.join(cs)]}
    elif cmd == 'tests':
        ts = [t for t in re.split(r'[,\s]+', a[1]) if t]
        found = discovered()
        bad = [t for t in ts if t not in found]
        if bad:
            print('no such test: ' + ', '.join(bad))
            return 2
        res = {'full': False, 'categories': sorted({c for t in ts for c in CATS['tests'].get(t, [])}), 'tests': ts, 'reasons': ['tests asked for: ' + ', '.join(ts)]}
    elif cmd == 'files':
        res = decide(a[1:])
    elif cmd == 'diff':
        ch = changed_between(a[1], a[2])
        if ch is None:
            res = {'full': True, 'categories': sorted(CATS['categories']), 'tests': discovered(), 'reasons': ['could not compare the two commits, so every test runs']}
        else:
            res = decide(ch)
            if not ch:
                res['reasons'].append('no files changed')
    else:
        print(__doc__)
        return 2
    show(res, names, as_json)
    return 0


if __name__ == '__main__':
    sys.exit(main())
