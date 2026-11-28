# zopfli-replicant

The native Zopfli engine, extracted from the zlib-fingerprint project
into a standalone package.

A byte-exact, fully native Zig implementation of the complete Zopfli
optimizer for **every official historical release** — 1.0.0, 1.0.1,
1.0.2 and 1.0.3. No external executable is spawned and no algorithmic
upstream C source is compiled into the build: LZ77 optimization, block
splitting, the bounded package-merge code-length kernel and the full
DEFLATE serialization all run in Zig. Only libc (`malloc`/`free`/`log`)
and libm are linked as runtime support. The RFC 1950 container and
Adler-32 checksum are computed by the package's own `src/adler32.zig`
(a faithful port of upstream `zlib_container.c`, which computes the
checksum itself and never calls zlib), so **the package has no
dependencies**.

The package is **self-contained for differential verification**: `zig
build` produces the harness tools, `zig build test` runs the in-package
unit tests, and `scripts/` holds the suites that verify the engine
against independent oracles (the official release CLIs and the original
upstream C kernel). Everything locates its tools and reference binaries
through `scripts/refenv.py`, which understands both this standalone
package and the enclosing zlib-fingerprint repository layout (and the
`$ZOPFLI_REF_BINARIES` / `$ZOPFLI_REFS` overrides).

## API

```zig
const std = @import("std");
const zopfli = @import("zopfli-replicant");

pub fn main() !void {
    const input = "The quick brown fox jumps over the lazy dog. " ** 16;

    // Byte-identical to the official zopfli 1.0.3 CLI invoked as
    // `zopfli --zlib -c --i15 file` (default options, 15 iterations).
    const stream = try zopfli.compress(
        std.heap.page_allocator, input, 15, .v1_0_3);
    defer std.heap.page_allocator.free(stream);
}
```

* `compress(allocator, input, iterations, variant)` — one-shot
  compression exactly like the official `zopfli-<version>` CLI with
  `--zlib -c --i<iterations>`. Returns an owned zlib (RFC 1950) stream.
* `ZopfliRelease` — the historical behaviour selector (`.v1_0_0` …
  `.v1_0_3`), with `ZopfliRelease.parse(str)` for CLI-style arguments
  and `default_release` as the 1.0.3 shorthand.
* `compressDefault(allocator, input, iterations)` — backwards-compatible
  1.0.3 entry point.
* `Error` — `{ InvalidIterations, CompressionFailed, OutOfMemory,
  EmptyInputRejected }`; 1.0.0/1.0.1 reproduce the official CLI's
  refusal of empty files.

Iteration counts are validated as `1..500` like the upstream CLI.
Consumers can additionally fetch the differential harness tools via
`dependency.artifact("zzopfli")` and `dependency.artifact("zkatajainen")`.

## Release variants

`src/release.zig` defines the explicit `ZopfliRelease` variant, carried
in the options struct through the whole core (there is no mutable
global switch):

| Functionality | Variant differences |
|---|---|
| `container.zig` | header bytes `78 01` (FLEVEL=0, 1.0.0/1.0.1) vs `78 da` (FLEVEL=3, 1.0.2+) |
| `deflate_tree_encode.zig` | `addDynamicTreeLegacy` reproduces 1.0.0's fixed-strategy tree encoder; 1.0.1+ use the 8-strategy search; `calculateTreeSize(.v1_0_0)` preserves upstream's byte-accounted size quirk |
| `deflate_dynamic.zig` | 1.0.0: raw histogram; 1.0.1: always `OptimizeHuffmanForRle`; 1.0.2+: try both, keep smaller (`tryOptimize`) |
| `deflate_block_size.zig` / `deflate_cost.zig` | btype-2 cost per variant; `calculateBlockSizeAutoType` only used by 1.0.2+ |
| `blocksplitter.zig` | 1.0.0/1.0.1 cost splits as dynamic-only blocks; 1.0.2+ use auto-type costs |
| `deflate_driver.zig` | 1.0.0/1.0.1: `DeflateSplittingFirst` + small-store fixed-tree recomparison, 20,000,000-byte master blocks, empty input emits nothing; 1.0.2+: merged-store double splitting, auto-type emission, 1,000,000-byte master blocks, fixed empty block |
| `squeeze_forward.zig` | legacy pruning expression (`costs[j+k] - costs[j] <= mincost`) for 1.0.0/1.0.1 |
| `native.zig` | empty input rejected for 1.0.0/1.0.1 (upstream CLI refuses empty files) |

