#!/usr/bin/env python3
"""tumodel: the bit-exact reference model of ad_tu (v1 scope, spec/gpu/tu/ad_tu.md).

Every RTL module of ad_tu has a function here with the same name and the same integer semantics; the
Verilator testbenches compare the RTL against these functions (vectors written by gen_vectors.py).
The model is written from the specs only (plain Python integers, no hardware structure), so the
comparison is a check of the RTL against an independent description.

Conventions: fp32 values are passed as their 32-bit patterns; signed results are Python ints.
"""

M32 = 0xFFFFFFFF
ONE_F = 0x3F800000          # 1.0f


def s32(x):
    """32-bit pattern -> signed int."""
    x &= M32
    return x - (1 << 32) if x >> 31 else x


def sx(x, w):
    """w-bit pattern -> signed int."""
    x &= (1 << w) - 1
    return x - (1 << w) if x >> (w - 1) else x


def sat16(x):
    return max(-32768, min(32767, x))


def clamp(x, lo, hi):
    return max(lo, min(hi, x))


def fdec(f):
    return f >> 31, (f >> 23) & 255, f & 0x7FFFFF


def is_nan(f):
    s, e, fr = fdec(f)
    return e == 255 and fr != 0


# --------------------------------------------------------------------------------------------
# Leaf arithmetic (ad_tu_fx32, ad_tu_unnorm, ad_tu_coord, ad_tu_layer, ad_tu_wrap, ad_tu_iclamp)
# --------------------------------------------------------------------------------------------
def fx32(f, sh):
    """floor(f * 2^sh) saturated to 32 bits; zero, denormals, NaN -> 0; infinities saturate."""
    s, e, fr = fdec(f)
    if e == 0 or (e == 255 and fr):
        return 0
    m = (1 << 23) | fr
    k = e - 150 + sh                                   # infinity: e = 255 -> k >= 105 -> saturates
    if k >= 8:
        return -(1 << 31) if s else (1 << 31) - 1
    if k >= 0:
        q, st = m << k, 0
    else:
        q, st = m >> (-k), int((m & ((1 << (-k)) - 1)) != 0)
    return -(q + st) if s else q


def unnorm(f):
    """Unnormalized texel coordinate: floor(f * 256) clamped to [-2^28, 2^28]."""
    return clamp(fx32(f, 8), -(1 << 28), 1 << 28)


def coord(f, mode):
    """Normalized coordinate, 24 fraction bits: repeat mod 2^24, mirrored repeat mod 2^25,
    clamp modes floor(f * 2^24) clamped to [-16, 17] * 2^24.  Zero, denormals, NaN -> 0;
    infinities behave as huge finite values (0 for the periodic modes, the ends for the clamps)."""
    s, e, fr = fdec(f)
    if e == 0 or (e == 255 and fr):
        return 0
    m = (1 << 23) | fr
    k = e - 126                                         # f * 2^24 = m * 2^(e - 150 + 24)
    if k >= 0:
        q, st = m << k, 0
    else:
        q, st = m >> (-k), int((m & ((1 << (-k)) - 1)) != 0)
    t = -(q + st) if s else q
    if mode == 0:
        return t % (1 << 24)
    if mode == 1:
        return t % (1 << 25)
    return clamp(t, -(16 << 24), 17 << 24)


def layer(f, cnt):
    """Vulkan's layer: clamp(RNE(f), 0, cnt - 1); NaN, zeros, denormals and negatives -> 0."""
    cnt = cnt or 1
    s, e, fr = fdec(f)
    if e == 0 or (e == 255 and fr) or s:
        return 0
    m = (1 << 23) | fr
    k = 150 - e
    if k <= 0:
        return cnt - 1
    if k > 24:
        r = 0
    else:
        q, rem, half = m >> k, m & ((1 << k) - 1), 1 << (k - 1)
        r = q + (1 if rem > half or (rem == half and q & 1) else 0)
    return min(r, cnt - 1)


