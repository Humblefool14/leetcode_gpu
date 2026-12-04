#!/usr/bin/env python3
"""gen_vectors.py: random and corner vectors from tumodel for the Verilator testbenches.

  python3 sim/model/gen_vectors.py [--seed S] [--n N] [leaf ...]

For every combinational leaf module this writes sim/vec/<module>.txt (one vector a line: the inputs
then the expected outputs, hex, in the port order of LEAVES) and the testbench sim/tb/tb_<module>.sv
that reads it (generated, so the port lists exist once).  The block and top-level vectors (ad_tu_addr,
ad_tu_filter, ad_tu_cache, ad_tu) come from gen_tu_vectors.py.
"""
import os
import random
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import tumodel as tm  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
VEC = os.path.join(ROOT, 'sim', 'vec')
TB = os.path.join(ROOT, 'sim', 'tb')


def f2b(x):
    return struct.unpack('<I', struct.pack('<f', x))[0]


SPECIAL = [0x00000000, 0x80000000, 0x00000001, 0x807FFFFF, 0x7F800000, 0xFF800000, 0x7FC00000,
           0xFFC00001, 0x3F800000, 0xBF800000, 0x3F7FFFFF, 0x3F000000, 0xBF000000, 0x7F7FFFFF,
           0xFF7FFFFF, 0x4B000000, 0x4B7FFFFF, 0x4F000000, 0xCF000000, 0x33800000, 0xB3800000,
           0x4E7FFFFF, 0x4D800000, 0x4D880000]


def rfloat(r):
    """fp32 patterns: specials, values near [-4, 4], random exponents, random patterns."""
    c = r.random()
    if c < 0.1:
        return r.choice(SPECIAL)
    if c < 0.55:
        return f2b(r.uniform(-4, 4))
    if c < 0.7:
        return f2b(r.uniform(-1, 2) * r.choice([1, 1 / 3.0, 1 / 1024.0, 7.0]))
    if c < 0.9:
        return (r.getrandbits(1) << 31) | (r.randint(90, 170) << 23) | r.getrandbits(23)
    return r.getrandbits(32)


def rsize(r):
    c = r.random()
    if c < 0.4:
        return r.randint(1, 17)
    if c < 0.8:
        return r.randint(1, 600)
    if c < 0.9:
        return r.choice([1, 2, 15, 16, 17, 31, 32, 33, 4095, 4096, 32768, 65535])
    return r.randint(1, 65535)


M = lambda v, w: v & ((1 << w) - 1)  # noqa: E731

# module: (inputs [(name, width)], outputs [(name, width)], generator(r) -> (in values, out values))
LEAVES = {}


def leaf(name, ins, outs):
    def deco(fn):
        LEAVES[name] = (ins, outs, fn)
        return fn
    return deco


@leaf('ad_tu_fx32', [('f', 32), ('sh', 5)], [('q', 32)])
def g_fx32(r):
    f, sh = rfloat(r), r.choice([0, 8, 16, r.randint(0, 31)])
    return [f, sh], [M(tm.fx32(f, sh), 32)]


@leaf('ad_tu_unnorm', [('f', 32)], [('c', 30)])
def g_unnorm(r):
    f = rfloat(r) if r.random() < 0.7 else f2b(r.uniform(-2 ** 21, 2 ** 21))
    return [f], [M(tm.unnorm(f), 30)]


@leaf('ad_tu_coord', [('f', 32), ('mode', 2)], [('c', 30)])
def g_coord(r):
    f, mode = rfloat(r), r.randint(0, 3)
    return [f, mode], [M(tm.coord(f, mode), 30)]


@leaf('ad_tu_layer', [('f', 32), ('cnt', 16)], [('l', 16)])
def g_layer(r):
    f = rfloat(r) if r.random() < 0.5 else f2b(r.randint(0, 40) / 2.0 + r.choice([0, 0, 0.25, -0.25]))
    cnt = r.choice([0, 1, 2, 3, 8, 17, 65535, r.randint(0, 65535)])
    return [f, cnt], [tm.layer(f, cnt)]