1.0.2 and 1.0.3 share one code path (their only source difference is a
`malloc` cast); the enclosing zlib-fingerprint search collapses the
1.0.2 profile into the 1.0.3 representative and reports the group range
`zopfli 1.0.2-1.0.3` on a match.

## Module boundaries

| Component | Implementation | Status |
|---|---|---|
| RFC 1950 header, FLEVEL, checksum and trailer | `container.zig` + the package's own `adler32.zig` (port of upstream `zlib_container.c`) | Native and active |
| Original Zopfli bit-output primitives | `bitstream.zig`, `deflate_tree_encode.zig` | Native and active |
| Rolling hash / match-chain primitives | `hash.zig` | Native, active through the original C ABI |
| Longest-match result caching and sublength encoding | `cache.zig` | Native, active through the original C ABI |
| LZ77 store lifecycle, token append, DEFLATE symbol mapping, cumulative histograms | `lz77_store.zig` | Native and active |
| Greedy and lazy LZ77 parse | `lz77_greedy.zig` | Native and active |
| Longest-match search, hash-chain switching, match-cache lookup/storage | `lz77_match.zig` | Native and active |
| Match-distance assertion / verification | `lz77_match.zig` | Native and active |
| Optimal path backtracking and token replay | `squeeze_path.zig` | Native and active |
| Squeeze symbol statistics, deterministic frequency perturbation and entropy | `squeeze_stats.zig` | Native and active |
| Fixed/dynamic LZ77 token cost models and minimum-cost probing | `squeeze_stats.zig` | Native and active |
| Forward dynamic-programming LZ77 optimization and long-repeat shortcut | `squeeze_forward.zig` | Native and active |
| Canonical Huffman symbol numbering and entropy | `tree.zig` | Native, active through the original C ABI |
| Length-limited Huffman bit lengths (bounded package-merge) | `katajainen.zig` | Native and active; upstream `katajainen.c` excluded, verified 4042/4042 byte-exact |
| Optimal LZ77 iterative and fixed-tree optimization | `squeeze_optimal.zig` | Native and active; upstream `squeeze.c` excluded |
| Block partitioning, split-point search, sorting and boundary conversion | `blocksplitter.zig` | Native and active; upstream `blocksplitter.c` excluded |
| Huffman frequency RLE optimization, fixed-tree lengths, distance-code compatibility patch | `deflate_rle.zig` | Native and active |
| Bit cost of LZ77 block symbols and automatic stored/fixed/dynamic cost selection | `deflate_cost.zig` | Native and active |
| Dynamic Huffman header RLE, eight coding strategies, tree-size calculation and bit output | `deflate_tree_encode.zig` | Native and active |
| Huffman emission of LZ77 literals, lengths, distances and extra bits | `deflate_lz77_output.zig` | Native and active |
| Dynamic Huffman code-length search and RLE accept/reject decision | `deflate_dynamic.zig` | Native and active |
| Stored/fixed/dynamic DEFLATE block-size model | `deflate_block_size.zig` | Native and active |
| Stored-block bytes, fixed/dynamic block serialization and automatic block choice | `deflate_blocks.zig` | Native and active |
| DEFLATE part/master-block control flow, both rounds of block splitting | `deflate_driver.zig` | Native and active; upstream `deflate.c` excluded |
| Historical release variants (1.0.0–1.0.3), options, container headers, master-block sizes | `release.zig` | Native and active |
| Release-aware verbose diagnostics (no C `stderr` dependency) | `verbose.zig` | Native and active |