def wrap(i, n, mode):
    """Integer texel index into a level of n texels -> (border, index).  i within 9 texels of the
    period (the address stage guarantees it)."""
    if mode == 0:
        return 0, i % n
    if mode == 1:
        m = i % (2 * n)
        return 0, m if m < n else 2 * n - 1 - m
    b = int(i < 0 or i >= n) if mode == 3 else 0
    return b, clamp(i, 0, n - 1)


def iclamp(v, n):
    return clamp(v, 0, n - 1)


# --------------------------------------------------------------------------------------------
# Layout (ad_tu_toff, ad_tu_plane, ad_tu_desc offsets)
# --------------------------------------------------------------------------------------------
def roundup_row(w, ra):
    a = (1 << ra) - 1
    return (w + a) & ~a


def toff(i, j, w, tiled, ra):
    """Byte offset of texel (i, j) of 4 bytes in a plane of width w (32-bit wrap)."""
    if tiled:
        tw = (w + 3) >> 2
        return (((j >> 2) * tw + (i >> 2)) * 64 + ((j & 3) * 4 + (i & 3)) * 4) & M32
    return ((j * roundup_row(w, ra) + i) * 4) & M32


def lsize(x, l):
    return max(1, x >> l)


def plane(sz, tiled, ra, l):
    """Bytes of one plane of level l, rounded up to a multiple of 64 (32-bit wrap)."""
    w, h = (sz & 0xFFFF) or 1, (sz >> 16) or 1
    wl, hl = lsize(w, l), lsize(h, l)
    if tiled:
        p = ((wl + 3) >> 2) * ((hl + 3) >> 2) * 64
    else:
        p = roundup_row(wl, ra) * hl * 4
    return ((p + 63) & ~63) & M32


def level_offsets(sz, img, row):
    """O_0..O_12 of a descriptor (as ad_tu_desc.md §4)."""
    tiled = (img >> 8) & 1
    ra = 0 if tiled else row & 3
    is3d = ((img >> 9) & 7) == 2
    cnt = (img >> 16) or 1
    o = [0]
    for l in range(12):
        d = lsize(cnt, l) if is3d else 1
        o.append((o[-1] + plane(sz, tiled, ra, l) * d) & M32)
    return o


# --------------------------------------------------------------------------------------------
# Level of detail (ad_tu_lod, ad_tu_lsel)
# --------------------------------------------------------------------------------------------
def l2(x):
    """256 * msb position + the 8 bits below the msb."""
    n = x.bit_length() - 1
    return 256 * n + (((x << 8) >> n) & 255)


def lod_axis(a, size, en=1):
    """λ of one axis from lanes 0-2's fp32 coordinates a[0..2]; -32768 when m = 0 or not enabled."""
    if not en:
        return -32768
    A = [fx32(x, 16) for x in a]
    m = max(abs(A[1] - A[0]), abs(A[2] - A[0]))
    if m == 0:
        return -32768
    return l2(m) + l2(size) - 4096


def lsel(op, qlod, unn, gather, filt, miplin, mag_lin, min_lin, pas1, cw0, cw2, lam_q, sbias,
         minlod, maxlod, maxl):
    """A lane's level: returns (lvl, lin, fl, lamp, dq)."""
    if op == 0:
        l0 = sat16(fx32(cw2, 8))
    elif op == 1:
        l0 = lam_q if qlod else sat16(lam_q + sat16(fx32(cw2, 8)))
    else:
        l0 = 0
    lamp = sat16(l0 + sbias)
    lam = max(min(lamp, maxlod), minlod)
    if unn:
        lamp = lam = 0
    fl, lin = 0, 0
    if op == 3:
        lvl = min(cw0 & M32, 15)
    elif op == 2:
        lvl = clamp(s32(cw2), 0, maxl)
    elif gather:
        lvl, lin = 0, 1
    elif lam > 0:
        lin = filt & min_lin
        if miplin:
            d = lam >> 8
            if d >= maxl:
                lvl = maxl
            else:
                lvl, fl = d + pas1, lam & 255
        else:
            lvl = min((lam + 127) >> 8, maxl)
    else:
        lvl, lin = 0, filt & mag_lin
    dq = clamp(lam, 0, maxl * 256)
    return lvl, lin, fl, lamp, dq


