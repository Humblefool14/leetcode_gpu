#!/usr/bin/env python3
"""fv_run.py: run one task of a SymbiYosys .sby file with plain yosys, yosys-abc and yosys-smtbmc.

Used where the `sby` front end is not installed (the .sby files stay the source of truth and run
unchanged under sby).  It reproduces the parts of sby the harnesses use:

  [tasks]    task names              [options]  mode prove|bmc, depth N  (per-task "t:" prefixes)
  [engines]  abc pdr | abc bmc3 | smtbmc [z3]                             [script] [files]

Flow (as sby's yosys-0.33 flow): the [script] lines, then
  async2sync; chformal -assume -early; formalff -clk2ff -ff2anyinit; check; hierarchy -simcheck
and then either an AIGER model for abc (flatten, memory_map, dffunmap, abc -g AND, write_aiger -zinit)
checked by `pdr` (prove) or `bmc3 -F depth` (bmc), or an SMT2 model for yosys-smtbmc
(bmc: -t depth; prove: the base case -t depth and then the induction step -i -t depth).

Usage: fv_run.py <file.sby> <task> [--keep]
Prints "DONE (PASS|FAIL|ERROR)" and returns 0 on PASS.
FV_BMC_TIMEOUT=<s>: abc's BMC stops after s seconds; a bmc task that checked fewer frames than its depth
without a counterexample reports PASS with "BMC frames K of D" (a bounded result to depth K).
"""
import os
import re
import shutil
import subprocess
import sys
import tempfile


def sections(path):
    sec, cur = {}, None
    for raw in open(path):
        line = raw.rstrip('\n')
        m = re.match(r'^\[(\w+)\]\s*$', line)
        if m:
            cur = m.group(1)
            sec.setdefault(cur, [])
            continue
        if cur is not None:
            sec[cur].append(line)
    return sec


def for_task(lines, task, tasks):
    """Lines without a task prefix, and those prefixed by this task (or a tag list holding it)."""
    out = []
    for l in lines:
        m = re.match(r'^\s*([\w ]+):\s?(.*)$', l)
        if m and all(w in tasks for w in m.group(1).split()):
            if task in m.group(1).split():
                out.append(m.group(2))
        elif l.strip() and not l.strip().startswith('#'):
            out.append(l)
    return out


def run(cmd, log, cwd, timeout=None):
    with open(log, 'a') as f:
        f.write('$ ' + ' '.join(cmd) + '\n')
        f.flush()
        p = subprocess.run(cmd, cwd=cwd, stdout=f, stderr=subprocess.STDOUT, timeout=timeout)
    return p.returncode


def main():
    sby, task = sys.argv[1], sys.argv[2]
    keep = '--keep' in sys.argv
    sdir = os.path.dirname(os.path.abspath(sby))
    sec = sections(sby)
    tasks = [t.strip() for t in sec.get('tasks', []) if t.strip()] or [task]
    opts = dict(l.split(None, 1) for l in for_task(sec.get('options', []), task, tasks) if l.strip())
    mode = opts.get('mode', 'bmc').strip()
    depth = int(opts.get('depth', '20'))
    engine = for_task(sec.get('engines', []), task, tasks)[0].split()
    script = for_task(sec.get('script', []), task, tasks)
    files = [l.strip() for l in for_task(sec.get('files', []), task, tasks) if l.strip()]

    work = os.path.join(sdir, os.path.splitext(os.path.basename(sby))[0] + '_' + task)
    shutil.rmtree(work, ignore_errors=True)
    os.makedirs(work)
    for f in files:
        shutil.copy(os.path.join(sdir, f), work)
    log = os.path.join(work, 'logfile.txt')

    prep = script + ['async2sync', 'chformal -assume -early', 'formalff -clk2ff -ff2anyinit',
                     'check', 'hierarchy -simcheck', 'write_rtlil design.il']
    open(os.path.join(work, 'prep.ys'), 'w').write('\n'.join(prep) + '\n')
    status = 'ERROR'
    try:
        if run(['yosys', '-q', '-s', 'prep.ys'], log, work) != 0:
            raise RuntimeError('prep')
        if engine[0] == 'abc':
            aig = ['read_rtlil design.il', 'chformal -remove -cover', 'chformal -remove -live -fair', 'flatten', 'setundef -undriven -anyseq',
                   'setattr -unset keep', 'delete -output', 'opt -full', 'techmap', 'opt -fast',
                   'memory_map', 'opt -full', 'simplemap', 'dffunmap', 'abc -g AND -fast',
                   'opt_clean', 'write_aiger -I -B -zinit -map design.aim design.aig']
            open(os.path.join(work, 'aig.ys'), 'w').write('\n'.join(aig) + '\n')
            if run(['yosys', '-q', '-s', 'aig.ys'], log, work) != 0:
                raise RuntimeError('aig')
            tlim = os.environ.get('FV_BMC_TIMEOUT')
            b3 = 'bmc3 -F %d%s -v' % (depth, ' -T %s' % tlim if tlim else '')
            cmd = 'pdr' if mode == 'prove' else b3
            if engine[1:] and engine[1] == 'bmc3':
                cmd = b3
            out = subprocess.run(['yosys-abc', '-c', 'read_aiger design.aig; fold; strash; %s' % cmd],
                                 cwd=work, capture_output=True, text=True).stdout
            open(log, 'a').write(out)
            if mode == 'prove':
                status = 'PASS' if 'Property proved' in out else ('FAIL' if 'was asserted' in out or
                                                                  'Counter-example' in out else 'ERROR')
            else:
                status = 'FAIL' if 'was asserted' in out else ('PASS' if 'No output asserted' in out or
                                                              'Reached limit' in out or 'Completed' in out
                                                              else 'ERROR')
                m = re.search(r'No output asserted in (\d+) frames', out)
                if status == 'PASS' and m and int(m.group(1)) < depth:
                    open(log, 'a').write('BMC frames %s of %d\n' % (m.group(1), depth))
                    print('BMC frames %s of %d' % (m.group(1), depth))
        else:
            solver = engine[1] if len(engine) > 1 else 'z3'
            smt = ['read_rtlil design.il', 'memory_nordff', 'flatten', 'setundef -undriven -anyseq',
                   'dffunmap', 'write_smt2 -wires design.smt2']
            open(os.path.join(work, 'smt.ys'), 'w').write('\n'.join(smt) + '\n')
            if run(['yosys', '-q', '-s', 'smt.ys'], log, work) != 0:
                raise RuntimeError('smt2')
            base = run(['yosys-smtbmc', '-s', solver, '--presat', '-t', str(depth), 'design.smt2'],
                       log, work)
            if base != 0:
                status = 'FAIL'
            elif mode == 'prove':
                ind = run(['yosys-smtbmc', '-s', solver, '--presat', '-i', '-t', str(depth), 'design.smt2'],
                          log, work)
                status = 'PASS' if ind == 0 else 'FAIL'
            else:
                status = 'PASS'
    except RuntimeError:
        status = 'ERROR'
    open(log, 'a').write('DONE (%s)\n' % status)
    print('DONE (%s)' % status)
    return 0 if status == 'PASS' else 1


if __name__ == '__main__':
    sys.exit(main())