@leaf('ad_tu_wrap', [('i', 24), ('n', 16), ('mode', 2)], [('w', 17)])
def g_wrap(r):
    n, mode = rsize(r), r.randint(0, 3)
    p = 2 * n if mode == 1 else n
    i = r.randint(-9, p + 7) if mode < 2 or r.random() < 0.7 else r.randint(-(1 << 23), (1 << 23) - 1)
    b, idx = tm.wrap(i, n, mode)
    return [M(i, 24), n, mode], [(b << 16) | idx]


@leaf('ad_tu_iclamp', [('v', 33), ('n', 16)], [('c', 16)])
def g_iclamp(r):
    n = rsize(r)
    v = r.randint(-20, n + 20) if r.random() < 0.7 else r.randint(-(1 << 32), (1 << 32) - 1)
    return [M(v, 33), n], [tm.iclamp(v, n)]


@leaf('ad_tu_toff', [('i', 16), ('j', 16), ('w', 16), ('tl', 1), ('ra', 2)], [('off', 32)])
def g_toff(r):
    w = rsize(r)
    i, j = (r.randint(0, w - 1), r.randint(0, rsize(r))) if r.random() < 0.8 else (r.getrandbits(16), r.getrandbits(16))
    tl, ra = r.randint(0, 1), r.randint(0, 3)
    return [i, j, w, tl, ra], [tm.toff(i, j, w, tl, ra)]


@leaf('ad_tu_plane', [('sz', 32), ('tiled', 1), ('ra', 2), ('l', 4)], [('plane', 32)])
def g_plane(r):
    sz = (rsize(r) << 16 | rsize(r)) if r.random() < 0.9 else r.getrandbits(32)
    tiled, ra, l = r.randint(0, 1), r.randint(0, 3), r.randint(0, 15)
    return [sz, tiled, ra, l], [tm.plane(sz, tiled, ra, l)]


@leaf('ad_tu_lod', [('a', 96), ('size', 16), ('en', 1)], [('lam', 17)])
def g_lod(r):
    if r.random() < 0.7:
        base = r.uniform(-4, 4)
        d = [r.choice([0, 1, -1]) * 2.0 ** r.uniform(-16, 4) for _ in range(2)]
        a = [f2b(base), f2b(base + d[0]), f2b(base + d[1])]
    else:
        a = [rfloat(r) for _ in range(3)]
    size, en = rsize(r), int(r.random() < 0.9)
    return [a[0] | a[1] << 32 | a[2] << 64, size, en], [M(tm.lod_axis(a, size, en), 17)]


@leaf('ad_tu_lsel', [('op', 2), ('qlod', 1), ('unn', 1), ('gather', 1), ('filt', 1), ('miplin', 1),
                     ('mag_lin', 1), ('min_lin', 1), ('pas1', 1), ('cw0', 32), ('cw2', 32),
                     ('lam_q', 17), ('sbias', 13), ('minlod', 12), ('maxlod', 12), ('maxl', 4)],
      [('lvl', 4), ('lin', 1), ('fl', 8), ('lamp', 16), ('dq', 16)])
def g_lsel(r):
    op = r.randint(0, 3)
    qlod = int(op == 1 and r.random() < 0.3)
    gather = int(op == 0 and r.random() < 0.2)
    filt = r.randint(0, 1)
    unn = int(r.random() < 0.15)
    miplin = int(filt and not gather and not unn and r.random() < 0.6)
    mag, mn = filt & r.randint(0, 1), filt & r.randint(0, 1)
    pas1 = r.randint(0, 1) if miplin else 0
    cw0 = r.choice([r.randint(0, 20), r.getrandbits(32)])
    cw2 = r.choice([f2b(r.uniform(-3, 14)), rfloat(r), r.randint(-3, 16) & tm.M32, r.getrandbits(32)])
    lam_q = r.choice([-32768, r.randint(-4096, 8446), r.randint(-600, 3500)])
    sbias = r.choice([0, 0, r.getrandbits(13)])
    minlod, maxlod = r.choice([0, 0, r.getrandbits(12)]), r.choice([4095, r.getrandbits(12)])
    maxl = r.randint(0, 12)
    o = tm.lsel(op, qlod, unn, gather, filt, miplin, mag, mn, pas1, cw0, cw2, lam_q, tm.sx(sbias, 13),
                minlod, maxlod, maxl)
    return ([op, qlod, unn, gather, filt, miplin, mag, mn, pas1, cw0, cw2, M(lam_q, 17), sbias, minlod,
             maxlod, maxl], [o[0], o[1], o[2], M(o[3], 16), M(o[4], 16)])