# --------------------------------------------------------------------------------------------
# Descriptor decode (ad_tu_addr §4)
# --------------------------------------------------------------------------------------------
class Desc:
    def __init__(self, words):
        self.base, self.size, self.image, self.stride, self.samp, self.lod = words[:6]
        self.row = words[7] if len(words) > 7 else 0
        im, sp = self.image, self.samp
        self.w, self.h = (self.size & 0xFFFF) or 1, (self.size >> 16) or 1
        lv = im & 15
        self.levels = 1 if lv == 0 else min(lv, 13)
        f = (im >> 4) & 15
        self.fmt = f if f <= 3 else 0                  # 0 RGBA8, 1 BGRA8, 2 D24, 3 D32F
        self.tiled = (im >> 8) & 1
        vt = (im >> 9) & 7
        self.vt = vt if vt <= 2 else 0                 # 0 2D, 1 2D array, 2 3D (cube: v1 reads 2D)
        self.count = (im >> 16) or 1
        self.ra = 0 if self.tiled else self.row & 3
        self.mu, self.mv, self.mw = sp & 3, (sp >> 2) & 3, (sp >> 4) & 3
        self.mag, self.min, self.mip = (sp >> 6) & 1, (sp >> 7) & 1, (sp >> 8) & 1
        bc = (sp >> 13) & 7
        self.bclass = 1 if bc in (2, 3) else 2 if bc in (4, 5) else 0
        self.unn = (sp >> 16) & 1
        self.sbias = sx(sp >> 19, 13)
        self.minlod = self.lod & 0xFFF
        self.maxlod = 4095 - ((self.lod >> 12) & 0xFFF)
        self.offs = level_offsets(self.size, self.image, self.row)
        if self.unn:
            self.vt = 0
            self.mu = 2 if self.mu < 2 else self.mu
            self.mv = 2 if self.mv < 2 else self.mv
        self.depth = int(self.fmt >= 2)
        self.is3d = int(self.vt == 2)
        self.arr = int(self.vt == 1)


# --------------------------------------------------------------------------------------------
# Footprint (ad_tu_foot) and the address stage (ad_tu_addr)
# --------------------------------------------------------------------------------------------
def foot(op, gather, is3d, tiled, lin, ra, p0, mu, mv, mw, off, x, y, z, cu, cv, cw, wl, hl, dl,
         lbase, pln):
    """Returns (addr[4], bord[4], fu, fv, fw)."""
    du, dv, dw = sx(off, 4), sx(off >> 4, 4), sx(off >> 8, 4)
    fu = fv = fw = 0
    k, bk = 0, 0
    if op == 2:                                                  # texf: integer coordinates
        ii = [iclamp(s32(x) + du, wl)]
        jj = [iclamp(s32(y) + dv, hl)]
        bi = bj = [0]
        if is3d:
            k = iclamp(s32(z) + dw, dl)
        lin = 0
    else:
        if lin:
            a, b = cu - 128, cv - 128
            i0, j0 = (a >> 8) + du, (b >> 8) + dv
            fu, fv = a & 255, b & 255
            wi = [wrap(i0, wl, mu), wrap(i0 + 1, wl, mu)]
            wj = [wrap(j0, hl, mv), wrap(j0 + 1, hl, mv)]
        else:
            wi = [wrap((cu >> 8) + du, wl, mu)]
            wj = [wrap((cv >> 8) + dv, hl, mv)]
        bi, ii = [t[0] for t in wi], [t[1] for t in wi]
        bj, jj = [t[0] for t in wj], [t[1] for t in wj]
        if is3d:
            if lin and not gather:
                c = cw - 128
                kk, fw = (c >> 8) + dw + p0, c & 255
            else:
                kk = (cw >> 8) + dw
            bk, k = wrap(kk, dl, mw)
    addr, bord = [], []
    for t in range(4):
        ti = t & 1 if lin else 0
        tj = t >> 1 if lin else 0
        a = (lbase + k * pln + toff(ii[ti], jj[tj], wl, tiled, ra)) & M32
        addr.append(a)
        bord.append(int(bool(bi[ti] or bj[tj] or bk)))
    return addr, bord, fu, fv, fw


