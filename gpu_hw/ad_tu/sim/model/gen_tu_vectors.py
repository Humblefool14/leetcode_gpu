#!/usr/bin/env python3
"""gen_tu_vectors.py: random descriptors and quads through tumodel, for the block and top testbenches.

  python3 sim/model/gen_tu_vectors.py [--seed S] [--batches B] [--quads Q] [--err]

Writes (sim/vec/):
  tu_in.txt     the stimulus, one record a line:
                  0 <idx> <data>                         STATE write (applied while the TU is idle)
                  2                                      wait until the TU is idle (busy low)
                  3                                      INVALIDATE pulse
                  1 <op> <slot> <vs> <mask> <off> <tag> <last> <coord 640b>   a quad
  tu_exp.txt    per quad: <tag> <last> <data 512b>                       (ad_tu, ad_tu_filter)
  addr_exp.txt  per pass: <addr 512b> <bord> <wts 128b> <tag> <mask> <ctl> <value 128b> <last>  (ad_tu_addr)
  cache_in.txt  per pass: the ta_* fields as in addr_exp.txt                                   (ad_tu_cache)
  cache_exp.txt per pass: <texels 512b> <wts> <tag> <mask> <bord> <ctl> <value> <last>
  filter_in.txt per pass: <texels 512b> <wts 128b> <tag> <mask> <ctl> <value 128b> <last>       (ad_tu_filter)
With --err the memory answers errors on some lines (ad_amb_rom ERR = 1) and the texels of those lines read 0.
"""
import os
import random
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import tumodel as tm  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
VEC = os.path.join(ROOT, 'sim', 'vec')


def f2b(x):
    return struct.unpack('<I', struct.pack('<f', x))[0]


SPECIAL = [0, 0x80000000, 0x00000001, 0x7F800000, 0xFF800000, 0x7FC00000, 0x3F800000, 0xBF800000,
           0x3F7FFFFF, 0x3F000000, 0x4B800000, 0x7F7FFFFF, 0xCB000000]


def rdesc(r):
    """One descriptor's 8 words (BASE, SIZE, IMAGE, STRIDE, SAMPLER, LOD, FORMAT, ROW)."""
    big = r.random() < 0.15
    w = r.randint(1, 300) if big else r.randint(1, 40)
    h = r.randint(1, 300) if big else r.randint(1, 40)
    if r.random() < 0.05:
        w, h = 0, r.choice([0, h])                         # 0 reads as 1
    levels = r.choice([0, 1, 1, 2, 3, 4, 6, 9, 13, 15])
    fmt = r.choice([0, 0, 0, 1, 1, 2, 3, r.randint(4, 15)])
    tiled = int(r.random() < 0.25)
    vt = r.choice([0, 0, 1, 1, 2, 2, 3, r.randint(4, 7)])
    count = r.choice([0, 1, 2, 3, 5, 8, 16]) if vt in (1, 2) else r.choice([0, 1, 4])
    base = r.getrandbits(26) << 6
    stride = r.getrandbits(20) << 6
    mu, mv, mw = r.randint(0, 3), r.randint(0, 3), r.randint(0, 3)
    mag, mn, mip = r.randint(0, 1), r.randint(0, 1), r.randint(0, 1)
    bc = r.randint(0, 7)
    unn = int(r.random() < 0.1)
    bias = r.choice([0, 0, r.randint(-512, 512) & 0x1FFF, r.getrandbits(13)])
    samp = mu | mv << 2 | mw << 4 | mag << 6 | mn << 7 | mip << 8 | bc << 13 | unn << 16 | bias << 19
    lod = r.choice([0, 0, r.randint(0, 600) | (r.randint(0, 1500) << 12), r.getrandbits(24)])
    image = levels | fmt << 4 | tiled << 8 | vt << 9 | r.getrandbits(4) << 12 | count << 16
    row = r.choice([0, 0, 1, 2, 3])
    if r.random() < 0.3:                                    # a filtering-heavy descriptor: mip and 3D linear
        fmt, mag, mn, mip, unn = r.randint(0, 1), 1, 1, 1, 0
        levels, vt = r.randint(3, 9), r.choice([0, 2, 2])
        count = r.randint(2, 16)
        w, h = r.randint(8, 64), r.randint(8, 64)
        image = levels | fmt << 4 | tiled << 8 | vt << 9 | count << 16
        samp = mu | mv << 2 | mw << 4 | mag << 6 | mn << 7 | mip << 8 | bc << 13 | bias << 19
        lod = 0
    return [base, (h << 16) | w, image, stride, samp, lod, r.getrandbits(32), row]


