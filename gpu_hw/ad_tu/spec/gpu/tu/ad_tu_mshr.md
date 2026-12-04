# ad_tu_mshr

RTL: `rtl/gpu/tu/ad_tu_mshr.v`.  Parent: ad_tu_cache.

## 1. Purpose and place

Miss status holding registers of the texture cache: the lines being fetched.  Lookups are combinational, the entries registered.  Children: `rec_arbiter` (the lowest free entry, the CAM matches), `ad_popcount` (the count) — both ad_common.

## 2. Parameters

| Name | Default | Meaning |
| --- | --- | --- |
| `N` | `4` | Entries (≥ 2). |
| `LW` | `27` | Line address width. |

## 3. Ports

| Name | Dir | Width | Meaning |
| --- | --- | --- | --- |
| `clk`, `rst_n` | in | 1 | Clock, synchronous reset. |
| `inv` | in | 1 | The entries in flight become stale. |
| `check_line` / `check_hit`, `check_idx` | in / out | LW / 1, log2 N | Is the line in flight (an entry refilling this cycle does not count). |
| `alloc_valid`, `alloc_line` / `alloc_ready`, `alloc_idx`, `alloc_merged` | in / out | | Record a miss (the request is taken this cycle): a line in flight merges (no new entry; ready even when full), else the lowest free entry (an entry refilling this cycle is free). |
| `alloc_wait` | in | 1 | The request is offered but not taken: its free entry is reserved, so `alloc_idx` (the AMB tag) holds until it is taken. |
| `refill_valid`, `refill_idx`, `refill_error` | in | | A response for an entry in flight: frees it. |
| `ready_valid`, `ready_line`, `ready_idx`, `ready_error`, `ready_stale` | out | | The refilled entry's line, error flag, and whether `inv` came while it was in flight. |
| `active`, `active_count`, `empty`, `full` | out | N, log2 N + 1, 1, 1 | Status. |

## 4. Behaviour

As §3.  A refill and an allocation in the same cycle may reuse the entry (the AMB protocol allows a tag again once its response is delivered).  A waiting request reserves the entry it was offered with (only when one is free), so the tag stays constant while `req_valid` waits for `req_ready` (AMB: payload held until taken).  The data of a refill goes from the response bus to the cache directly (no data held here).

## 8. What the TB checks

Through `tb_ad_tu_cache` / `tb_ad_tu` (up to 4 lines in flight, out-of-order responses, errors, invalidates).  Formal (`formal/ad_tu_mshr`, N 4, proven): the state equals a shadow kept from the interface alone; no line in two live entries; lookups find exactly the live entries of the line; allocations take free entries; a waiting request keeps its entry; count, full and empty agree; stale and line reported correctly.  (The reservation was added after formal/ad_tu_cache found the tag of a waiting request moving when a refill freed a lower entry.)  `MUT_MSHR_NOMERGE` fails it.

## 10. Status

v1 implemented.  Changes from the original: the quad tracking (`QUAD_ID_W`, `alloc_quad_id`, `mshr_ready_mask`) and the data path (`refill_data`, `mshr_ready_data`) are removed — the cache holds one pass and takes data from the response bus; `inv` marks entries stale instead of resetting them (a response still arrives for each request).