def quad_addr(desc, op8, mask, coords, off):
    """The passes of one quad: a list of dicts with the ta_* fields (one per pass).
    coords: 4 lanes x 5 words (u, v, lod, dref, third)."""
    d = desc
    o = op8 & 3
    gather = int(o == 0 and (op8 >> 3) & 1)
    comp = (op8 >> 4) & 3
    query = (op8 >> 6) & 1
    qlod = int(o == 1 and query)
    nofetch = int(o == 3 or qlod)
    filt = int(not d.depth)
    miplin = int(filt and not gather and not d.unn and d.mip)
    maxl = d.levels - 1
    is3d, arr = d.is3d, d.arr
    lam_q = 0
    if o == 1:
        lu = lod_axis([coords[l][0] for l in range(3)], d.w)
        lv = lod_axis([coords[l][1] for l in range(3)], d.h)
        lw = lod_axis([coords[l][4] for l in range(3)], d.count, is3d)
        lam_q = max(lu, lv, lw)

    def stage(p17, p18):
        lanes = []
        for l in range(4):
            cw0, cw1, cw2, cw3, cw4 = coords[l]
            lvl, lin, fl, lamp, dq = lsel(o, qlod, d.unn, gather, filt, miplin, filt & d.mag,
                                          filt & d.min, p18, cw0, cw2, lam_q, d.sbias, d.minlod,
                                          d.maxlod, maxl)
            if nofetch:
                lin = fl = 0
            wl, hl = lsize(d.w, lvl), lsize(d.h, lvl)
            dl = lsize(d.count, lvl) if is3d else 1
            if d.unn:
                cu, cv = unnorm(cw0), unnorm(cw1)
            else:
                cu = (coord(cw0, d.mu) * wl) >> 16
                cv = (coord(cw1, d.mv) * hl) >> 16
            cw = (coord(cw4, d.mw) * dl) >> 16 if is3d else 0
            if arr:
                ly = clamp(s32(cw4), 0, d.count - 1) if o == 2 else layer(cw4, d.count)
            else:
                ly = 0
            lbase = (d.base + ly * d.stride + (d.offs[lvl] if lvl <= 12 else 0)) & M32
            pln = plane(d.size, d.tiled, d.ra, lvl)
            if nofetch:
                addr, bord, fu, fv, fw = [0] * 4, [0] * 4, 0, 0, 0
            else:
                addr, bord, fu, fv, fw = foot(o, gather, is3d, d.tiled, lin, d.ra, p17, d.mu, d.mv,
                                              d.mw, off, cw0, cw1, cw4, cu, cv, cw, wl, hl, dl, lbase, pln)
            if o == 3:
                if query:
                    val = d.levels
                elif (op8 >> 3) & 1:
                    val = d.count if arr else lsize(d.count, lvl) if is3d else 1
                else:
                    val = (lsize(d.h, lvl) << 16) | lsize(d.w, lvl)
            elif qlod:
                val = ((lamp & 0xFFFF) << 16) | (dq & 0xFFFF)
            else:
                val = 0
            lanes.append(dict(addr=addr, bord=bord, fu=fu, fv=fv, fw=fw, fl=fl, lin=lin, val=val))
        return lanes

    def anyf(lanes, k):
        return any(lanes[l][k] and (mask >> l) & 1 for l in range(4))

    seq = [(0, 0)]
    first = stage(0, 0)
    stages = {(0, 0): first}
    if anyf(first, 'fw'):
        seq.append((1, 0))
    if anyf(first, 'fl'):
        seq.append((0, 1))
        s2 = stage(0, 1)
        stages[(0, 1)] = s2
        if anyf(s2, 'fw'):
            seq.append((1, 1))
    passes = []
    for n, (p17, p18) in enumerate(seq):
        lanes = stages.get((p17, p18)) or stage(p17, p18)
        bil = int(any(lanes[l]['lin'] and (mask >> l) & 1 for l in range(4)))
        ctl = (bil | (d.fmt & 1) << 1 | nofetch << 2 | int(o == 2) << 3 |
               int(n < len(seq) - 1) << 4 | int(n > 0) << 5 | d.bclass << 6 | d.depth << 8 |
               gather << 13 | comp << 14 | qlod << 16 | p17 << 17 | p18 << 18)
        passes.append(dict(
            addr=[a for ln in lanes for a in ln['addr']],
            bord=[b for ln in lanes for b in ln['bord']],
            wts=[(ln['fw'] << 24) | (ln['fl'] << 16) | (ln['fv'] << 8) | ln['fu'] for ln in lanes],
            ctl=ctl, value=[ln['val'] for ln in lanes], mask=mask))
    return passes