def rcoords(r, d, o, gather):
    """4 lanes x 5 words for op o on descriptor d."""
    lanes = []
    deriv = o == 1 and r.random() < 0.85
    if deriv:                        # texb: lanes 1, 2 near lane 0 (derivatives)
        u0, v0, w0 = r.uniform(-1.5, 2.5), r.uniform(-1.5, 2.5), r.uniform(-0.5, 1.5)
        sc = 2.0 ** r.uniform(-12, 1)
    for l in range(4):
        if o == 2:                                          # texf: integers
            ww = [r.randint(-3, d.w + 3), r.randint(-3, d.h + 3), r.randint(-1, d.levels + 1), 0,
                  r.randint(-1, d.count + 1)]
            ww = [x & tm.M32 for x in ww]
        elif o == 3:                                        # texsz: the level in word 0
            ww = [r.randint(0, 17) if r.random() < 0.9 else r.getrandbits(32), 0, 0, 0, 0]
        else:
            if deriv and l < 3:
                u = u0 + (sc * r.uniform(-1, 1) if l == 1 else 0) + (sc * r.uniform(-0.2, 0.2) if l == 2 else 0)
                v = v0 + (sc * r.uniform(-1, 1) if l == 2 else 0) + (sc * r.uniform(-0.2, 0.2) if l == 1 else 0)
                w3 = w0 + sc * r.uniform(-1, 1) * (l > 0)
                cu, cv, c4 = f2b(u), f2b(v), f2b(w3)
            else:
                cu = f2b(r.uniform(-2, 3)) if r.random() < 0.92 else r.choice(SPECIAL)
                cv = f2b(r.uniform(-2, 3)) if r.random() < 0.92 else r.choice(SPECIAL)
                if d.arr:
                    c4 = f2b(r.choice([r.uniform(-1, d.count + 1), r.randint(0, d.count) + 0.5]))
                elif d.unn:
                    cu = f2b(r.uniform(-4, d.w + 4))
                    cv = f2b(r.uniform(-4, d.h + 4))
                    c4 = f2b(r.uniform(-0.5, 1.5))
                else:
                    c4 = f2b(r.uniform(-0.5, 1.5)) if r.random() < 0.95 else r.choice(SPECIAL)
            lodw = f2b(r.uniform(-2, 13)) if o == 0 else f2b(r.uniform(-2, 2)) if r.random() < 0.9 else r.choice(SPECIAL)
            ww = [cu, cv, lodw, 0, c4]
        lanes.append(ww)
    return lanes


