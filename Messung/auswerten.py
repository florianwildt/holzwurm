"""Fasst die Messzeilen zusammen. Aufruf: auswerten.py <Ordner|Datei> [Zieldatei] [Commit]"""
import glob, json, math, os, sys
src = sys.argv[1]
rows = [json.loads(l) for f in (glob.glob(src + '/r*.jsonl') if os.path.isdir(src) else [src]) for l in open(f)]
rows.sort(key=lambda r: r['i'])
if len(sys.argv) > 2:
    with open(sys.argv[2], 'w') as out:
        for r in rows: out.write(json.dumps(r, ensure_ascii=False, sort_keys=True) + '\n')
LIMIT = 0.015  # größter Eckabstand, Anteil der Bilddiagonale
def rate(ok):
    n, k = len(ok), sum(ok)
    if not n: return '-'
    p, z = k / n, 1.96
    m, h = (p + z*z/2/n) / (1 + z*z/n), z * math.sqrt(p*(1-p)/n + z*z/4/n/n) / (1 + z*z/n)
    return f'{k}/{n} = {100*p:.1f} % (95 %: {100*(m-h):.1f} bis {100*(m+h):.1f})'
def median(v): v = sorted(v); return v[len(v)//2]
def block(title, rs):
    print(f'\n## {title}')
    print('Ecken Holzwurm      ', rate([r['err'] <= LIMIT for r in rs]))
    print('Ecken Apple Vision  ', rate([r['apple'] <= LIMIT for r in rs]))
    for k, name in enumerate(('Typ', 'Unternehmen', 'Datum')): print(f'{name:20}', rate([r['full'][k] for r in rs]))
    print('Alle drei Angaben   ', rate([all(r['full']) for r in rs]))
    print('Ecken und Angaben   ', rate([all(r['full']) and r['err'] <= LIMIT for r in rs]))
print('Bilder:', len(rows), '| Kern-Commit:', sys.argv[3] if len(sys.argv) > 3 else '-')
block('Alle', rows)
print('Ohne erkannten Text:', sum(not r['lines'] for r in rows))
print('Nur Regeln, alle drei', rate([all(r['rules']) for r in rows]))
print('Eckabstand Median: Holzwurm %.2f %%, Apple %.2f %%' % (100*median([r['err'] for r in rows]), 100*median([r['apple'] for r in rows])))
print('Holzwurm näher an den wahren Ecken:', rate([r['err'] < r['apple'] for r in rows]))
print('Zeit Median: Ecken %.1f s, gesamt %.1f s' % (median([r['tCorner'] for r in rows]), median([r['t'] for r in rows])))
folded = [r for r in rows if 'Knick' in r['scene']]; whole = [r for r in rows if 'Knick' not in r['scene']]
for title, rs in (('Unversehrte Blätter', whole), ('Umgeknickte Papierecke', folded)):
    print(f'\n## {title}'); print('Ecken Holzwurm      ', rate([r['err'] <= LIMIT for r in rs])); print('Ecken Apple Vision  ', rate([r['apple'] <= LIMIT for r in rs]))
    print('Median: Holzwurm %.2f %%, Apple %.2f %%' % (100*median([r['err'] for r in rs]), 100*median([r['apple'] for r in rs])))
    print('Grenze 0,5/1/1,5/2/3/5 %:', *[f"{sum(r['err']<=l for r in rs)}|{sum(r['apple']<=l for r in rs)}" for l in (.005,.01,.015,.02,.03,.05)])
for key, name in (('scene', 'Untergrund'), ('type', 'Typ'), ('lang', 'Sprache')):
    print(f'\n## Unversehrte Blätter nach {name}: Ecken Holzwurm | Ecken Apple | Angaben')
    for v in sorted({r[key].split('+')[0] for r in whole}):
        rs = [r for r in whole if r[key].split('+')[0] == v]
        print(f'{v:18} {sum(r["err"]<=LIMIT for r in rs)}/{len(rs)} | {sum(r["apple"]<=LIMIT for r in rs)}/{len(rs)} | {sum(all(r["full"]) for r in rs)}/{len(rs)}')
print('\n## Fehler')
for r in rows:
    w = [n for n, ok in zip(('Typ', 'Unternehmen', 'Datum'), r['full']) if not ok]
    if w or r['err'] > LIMIT: print(r['i'], r['lang'], r['type'], r['scene'], 'Ecken %.1f %%' % (100*r['err']), 'falsch:', ','.join(w) or '-', '|', r['gotType'], '|', r['gotIssuer'], 'statt', r['issuer'], '|', r['gotDate'], 'statt', r['date'], '| Zeilen', r['lines'])
