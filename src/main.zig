const std = @import("std");
const versions = @import("t3_semver");
const Text = []const u8;
const Value = std.json.Value;
const Allocator = std.mem.Allocator;

extern fn compare_en_us([*]const u8, i32, [*]const u8, i32) c_int;

fn collate(a: Text, b: Text) error{CollationFailed}!i8 {
    // CLI argument bytes are bounded below i32 range before dispatch.
    const value = compare_en_us(a.ptr, @intCast(a.len), b.ptr, @intCast(b.len));
    if (value < -1 or value > 1) return error.CollationFailed;
    return @intCast(value);
}

fn run(a: Allocator, row: []const Value) !Value {
    for (row) |v| if (v != .string) return error.ExpectedString;
    if (row.len < 2 or row.len > 3) return error.InvalidRequestLength;
    const op = row[0].string;
    const input = row[1].string;
    if (row.len == 2) {
        if (std.mem.eql(u8, op, "normalize")) return .{ .string = try versions.normalize(a, input) };
        if (std.mem.eql(u8, op, "parse")) {
            const v = try versions.parse(a, input) orelse return .null;
            var object = Value{ .object = .empty };
            try object.object.put(a, "major", .{ .float = v.major });
            try object.object.put(a, "minor", .{ .float = v.minor });
            try object.object.put(a, "patch", .{ .float = v.patch });
            var ids = std.json.Array.init(a);
            for (v.prerelease) |id| try ids.append(.{ .string = id });
            try object.object.put(a, "prerelease", .{ .array = ids });
            return object;
        }
    } else {
        const other = row[2].string;
        if (std.mem.eql(u8, op, "compare")) {
            const n = try versions.compare(a, input, other, collate);
            return if (std.math.isFinite(n)) .{ .float = n } else .null;
        }
        if (std.mem.eql(u8, op, "satisfies")) return .{ .bool = try versions.satisfies(input, other) };
    }
    return error.UnknownRequest;
}

fn batch(a: Allocator, input: Text) !Text {
    if (input.len > 32768) return error.BatchTooLarge;
    const rows = try std.json.parseFromSliceLeaky([]const []const Value, a, input, .{});
    if (rows.len == 0 or rows.len > 128) return error.InvalidBatchLength;
    const output = try a.alloc(Value, rows.len);
    for (rows, output) |row, *response| response.* = try run(a, row);
    return std.json.Stringify.valueAlloc(a, output, .{});
}

pub fn main(init: std.process.Init) !u8 {
    const a = init.arena.allocator();
    const args = try init.minimal.args.toSlice(a);
    if (args.len != 2) {
        std.debug.print("usage: t3-semver JSON_ARRAY\n", .{});
        return 2;
    }
    const replies = batch(a, args[1]) catch |err| {
        std.debug.print("{s}\n", .{@errorName(err)});
        return 2;
    };
    try std.Io.File.stdout().writeStreamingAll(init.io, replies);
    try std.Io.File.stdout().writeStreamingAll(init.io, "\n");
    return 0;
}
