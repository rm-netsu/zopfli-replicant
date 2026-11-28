//! Adler-32 checksum (RFC 1950, section 9.1.1) — the package's own
//! dependency-free copy. Upstream Zopfli carries this routine privately
//! in `src/zopfli/zlib_container.c` (it does not call zlib), and this
//! port keeps the same shape: accumulate a batch of at most 5550 bytes
//! in 32-bit sums, then reduce modulo 65521. 5550 is upstream's
//! `sums_overflow` — the largest batch for which neither sum can
//! overflow `unsigned` even in the all-0xFF worst case, so the
//! batched loop and a byte-at-a-time reduction produce identical
//! values (verified by the cross-check test below).
//!
//! The algorithm is fully specified by RFC 1950 and is identical across
//! every zlib and Zopfli release; carrying it here keeps the package
//! independent of the zlib-replicant engine.

const std = @import("std");

/// Largest prime smaller than 65536 (the Adler-32 modulus).
pub const BASE: u32 = 65521;

/// Upstream `sums_overflow`: the maximum bytes accumulated before a
/// modulo reduction. After a reduction both sums are at most BASE-1
/// (65520), so a batch of n all-0xFF bytes bounds the sums at
/// s1 <= 65520 + 255n and s2 <= 65520 + n*65520 + 255*n*(n+1)/2.
/// For n = 5550 the s2 bound is 4,291,727,895 < 2^32 - 1, so neither
/// sum can overflow u32 and the batched loop produces exactly the
/// values of a byte-at-a-time reduction (cross-checked below).
const SUMS_OVERFLOW: usize = 5550;

/// Initial checksum value: s1 = 1, s2 = 0.
pub const init: u32 = 1;

/// Updates an Adler-32 checksum with `data`, mirroring zlib's
/// `adler32(adler, buf, len)` signature. Pass `init` (1) to start a
/// fresh checksum; feeding the result back in continues it, so
/// chunked and one-shot computations agree exactly.
pub fn adler32(adler_in: u32, data: []const u8) u32 {
    var s1: u32 = adler_in & 0xffff;
    var s2: u32 = (adler_in >> 16) & 0xffff;
    var rest = data;
    while (rest.len > 0) {
        const amount = @min(rest.len, SUMS_OVERFLOW);
        for (rest[0..amount]) |byte| {
            s1 += byte;
            s2 += s1;
        }
        rest = rest[amount..];
        s1 %= BASE;
        s2 %= BASE;
    }
    return (s2 << 16) | s1;
}

test "RFC 1950 test vector and the empty input" {
    // The classic reference value adler32("123456789") = 0x091E01DE.
    try std.testing.expectEqual(@as(u32, 0x091E01DE), adler32(init, "123456789"));
    try std.testing.expectEqual(@as(u32, 0x11E60398), adler32(init, "Wikipedia"));
    // Empty input leaves the checksum at its initial value.
    try std.testing.expectEqual(@as(u32, 1), adler32(init, ""));
}

test "chunked updates agree with a one-shot computation" {
    // Deterministic patterned input; split inside the suite, not at a
    // batch boundary, to exercise the carry-in path.
    const input = std.heap.page_allocator.alloc(u8, 100_000) catch unreachable;
    defer std.heap.page_allocator.free(input);
    for (input, 0..) |*byte, i| byte.* = @truncate((i * 7 + 13) % 256);

    const one_shot = adler32(init, input);
    try std.testing.expectEqual(@as(u32, 0xEFF7944F), one_shot);

    var running = adler32(init, input[0..40_000]);
    running = adler32(running, input[40_000..]);
    try std.testing.expectEqual(one_shot, running);

    // Byte-per-chunk updates (the degenerate chunking) agree too.
    var degenerate = init;
    for (input) |byte| degenerate = adler32(degenerate, &.{byte});
    try std.testing.expectEqual(one_shot, degenerate);
}

test "batched reduction matches the naive byte-at-a-time reduction" {
    // Cross-check the 5550-byte batching against the textbook loop on
    // inputs far larger than one batch, including the all-0xFF worst
    // case that the batch bound is derived for.
    const naive = struct {
        fn checksum(data: []const u8) u32 {
            var a: u32 = 1;
            var b: u32 = 0;
            for (data) |byte| {
                a += byte;
                if (a >= BASE) a -= BASE;
                b += a;
                if (b >= BASE) b -= BASE;
            }
            return (b << 16) | a;
        }
    }.checksum;

    const worst = [_]u8{0xFF} ** 20_000;
    try std.testing.expectEqual(@as(u32, 0x9F51D664), adler32(init, &worst));
    try std.testing.expectEqual(naive(&worst), adler32(init, &worst));

    const pseudo = std.heap.page_allocator.alloc(u8, 50_000) catch unreachable;
    defer std.heap.page_allocator.free(pseudo);
    var state: u32 = 0x1234_5678;
    for (pseudo) |*byte| {
        state = state *% 1664525 +% 1013904223;
        byte.* = @truncate(state >> 16);
    }
    try std.testing.expectEqual(naive(pseudo), adler32(init, pseudo));
}