# --------------------------------------------------------------------------------------------
# Cache (ad_tu_cache): the texels of a pass
# --------------------------------------------------------------------------------------------
def mem_word(a):
    """The memory model of the testbenches: word a = (a >> 2) * 0x9E3779B1."""
    return ((a >> 2) * 0x9E3779B1) & M32


def mem_bad(a):
    """ad_amb_rom's error predicate (ERR = 1): the 64-byte block b with ((b * 0x9E3779B1) >> 24) == 0x5A."""
    return (((a >> 6) * 0x9E3779B1) & M32) >> 24 == 0x5A


def mem_word_err(a):
    """The memory model with errors: a texel of an errored line reads 0."""
    return 0 if mem_bad(a) else mem_word(a)


def border_texel(depth, fbit, bclass):
    if depth:
        if fbit:
            return ONE_F if bclass == 2 else 0
        return 0x00FFFFFF if bclass == 2 else 0
    return [0, 0xFF000000, 0xFFFFFFFF][bclass]


def cache_texels(p, mem=mem_word):
    ctl = p['ctl']
    bil, fbit, nof = ctl & 1, (ctl >> 1) & 1, (ctl >> 2) & 1
    bclass, depth = (ctl >> 6) & 3, (ctl >> 8) & 1
    out = []
    for s in range(16):
        l, t = s >> 2, s & 3
        if nof or not (p['mask'] >> l) & 1 or (t and not bil):
            out.append(0)
        elif p['bord'][s]:
            out.append(border_texel(depth, fbit, bclass))
        else:
            out.append(mem(p['addr'][s] & ~3))
    return out


# --------------------------------------------------------------------------------------------
# Filter (ad_tu_frnd, ad_tu_fsum, ad_tu_fpre, ad_tu_fword, ad_tu_filter)
# --------------------------------------------------------------------------------------------
def frnd(p, sh, neg=0):
    """fp32 of p * 2^-sh rounded to nearest even (p < 2^80, result normal); 0 for p = 0."""
    if p == 0:
        return 0
    n = p.bit_length() - 1
    if n <= 23:
        mant = p << (23 - n)
    else:
        k = n - 23
        mant, rem, half = p >> k, p & ((1 << k) - 1), 1 << (k - 1)
        if rem > half or (rem == half and mant & 1):
            mant += 1
        if mant == 1 << 24:
            mant >>= 1
            n += 1
    return (neg << 31) | ((n - sh + 127) << 23) | (mant & 0x7FFFFF)


def unorm8(b):
    return frnd(b * 0x0101010101, 40)


def d24f(c):
    return frnd(c * ((1 << 48) + (1 << 24) + 1), 72)


def qfix(v16):
    v = sx(v16, 16)
    return frnd(abs(v), 8, int(v < 0))


def chan_byte(texel, ch, bgra):
    b = ch ^ 2 if bgra and ch in (0, 2) else ch
    return (texel >> (8 * b)) & 255


def bil_r(a, b, c, dd, fu, fv):
    return (a * (256 - fu) + b * fu) * (256 - fv) + (c * (256 - fu) + dd * fu) * fv


