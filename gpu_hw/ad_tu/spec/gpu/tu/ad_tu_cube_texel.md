# ad_tu_cube_texel

> **Status in ad_tu v1: DEFERRED (no RTL).**  Child of ad_tu_foot for cube faces; deferred with ad_tu_cube.
> The text below is the original design intent, kept (renamed) so the block can be picked up later.
> References in it to `include/*.vh`, `docs/ghci.md`, the `am_*` arithmetic library and the `tumodel`
> functions describe the original project; v1's model is `sim/model/tumodel.py` and plain Verilog arithmetic.


RTL: `rtl/gpu/tu/ad_tu_cube_texel.v`.  Parent: ad_tu_foot (the four texels of a cube footprint).

## 1. Purpose and place

A texel of a cube face's bilinear footprint, taking a texel beyond one edge from the adjacent face; it replaces the function `tu_cube_texel` of include/ad_tu_fn.vh (the reference model tumodel cube_texel).  Written with the shared arithmetic (docs/style.md, "Arithmetic").

## 2. Parameters

None.

## 3. Ports

`tface` (3), `i` (24, signed), `j` (24, signed), `n` (16) / `t` (35, {face, i, j}): 5 ports.

## 4. Behaviour

On the face: {face, i, j}; beyond one edge: the adjacent face and i', j' from CUBE_ADJ (0, n − 1, a or n − 1 − a, am_sub); beyond two (a corner): the face's own corner texel (i and j clamped).

## 5. State machine

None (combinational).

## 6. Latency and throughput

Combinational.

## 7. Corner cases and errors

None beyond 4.

## 8. What the TB checks

The module against the former function on 1,000,000 random inputs, 0 errors (2026-10-25).

## 9. References

`spec/gpu/tu/ad_tu_addr.md`, `spec/gpu/tu/ad_tu_foot.md`, the reference model tumodel.

## 10. Status

Implemented (amaterrace-gpu, 2026-10-25).