@leaf('ad_tu_tcrd', [('cw0', 32), ('cw1', 32), ('cw4', 32), ('mu', 2), ('mv', 2), ('mw', 2), ('wl', 16),
                     ('hl', 16), ('dl', 16), ('is3d', 1), ('unn', 1)], [('cu', 31), ('cv', 31), ('cw', 31)])
def g_tcrd(r):
    c = [rfloat(r) for _ in range(3)]
    mu, mv, mw = r.randint(0, 3), r.randint(0, 3), r.randint(0, 3)
    wl, hl, dl = rsize(r), rsize(r), rsize(r)
    is3d, unn = r.randint(0, 1), int(r.random() < 0.2)
    if unn:
        cu, cv = tm.unnorm(c[0]), tm.unnorm(c[1])
    else:
        cu, cv = (tm.coord(c[0], mu) * wl) >> 16, (tm.coord(c[1], mv) * hl) >> 16
    cw = (tm.coord(c[2], mw) * dl) >> 16 if is3d else 0
    return [c[0], c[1], c[2], mu, mv, mw, wl, hl, dl, is3d, unn], [M(cu, 31), M(cv, 31), M(cw, 31)]


@leaf('ad_tu_foot', [('op', 2), ('gather', 1), ('is3d', 1), ('tiled', 1), ('lin', 1), ('ra', 2), ('p0', 1),
                     ('mu', 2), ('mv', 2), ('mw', 2), ('off', 12), ('x', 32), ('y', 32), ('z', 32),
                     ('cu', 31), ('cv', 31), ('cw', 31), ('wl', 16), ('hl', 16), ('dl', 16),
                     ('lbase', 32), ('plane', 32)],
      [('addr', 128), ('bord', 4), ('fuv', 16), ('fw', 8)])
def g_foot(r):
    op = r.choice([0, 0, 1, 1, 2])
    gather = int(op == 0 and r.random() < 0.2)
    is3d, tiled, ra = r.randint(0, 1), r.randint(0, 1), r.randint(0, 3)
    lin = 1 if gather else r.randint(0, 1)
    p0 = r.randint(0, 1) if is3d and lin and not gather else 0
    mu, mv, mw = r.randint(0, 3), r.randint(0, 3), r.randint(0, 3)
    unn = r.random() < 0.15
    if unn:
        mu, mv = max(mu, 2), max(mv, 2)
    off = r.getrandbits(12)
    wl, hl = (rsize(r), rsize(r)) if r.random() < 0.5 else (r.randint(1, 9), r.randint(1, 9))
    dl = rsize(r) if is3d else 1
    f = [rfloat(r) for _ in range(3)]
    cu = tm.unnorm(f[0]) if unn else (tm.coord(f[0], mu) * wl) >> 16
    cv = tm.unnorm(f[1]) if unn else (tm.coord(f[1], mv) * hl) >> 16
    cw = (tm.coord(f[2], mw) * dl) >> 16 if is3d else 0
    x, y, z = [r.choice([r.randint(-20, 700), r.getrandbits(32)]) & tm.M32 for _ in range(3)]
    lbase, pl = r.getrandbits(32), r.getrandbits(26) << 6
    a, b, fu, fv, fw = tm.foot(op, gather, is3d, tiled, lin, ra, p0, mu, mv, mw, off, x, y, z, cu, cv, cw,
                               wl, hl, dl, lbase, pl)
    return ([op, gather, is3d, tiled, lin, ra, p0, mu, mv, mw, off, x, y, z, M(cu, 31), M(cv, 31),
             M(cw, 31), wl, hl, dl, lbase, pl],
            [a[0] | a[1] << 32 | a[2] << 64 | a[3] << 96, b[0] | b[1] << 1 | b[2] << 2 | b[3] << 3,
             fv << 8 | fu, fw])


