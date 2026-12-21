#!/usr/bin/env python3
"""Abrupt GUI-parent death must terminate its independent solver, without artifacts."""
import json, os, signal, subprocess, sys, tempfile, time
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
HOME=ROOT/'Sui.app/Contents/Resources/solver'
SCRIPT='''set_pot 6
set_effective_stack 5
set_board Qs,4h,2c,8d,9s
set_range_ip KK,JJ,T9s
set_range_oop AA,AKs,A5s
set_bet_sizes ip,river,bet,33.333333,150
set_bet_sizes ip,river,raise,33.333333,150
set_bet_sizes oop,river,bet,33.333333,150
set_bet_sizes oop,river,raise,33.333333,150
set_raise_limit 2
build_tree
set_thread_num 1
set_accuracy 0
set_max_iteration 100000
set_print_interval 1000
start_solve
set_dump_rounds 1
dump_result result.json
'''
WORKER='''import os,signal,subprocess,sys,time
# Model an abort's immediate exit without creating a macOS crash-report artifact.
signal.signal(signal.SIGABRT,lambda *_: os._exit(128+signal.SIGABRT))
from pathlib import Path
work=Path(sys.argv[1]); home=Path(sys.argv[2])
env=dict(os.environ,SUI_SOLVER_PARENT_PIPE='1',SUI_SOLVER_PARENT_PID=str(os.getpid()),SUI_SOLVER_PREVIEW_PATH='preview.json')
log=(work/'solver.log').open('w')
child=subprocess.Popen([str(home/'console_solver'),'-i','input.txt','-r',str(home/'resources')],cwd=work,env=env,stdin=subprocess.PIPE,stdout=log,stderr=log)
(work/'pid').write_text(str(child.pid))
while True: time.sleep(1)
'''
def alive(pid):
    try: os.kill(pid,0); return True
    except ProcessLookupError: return False
with tempfile.TemporaryDirectory(prefix='sui-parent-test-') as tmp:
    for crash in [signal.SIGKILL,signal.SIGABRT]:
        work=Path(tmp)/str(int(crash));work.mkdir();(work/'input.txt').write_text(SCRIPT)
        # Suppress OS crash reports for the disposable Python parent where supported.
        def no_core():
            import resource
            resource.setrlimit(resource.RLIMIT_CORE,(0,0))
        parent=subprocess.Popen([sys.executable,'-c',WORKER,str(work),str(HOME)],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,preexec_fn=no_core)
        child=None
        try:
            deadline=time.monotonic()+30
            while not (work/'preview.json').exists():
                assert parent.poll() is None
                if (work/'pid').exists(): child=int((work/'pid').read_text())
                assert time.monotonic()<deadline, (work/'solver.log').read_text() if (work/'solver.log').exists() else 'no log'
                time.sleep(.01)
            child=int((work/'pid').read_text()); assert alive(child)
            parent.send_signal(crash); parent.wait(timeout=5)
            deadline=time.monotonic()+5
            while alive(child) and time.monotonic()<deadline: time.sleep(.025)
            assert not alive(child), f'solver survived parent {crash.name}'
            assert 'SUI_PARENT_EXIT:' in (work/'solver.log').read_text()
            assert not (work/'result.json').exists(), 'incomplete solve exported as complete'
        finally:
            if parent.poll() is None: parent.kill(); parent.wait()
            if child and alive(child): os.kill(child,signal.SIGKILL)
if len(sys.argv)>1:
    with tempfile.TemporaryDirectory(prefix='sui-swift-parent-test-') as tmp:
        work=Path(tmp);(work/'input.txt').write_text(SCRIPT)
        parent=subprocess.Popen([sys.argv[1],str(HOME),str(work)],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
        child=None
        try:
            deadline=time.monotonic()+30
            log=work/'run/solver.log'
            while not log.exists() or 'SUI_ITERATION: ' not in log.read_text():
                assert parent.poll() is None, log.read_text() if log.exists() else 'no log'
                assert time.monotonic()<deadline
                time.sleep(.01)
            assert not (work/'run/preview.json').exists()
            marker=next(line for line in log.read_text().splitlines() if line.startswith('SUI_PARENT_GUARD: '))
            child=int(marker.split()[1]); assert alive(child)
            parent.kill();parent.wait(timeout=5)
            deadline=time.monotonic()+5
            while alive(child) and time.monotonic()<deadline: time.sleep(.025)
            assert not alive(child), 'solver survived real Swift runner SIGKILL'
            assert 'SUI_PARENT_EXIT:' in log.read_text()
        finally:
            if parent.poll() is None: parent.kill();parent.wait()
            if child and alive(child): os.kill(child,signal.SIGKILL)
print('Parent lifetime passed: real solver exits after parent SIGKILL and SIGABRT, no completed partial strategy.')
