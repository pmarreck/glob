// A fresh instance owns all memory for one request. The host writes the
// pattern followed by newline-delimited candidate paths. No file or process API.
const std = @import("std");
const globlike = @import("globlike");
const brace = @import("brace.zig");
const traversal = @import("traversal.zig");

var input: [4096]u8 = undefined;
var counts: [64]u8 = undefined;
var scratch: [512 * 1024]u8 = undefined;

export fn buffer() [*]u8 {
    return &input;
}

// Returns a pointer to per-path multiplicities, 0 for invalid syntax or
// 1 for a resource limit. Neither pointer survives the instance.
// @big_o {"function":"demo::expand","id":"demo_candidates","n":"candidate paths","m":"expanded patterns","work":"candidate visits","model":"O(n*m)"}
export fn expand(length: u32, options: u32) usize {
    if (length > input.len) return 1;
    var lines = std.mem.splitScalar(u8, input[0..length], '\n');
    const source = lines.next() orelse return 0;
    if (source.len > 96) return 1;
    var pool = std.heap.FixedBufferAllocator.init(&scratch);
    const arena = pool.allocator();
    const alternatives = brace.expand(arena, source) catch return 1;
    if (alternatives.items.len > 32) return 1;
    @memset(&counts, 0);
    for (alternatives.items) |alternative| {
        const compiled = globlike.compile(arena, alternative, .{ .case_insensitive = options & 4 != 0 }) catch return 1;
        var pattern = switch (compiled) {
            .diagnostic => return 0,
            .pattern => |p| p,
        };
        defer pattern.deinit();
        var paths = lines;
        var i: usize = 0;
        while (paths.next()) |path| : (i += 1) {
            if (i >= counts.len) return 1;
            if (options & 1 == 0 and !traversal.dotPathAllowed(alternative, path)) continue;
            switch (pattern.matches(path)) {
                .matched => |hit| counts[i] += @intFromBool(hit),
                .diagnostic => return 0,
            }
        }
    }
    return @intFromPtr(&counts);
}
