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

  select-tests.py build-map                       measured map: out/cov/*.json (from `regress.sh --coverage`) minus cov-baseline.json -> test-map.json
  select-tests.py map-report                      per kernel file how many tests really run it; tests without data; tests whose categories disagree with the map

A test belongs to every category it really exercises (categories.json, `tests`), so closely linked features cross over.
When test-map.json exists (measured: which kernel files each test actually runs; built by `build-map`), the tests it lists
for a changed file are added to the declared ones. When in doubt the answer is more tests, never fewer.
"""
import datetime, json, os, re, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, '..', '..', '..'))   # the repository
CATS = json.load(open(os.path.join(HERE, 'categories.json')))
MAP_PATH = os.path.join(HERE, 'test-map.json')
MEASURED = json.load(open(MAP_PATH)) if os.path.exists(MAP_PATH) else None
WIDE_SHARE = 0.5   # a file run by more than this share of the measured tests is treated as a foundation file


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
            if measured and MEASURED.get('tests') and len(measured) > WIDE_SHARE * MEASURED['tests']:
                # Nearly every test runs it (the keyboard, sign-in, the core): naming all of them is a full run in disguise.
                # Treat it as a foundation file, plus the tests listed for it by hand.
                extra.update(t.get('tests', []))
                ripple.update(CATS['categories'].keys())
                reasons.append(f'{base}: run by {len(measured)} of {MEASURED["tests"]} measured tests, so treated as a foundation file: a smoke test of every category' + (' + ' + ', '.join(t.get('tests', [])) + ' (listed by hand)' if t.get('tests') else ''))
            elif measured:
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


COV_DIR = os.path.join(HERE, 'out', 'cov')
BASELINE_PATH = os.path.join(HERE, 'cov-baseline.json')
NAMED_TOLERANCE, ANON_TOLERANCE = 80, 3


def is_anon(name):
    return re.match(r'^\(anonymous@\d+\)$', name) is not None


def beyond_baseline(funcs, base):
    """The functions of one file that the baseline (loading and idling) did not run.
    Rule: a function is in the baseline if it has the same name and starts within 80 lines of a baseline function of that name
    (lines drift as the kernel is edited, names rarely change); an anonymous function (named by its line) only if a baseline
    anonymous function starts within 3 lines of it. Anything else is real work done by the test."""
    named, anon = {}, []
    for f in base:
        if is_anon(f['name']):
            anon.append(f['line'])
        else:
            named.setdefault(f['name'], []).append(f['line'])
    out = []
    for f in funcs:
        if is_anon(f['name']):
            if any(abs(f['line'] - l) <= ANON_TOLERANCE for l in anon):
                continue
        elif any(abs(f['line'] - l) <= NAMED_TOLERANCE for l in named.get(f['name'], [])):
            continue
        out.append(f)
    return out


def test_key(n):
    return (int(re.match(r'l(\d+)', n).group(1)), n)


def cov_tests():
    """{ test: { file: [functions] } } for every lNN test that has coverage data."""
    found = set(discovered())
    out = {}
    if os.path.isdir(COV_DIR):
        for fn in sorted(os.listdir(COV_DIR)):
            m = re.match(r'^(l\d+[a-z]?)\.json$', fn)
            if m and m.group(1) in found:
                try:
                    out[m.group(1)] = json.load(open(os.path.join(COV_DIR, fn)))['files']
                except (ValueError, KeyError):
                    print(f'warning: {fn} is not readable, skipped', file=sys.stderr)
    return out


def build_map():
    if not os.path.exists(BASELINE_PATH):
        print('no cov-baseline.json (run `node cov-baseline.js` in kernel/dev/tests first)')
        return 2
    base = json.load(open(BASELINE_PATH))['files']
    data = cov_tests()
    if not data:
        print('no coverage data in out/cov (run regress.sh --coverage first)')
        return 2
    files = {}
    for t, per_file in data.items():
        for f, funcs in per_file.items():
            if beyond_baseline(funcs, base.get(f, [])):
                files.setdefault(f, []).append(t)
    sha = subprocess.run(['git', 'rev-parse', 'HEAD'], cwd=ROOT, capture_output=True, text=True)
    res = {'built': datetime.datetime.now(datetime.timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ'),
           'commit': sha.stdout.strip() if sha.returncode == 0 else None,
           'tests': len(data),
           'measured': sorted(data, key=test_key),
           'files': {f: sorted(ts, key=test_key) for f, ts in sorted(files.items())}}
    json.dump(res, open(MAP_PATH, 'w'), indent=1)
    print(f'test-map.json: {len(data)} test(s) measured, {len(files)} kernel file(s) mapped')
    return 0


def map_report():
    if not MEASURED:
        print('no test-map.json (run `regress.sh --coverage`, or `select-tests.py build-map`)')
        return 2
    found = discovered()
    files = MEASURED.get('files', {})
    measured = MEASURED.get('measured') or sorted({t for ts in files.values() for t in ts}, key=test_key)
    print(f"Measured map built {MEASURED.get('built')} at commit {str(MEASURED.get('commit'))[:9]}: {MEASURED.get('tests')} of {len(found)} tests measured")
    print('\nTests per kernel file (beyond loading the page):')
    for f in sorted(files, key=lambda f: (-len(files[f]), f)):
        print(f'  {len(files[f]):4d}  {f}')
    kdir = os.path.join(ROOT, 'kernel')
    for f in sorted(x for x in os.listdir(kdir) if x.startswith('fp-') and x.endswith('.js')):
        if f not in files:
            print(f'  {0:4d}  {f}')
    missing = [t for t in found if t not in measured]
    print('\nTests with no coverage data: ' + (', '.join(sorted(missing, key=test_key)) if missing else 'none'))
    primary = {}
    for f, v in CATS['touches'].items():
        for c in v.get('primary', []):
            primary.setdefault(c, set()).add(f)
    print('\nDisagreements with categories.json (only for measured tests):')
    n = 0
    for t in measured:
        mine = {f for f, ts in files.items() if t in ts}
        for c in CATS['tests'].get(t, []):
            if c in primary and not (mine & primary[c]):
                print(f'  {t}: declared in {c}, but the map says it never runs any file of {c} ({", ".join(sorted(primary[c]))})')
                n += 1
        touched = {c for c, fl in primary.items() if mine & fl}
        extra = sorted(touched - set(CATS['tests'].get(t, [])))
        if extra:
            print(f'  {t}: the map says it runs files of {", ".join(extra)}, which it is not declared in')
            n += 1
    if not n:
        print('  none')
    return 0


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
    if cmd == 'build-map':
        return build_map()
    if cmd == 'map-report':
        return map_report()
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