The native entry point is `src/native.zig`: it constructs the upstream
default options (a faithful port of `util.c`'s `ZopfliInitOptions`),
calls the Zig DEFLATE driver directly and wraps the raw stream in the
RFC 1950 container. Its root forces every engine module into the import
graph, so consumer builds surface compile errors anywhere in the engine
and test builds collect every module's test blocks.

All public entry points from upstream `lz77.c` are native Zig; that C
translation unit is excluded from the production build. The Zig store
retains power-of-two allocation growth and 288/32-symbol histogram
boundaries. The native match finder preserves the 8192-link chain
limit, secondary hash and longest-match cache. Conditional guards in
the vendor reference are retained for focused source-level comparisons.
The complete `squeeze.c` implementation has been moved to Zig, including
path reconstruction, statistic updates, deterministic RNG, both token
cost models, dynamic-programming forward pass and iterative
optimization. The `float` cost table, callback order, strict
comparisons, long-repetition shortcut and frequency perturbation follow
Zopfli 1.0.3. The block splitter and DEFLATE block-cost estimator are
fully in Zig. The native encoder implements histogram smoothing for
RLE, fixed Huffman code lengths and the two-distance-code compatibility
rule. The block symbol cost model runs in Zig for short and
histogram-accelerated large token ranges, as does
`ZopfliCalculateBlockSizeAutoType`. The dynamic Huffman-tree header
encoder (`EncodeTree`), its eight RLE strategy variants, size estimator
and `AddDynamicTree` are Zig implementations. The LZ77 data-bit emitter
(`AddLZ77Data`) also runs in Zig with the same bit-level writer as the
tree header. Dynamic code-length generation, the RLE-optimized histogram
comparison, and `ZopfliCalculateBlockSize` for all three block types are
native. `deflate_blocks.zig` serializes every block type;
`deflate_driver.zig` preserves both block-splitting rounds and the
1,000,000-byte master-block boundary.

The original upstream 1.0.3 source distribution lives at
`binaries/vendor/zopfli-zopfli-1.0.3/`, retaining its Apache-2.0
`COPYING` and copyright notices. New code is based on the source of
version 1.0.3 and the inter-release diffs of the official tags (see the
`EQUIVALENCE.md` of the enclosing zlib-fingerprint repository).

## Differential-testing infrastructure

| Suite | Oracle | Result |
|---|---|---|
| `scripts/diff_zopfli_native.py` | the official release CLIs of 1.0.0–1.0.3 (full streams, every release variant, round-trip decompression) | `356/356` byte-exact in the delivery environment |
| `scripts/diff_katajainen.py` | the original upstream `katajainen.c` compiled as `scripts/katajainen_ref.c` (empty/minimal/equal/skewed/boundary/random vectors, the 2^55 rejection boundary) | `4042/4042` byte-exact |
| `scripts/version_matrix.py` (+ `scripts/merge_matrix.py` for `--from/--to` chunked runs) | the four official CLIs vs the native variants over a deterministic corpus (release equivalence groups, per-pair minimal reproducers) | `results/version-matrix.json` |
| `scripts/zopfli_matrix_ext.py` | official CLIs vs native at off-baseline iterations and a 24 MiB mixed corpus (resumable journal) | `results/zopfli-matrix-ext.json` |
| `scripts/probe_zopfli_iterations.py` | iteration-coverage probe (1–30, 50) on six deterministic fixtures | `results/zopfli-iterations-probe.json` |
| `scripts/zopfli_ordering_bench.py` | latency + iteration-coverage measurements backing the search order | `results/zopfli-ordering-bench.json` |

Build the official reference CLIs with `bash
binaries/build-references.sh`, then run e.g. `python3
scripts/diff_zopfli_native.py` and `python3
scripts/diff_katajainen.py`. The byte-level equivalence matrix is
described in the enclosing repository's `EQUIVALENCE.md`; its report is
`results/version-matrix.json`.

This is a finite regression result, not a formal guarantee of every
Zopfli feature or cross-platform floating-point behavior.

## Relationship to zlib-fingerprint

This package was extracted from the
[zlib-fingerprint](https://github.com/rm-netsu/zlib-fingerprint) project,
which consumes it as the dependency name `zopfli-replicant` and installs
the `zzopfli`/`zkatajainen` harness tools into the repository's
`zig-out/bin`. The search-side integration (profiles, iteration
schedules, header hints) lives in the enclosing repository.
