#!/usr/bin/env python3
"""THROWAWAY: slowest tests from `flutter test --reporter json` output files."""
import json, sys
rows = []
for path in sys.argv[1:]:
    start = {}; names = {}
    for line in open(path, errors='replace'):
        try: e = json.loads(line)
        except Exception: continue
        t = e.get('type')
        if t == 'testStart':
            tid = e['test']['id']; names[tid] = e['test']['name']; start[tid] = e['time']
        elif t == 'testDone' and e.get('testID') in start and not e.get('hidden'):
            rows.append(((e['time'] - start[e['testID']]) / 1000, path, names[e['testID']][:90]))
rows.sort(reverse=True)
print(f"{len(rows)} tests; slowest 15:")
for d, p, n in rows[:15]: print(f"  {d:7.2f}s  [{p}]  {n}")