def hx(v, w):
    return '%0*x' % ((w + 3) // 4, v & ((1 << w) - 1))


def main():
    a = sys.argv[1:]
    seed = int(a[a.index('--seed') + 1]) if '--seed' in a else 1
    nb = int(a[a.index('--batches') + 1]) if '--batches' in a else 60
    nq = int(a[a.index('--quads') + 1]) if '--quads' in a else 40
    err = '--err' in a
    mem = tm.mem_word_err if err else tm.mem_word
    r = random.Random(seed)
    os.makedirs(VEC, exist_ok=True)
    fin, fexp = open(os.path.join(VEC, 'tu_in.txt'), 'w'), open(os.path.join(VEC, 'tu_exp.txt'), 'w')
    faddr, fcin = open(os.path.join(VEC, 'addr_exp.txt'), 'w'), open(os.path.join(VEC, 'cache_in.txt'), 'w')
    fcexp, ffin = open(os.path.join(VEC, 'cache_exp.txt'), 'w'), open(os.path.join(VEC, 'filter_in.txt'), 'w')
    slots = {}
    nquads = npasses = 0
    stats = {}
    for b in range(nb):
        fin.write('2\n')                                     # the TU idle before STATE writes
        if r.random() < 0.3:
            fin.write('3\n')                                 # invalidate the texture cache
        for _ in range(r.randint(1, 4)):                     # (re)write a few slots
            s = r.randint(0, 31)
            words = rdesc(r)
            base = 0x090 + 16 * s if s < 16 else 0x200 + 16 * (s - 16)
            order = list(range(8))
            r.shuffle(order)
            for wi in order:
                fin.write('0 %03x %08x\n' % (base + wi, words[wi]))
            if r.random() < 0.2:                             # a reserved word (not kept)
                fin.write('0 %03x %08x\n' % (base + r.randint(8, 15), r.getrandbits(32)))
            slots[s] = words
        if not slots:
            continue
        for _ in range(nq):
            s = r.choice(list(slots))
            d = tm.Desc(slots[s])
            o = r.choice([0, 0, 0, 1, 1, 1, 2, 3])
            op = o
            gather = int(o == 0 and r.random() < 0.15)
            if gather:
                op |= 8 | r.randint(0, 3) << 4
            if o == 1 and r.random() < 0.12:
                op |= 64                                     # texqlod
            if o == 3:
                op |= r.choice([0, 8, 64])                   # texsz, texsz.d, texsz.l
            mask = r.choice([15, 15, 15, r.randint(0, 15)])
            off = r.getrandbits(12) if r.random() < 0.3 else 0
            tag = r.getrandbits(16)
            last = r.randint(0, 1)
            co = rcoords(r, d, o, gather)
            coord = 0
            for l in range(4):
                for k in range(5):
                    coord |= co[l][k] << (32 * (5 * l + k))
            fin.write('1 %02x %x %x %x %03x %04x %x %s\n' % (op, s & 15, s >> 4, mask, off, tag, last, hx(coord, 640)))
            passes = tm.quad_addr(d, op, mask, co, off)
            f = tm.Filter()
            res = None
            stats[len(passes)] = stats.get(len(passes), 0) + 1
            for p in passes:
                addr = sum(x << (32 * i) for i, x in enumerate(p['addr']))
                bord = sum(x << i for i, x in enumerate(p['bord']))
                wts = sum(x << (32 * i) for i, x in enumerate(p['wts']))
                val = sum(x << (32 * i) for i, x in enumerate(p['value']))
                ta = '%s %s %s %s %x %s %s %x' % (hx(addr, 512), hx(bord, 16), hx(wts, 128), hx(tag, 16), mask,
                                                  hx(p['ctl'], 19), hx(val, 128), last)
                faddr.write(ta + '\n')
                fcin.write(ta + '\n')
                tx = tm.cache_texels(p, mem)
                texels = sum(x << (32 * i) for i, x in enumerate(tx))
                fcexp.write('%s %s %s %x %s %s %s %x\n' % (hx(texels, 512), hx(wts, 128), hx(tag, 16), mask,
                                                           hx(bord, 16), hx(p['ctl'], 19), hx(val, 128), last))
                ffin.write('%s %s %s %x %s %s %x\n' % (hx(texels, 512), hx(wts, 128), hx(tag, 16), mask,
                                                       hx(p['ctl'], 19), hx(val, 128), last))
                res = f.pass_(tx, p['wts'], p['ctl'], p['value'], mask)
                npasses += 1
            data = sum(x << (32 * i) for i, x in enumerate(res))
            fexp.write('%s %x %s\n' % (hx(tag, 16), last, hx(data, 512)))
            nquads += 1
    fin.write('2\n')
    for fh in (fin, fexp, faddr, fcin, fcexp, ffin):
        fh.close()
    print('gen_tu_vectors: %d quads, %d passes, passes per quad %s%s' %
          (nquads, npasses, dict(sorted(stats.items())), ' (memory errors on)' if err else ''))


if __name__ == '__main__':
    main()