class Filter:
    """Holds the lanes' sums between the passes of a quad."""

    def __init__(self):
        self.A = [[0] * 4 for _ in range(4)]

    def pass_(self, texels, wts, ctl, value, mask):
        """One pass; returns the 16 words on the last pass, else None."""
        bil, fbit, nof, more = ctl & 1, (ctl >> 1) & 1, (ctl >> 2) & 1, (ctl >> 4) & 1
        notfirst, depth, gather = (ctl >> 5) & 1, (ctl >> 8) & 1, (ctl >> 13) & 1
        comp, qlod, p17, p18 = (ctl >> 14) & 3, (ctl >> 16) & 1, (ctl >> 17) & 1, (ctl >> 18) & 1
        out = []
        for l in range(4):
            tx = texels[4 * l:4 * l + 4]
            w = wts[l]
            fu, fv, fl, fw = w & 255, (w >> 8) & 255, (w >> 16) & 255, (w >> 24) & 255
            if not notfirst and not more:
                W = 65536
            else:
                W = (fw if p17 else 256 - fw) * (fl if p18 else 256 - fl)
            for ch in range(4):
                bb = [chan_byte(t, ch, fbit) for t in tx]
                R = bil_r(bb[0], bb[1], bb[2], bb[3], fu, fv) if bil else bb[0] * 65536
                self.A[l][ch] = (self.A[l][ch] if notfirst else 0) + R * W
            if more:
                continue
            m = (mask >> l) & 1
            v = value[l]
            if not m:
                words = [0, 0, 0, 0]
            elif nof and qlod:
                words = [qfix(v & 0xFFFF), qfix(v >> 16), 0, 0]
            elif nof:
                words = [v, 0, 0, 0]
            elif gather:
                order = [tx[2], tx[3], tx[1], tx[0]]
                if depth:
                    words = [(t if fbit else d24f(t & 0xFFFFFF)) if comp == 0 else
                             (ONE_F if comp == 3 else 0) for t in order]
                else:
                    words = [unorm8(chan_byte(t, comp, fbit)) for t in order]
            elif depth:
                t = tx[0]
                words = [t if fbit else d24f(t & 0xFFFFFF), 0, 0, ONE_F]
            else:
                words = [frnd(self.A[l][ch] * 0x0101010101, 72) for ch in range(4)]
            out += words
        return None if more else out


# --------------------------------------------------------------------------------------------
# Whole TU
# --------------------------------------------------------------------------------------------
def tu_quad(desc, op8, mask, coords, off, mem=mem_word):
    f = Filter()
    res = None
    for p in quad_addr(desc, op8, mask, coords, off):
        res = f.pass_(cache_texels(p, mem), p['wts'], p['ctl'], p['value'], p['mask'])
    return res


if __name__ == '__main__':
    # self checks of the conversions against plain arithmetic
    import struct

    def f2b(x):
        return struct.unpack('<I', struct.pack('<f', x))[0]

    def b2f(b):
        return struct.unpack('<f', struct.pack('<I', b))[0]
    for b in range(256):
        assert b2f(unorm8(b)) == b2f(f2b(b / 255.0)), b
    for b in range(256):
        assert frnd(b * (1 << 32) * 0x0101010101, 72) == unorm8(b)
    for c in (0, 1, 2, 12345, (1 << 24) - 2, (1 << 24) - 1):
        assert d24f(c) == f2b(c / 16777215.0), c
    assert fx32(f2b(1.5), 8) == 384 and fx32(f2b(-1.5), 8) == -384 and fx32(f2b(-0.001), 8) == -1
    assert coord(f2b(1.25), 0) == 1 << 22 and coord(f2b(-0.25), 0) == 3 << 22
    assert layer(f2b(2.5), 8) == 2 and layer(f2b(3.5), 8) == 4 and layer(f2b(100.0), 8) == 7
    assert wrap(-1, 4, 1) == (0, 0) and wrap(4, 4, 1) == (0, 3) and wrap(-1, 4, 0) == (0, 3)
    assert wrap(-1, 4, 3) == (1, 0)
    assert qfix(0xFF80) == f2b(-0.5)
    print('tumodel self-check OK')