def hexw(v, w):
    return '%0*x' % ((w + 3) // 4, v)


def write_tb(name, ins, outs):
    L = ['// generated by sim/model/gen_vectors.py: %s against tumodel (sim/vec/%s.txt)' % (name, name),
         '`timescale 1ns/1ps', 'module tb_%s;' % name]
    for n, w in ins:
        L.append('    reg  [%d:0] %s;' % (w - 1, n))
        L.append('    reg  [%d:0] t_%s;' % (w - 1, n))
    for n, w in outs:
        L.append('    wire [%d:0] %s;' % (w - 1, n))
        L.append('    reg  [%d:0] x_%s;' % (w - 1, n))
    L.append('    %s dut (%s);' % (name, ', '.join('.%s(%s)' % (n, n) for n, _ in ins + outs)))
    L += ['    integer fd, rc, nv, errs;', '    initial begin',
          '        fd = $fopen("sim/vec/%s.txt", "r");' % name,
          '        if (fd == 0) begin $display("FAIL %s: no vectors"); $finish; end' % name,
          '        nv = 0; errs = 0;', '        while (!$feof(fd)) begin',
          '            rc = $fscanf(fd, "%s\\n", %s);' % (' '.join(['%h'] * (len(ins) + len(outs))),
                                                       ', '.join(['t_' + n for n, _ in ins] + ['x_' + n for n, _ in outs])),
          '            if (rc == %d) begin' % (len(ins) + len(outs))] + [
          '                %s = t_%s;' % (n, n) for n, _ in ins] + ['                #1;',
          '                if (%s) begin' % ' || '.join('%s !== x_%s' % (n, n) for n, _ in outs),
          '                    errs = errs + 1;',
          '                    if (errs <= 8) $display("MISMATCH %s vector %%0d: in %s | got %s | exp %s", nv, %s, %s, %s);'
          % (name, ' '.join(['%h'] * len(ins)), ' '.join(['%h'] * len(outs)), ' '.join(['%h'] * len(outs)),
             ', '.join(n for n, _ in ins), ', '.join(n for n, _ in outs), ', '.join('x_' + n for n, _ in outs)),
          '                end', '                nv = nv + 1;', '            end', '        end',
          '        if (errs == 0 && nv > 0) $display("PASS %s (%%0d vectors)", nv);' % name,
          '        else $display("FAIL %s (%%0d of %%0d vectors)", errs, nv);' % name,
          '        $finish;', '    end', 'endmodule']
    open(os.path.join(TB, 'tb_%s.sv' % name), 'w').write('\n'.join(L) + '\n')


def main():
    args = sys.argv[1:]
    seed = int(args[args.index('--seed') + 1]) if '--seed' in args else 1
    n = int(args[args.index('--n') + 1]) if '--n' in args else 20000
    names = [a for a in args if a in LEAVES] or list(LEAVES)
    os.makedirs(VEC, exist_ok=True)
    os.makedirs(TB, exist_ok=True)
    for name in names:
        ins, outs, fn = LEAVES[name]
        r = random.Random('%s-%d' % (name, seed))
        with open(os.path.join(VEC, name + '.txt'), 'w') as f:
            for _ in range(n):
                iv, ov = fn(r)
                f.write(' '.join([hexw(v, w) for v, (_, w) in zip(iv, ins)] +
                                 [hexw(v, w) for v, (_, w) in zip(ov, outs)]) + '\n')
        write_tb(name, ins, outs)
        print('%-14s %d vectors' % (name, n))


if __name__ == '__main__':
    main()
