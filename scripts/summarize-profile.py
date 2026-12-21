#!/usr/bin/env python3
"""Summarize one comparison matrix; never mix different workloads/builds/iteration targets."""
import argparse,json,statistics
from pathlib import Path

def verify(reference, candidate, compare_budgets=False):
    # Compare the first (control) configuration of each report across binaries.
    for key in ('cases','iterations','accuracy','threads','budgetGiB','repeats','preview','ev'):
        if compare_budgets and key=='budgetGiB':
            if (reference['binarySHA256']!=candidate['binarySHA256'] or
                    reference['configs'][0]!=candidate['configs'][0]):
                raise SystemExit('Compare budgets with the same binary and control flags')
            print(f"Strategy budgets in GiB: {reference[key]} → {candidate[key]}")
            continue
        if reference.get(key,False)!=candidate.get(key,False):
            raise SystemExit(f'Incompatible benchmark setting {key}')
    def controls(report):
        return {(r['case'],r['repeat']):r for r in report['runs']
                if r['flags']==report['configs'][0]}
    def trace(row):
        return [(c['iteration'],c['exploitibility']) for c in row.get('checks',[])]
    old,new=controls(reference),controls(candidate)
    print('| Case | Repeat | Wall speedup | CPU speedup | RSS change |')
    print('| --- | ---: | ---: | ---: | ---: |')
    for case in candidate['cases']:
        for i in range(candidate['repeats']):
            key=case['name'],i
            if key not in old or key not in new:
                raise SystemExit(f'Incomplete comparison for {key}')
            a,b=old[key],new[key]
            if not compare_budgets and all(r['rc']==1 and 'SUI_MEMORY_LIMIT:' in r.get('error','') for r in [a,b]):
                print(f'| {key[0]} | {i} | Both over budget | — | — |')
                continue
            if any(r['rc'] or r['timedOut'] for r in [a,b]):
                raise SystemExit(f'Failed solve for {key}')
            if (a['strategySHA256']!=b['strategySHA256'] or trace(a)!=trace(b) or
                    a['exploitability']!=b['exploitability'] or
                    a['completedIterations']!=b['completedIterations']):
                raise SystemExit(f'Export or convergence mismatch for {key}')
            cpu=(a['user']+a['system'])/(b['user']+b['system'])
            print(f"| {key[0]} | {i} | {a['wall']/b['wall']:.2f}× | {cpu:.2f}× | {b['peakRSSMiB']/a['peakRSSMiB']-1:+.1%} |")
    print('Completed controls match on parsed exports, iteration counts and exploitability checks.')

p=argparse.ArgumentParser(description=__doc__)
p.add_argument('report',type=Path)
p.add_argument('--reference',type=Path,help='Verify the first configuration against a prior report with identical fixtures')
p.add_argument('--compare-budgets',action='store_true',help='Allow a different strategy budget on the same binary and control flags')
args=p.parse_args()
if args.compare_budgets and not args.reference:
    p.error('--compare-budgets requires --reference')
data=json.loads(args.report.read_text())
if args.reference:
    verify(json.loads(args.reference.read_text()),data,args.compare_budgets)
groups={}
for row in data['runs']:
    if row['rc'] or row.get('timedOut') or row.get('sampled'):continue
    groups.setdefault((row['case'],row['flags']),[]).append(row)
configs=data['configs'];baseline=configs[0];weights={c['name']:c['weight'] for c in data['cases']};common=[c for c in weights if weights[c]>0 and all((c,f) in groups for f in configs)];total=sum(weights[c] for c in common)
print('Comparable declared weight:',total,'of',sum(weights.values()),';',len(common),'cases')
print('| Configuration | Weighted wall s | Weighted peak MiB | Largest peak MiB | Max strategy delta | Max EV delta |')
print('| --- | ---: | ---: | ---: | ---: | ---: |')
for flag in configs:
    wall=sum(weights[c]*statistics.median(r['wall'] for r in groups[c,flag]) for c in common)/total if total else float('nan')
    ram=sum(weights[c]*statistics.median(r['peakRSSMiB'] for r in groups[c,flag]) for c in common)/total if total else float('nan')
    rows=[r for (c,f),rs in groups.items() if f==flag for r in rs]
    def difference(metric):
        if not rows or any(metric not in r or not r.get('sameNumericKeys',True) for r in rows):
            return 'unavailable'
        return f'{max(r[metric] for r in rows):.6g}'
    print(f"| {flag} | {wall:.3f} | {ram:.2f} | {max((r['peakRSSMiB'] for r in rows),default=0):.2f} | {difference('maxStrategyDelta')} | {difference('maxEVDelta')} |")
print('\nPer-case medians:')
for c in weights:
    print(c, json.dumps({f:dict(n=len(groups[c,f]),wall=round(statistics.median(r['wall'] for r in groups[c,f]),3),rssMiB=round(statistics.median(r['peakRSSMiB'] for r in groups[c,f]),2)) for f in configs if (c,f) in groups}))

if any('phaseMS' in r for r in data['runs']):
    print('\nPhase medians across completed runs (ms):')
    for (case,flags),runs in groups.items():
        phases=[r['phaseMS'] for r in runs if r.get('phaseMS',{}).get('cfr_iteration')]
        if not phases:continue
        def median_total(name):
            samples=[sum(p[name]) for p in phases if name in p]
            return round(statistics.median(samples),2) if samples else None
        iteration=statistics.median(statistics.median(p['cfr_iteration']) for p in phases)
        print(case,flags,dict(dictionary=median_total('dictionary'),iteration=round(iteration,2),training=median_total('cfr_iteration'),
                              initialBR=median_total('initial_best_response'),checks=median_total('best_response'),policyEV=median_total('policy_ev'),
                              converged=sum(r['converged'] for r in runs),runs=len(runs),
                              identicalExports=sum(r['identicalExport'] for r in runs) if all('identicalExport' in r for r in runs) else None,
                              identicalTraces=sum(r['identicalTrace'] for r in runs) if all('identicalTrace' in r for r in runs) else None))
