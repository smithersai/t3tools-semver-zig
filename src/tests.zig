const std = @import("std");
const v = @import("root.zig");
const t = std.testing;
const Text = []const u8;
const overflow: [400]u8 = @splat('9');

fn normalized(raw: Text, expected: Text) !void {
    const text = try v.normalize(t.allocator, raw);
    defer t.allocator.free(text);
    try t.expectEqualStrings(expected, text);
}

test "normalization pads nonempty cores and takes only the first suffix" {
    try normalized(" .. ", "");
    try normalized("-rc", "-rc");
    try normalized("v20", "v20.0.0");
    try normalized(" 1 .. 2 -rc1-more", "1.2.0-rc1");
    try normalized("a.b.c.d-", "a.b.c.d");
    try normalized("\u{feff}2\u{3000}.\u{2028}0\u{a0}", "2.0.0");
    try normalized("\u{0085}1\u{200b}", "\u{0085}1\u{200b}.0.0");
}

test "parser skips empty segments, keeps spelling of prerelease identifiers" {
    const parsed = (try v.parse(t.allocator, " .v01 . . 2 . - rc. .03 .-discard")) orelse return error.ExpectedVersion;
    defer parsed.deinit(t.allocator);
    try t.expectEqual(@as(f64, 1), parsed.major);
    try t.expectEqual(@as(f64, 2), parsed.minor);
    try t.expectEqual(@as(f64, 0), parsed.patch);
    try t.expectEqual(@as(usize, 2), parsed.prerelease.len);
    try t.expectEqualStrings("rc", parsed.prerelease[0]);
    try t.expectEqualStrings("03", parsed.prerelease[1]);
}

test "parser rejects invalid cores and non-finite values" {
    for ([_]Text{ "", "...", "-a", "1.2.3.4", "V1", "vv1", "v 1", "1+build", "1e2", &overflow }) |value| {
        try t.expect(try v.parse(t.allocator, value) == null);
    }
}

fn binary(left: Text, right: Text) error{CollationFailed}!i8 {
    return switch (std.mem.order(u8, left, right)) {
        .lt => -1,
        .eq => 0,
        .gt => 1,
    };
}

fn failing(_: Text, _: Text) error{CollationFailed}!i8 {
    return error.CollationFailed;
}

const Case = struct { Text, Text, f64 };

test "numeric differences and prerelease precedence do not require a locale" {
    for ([_]Case{
        .{ "20", "9", 11 },
        .{ "1.2", "1.10", -8 },
        .{ "1.2.9", "1.2.6", 3 },
        .{ "1.0.0-2", "1.0.0-10", -8 },
        .{ "1-2", "1-a", -1 },
        .{ "1-a", "1-2", 1 },
        .{ "2-1", "2-1.0", -1 },
        .{ "2-1.1", "2-1", 1 },
        .{ "2-01", "2-1", 0 },
        .{ "1", "1-rc", 1 },
        .{ "1-rc", "1", -1 },
        .{ "v1", "1.0.0-..", 0 },
        .{ "9007199254740993", "9007199254740992", 0 },
    }) |case| {
        try t.expectEqual(case[2], try v.compare(t.allocator, case[0], case[1], failing));
    }
    const huge = std.fmt.comptimePrint("1-{s}", .{overflow});
    try t.expect(std.math.isNan(try v.compare(t.allocator, huge, huge, failing)));
}

test "collate the original input on failure and individual text identifiers on success" {
    try t.expectEqual(@as(f64, -1), try v.compare(t.allocator, " z", "x", binary));
    try t.expectEqual(@as(f64, 1), try v.compare(t.allocator, "1-a.z", "v1-a.b", binary));
    try t.expectError(error.CollationFailed, v.compare(t.allocator, "1-a", "1-b", failing));
    try t.expectError(error.CollationFailed, v.compare(t.allocator, "1", "nightly", failing));
}

test "alternative groups, exact boundaries and ECMAScript whitespace" {
    const range = " ^22.16 || ^23.11 || >=24.10\u{feff}<26 || ";
    for ([_]Text{ "v22.16", "22.20.0", "23.11", "24.10.0-rc-1", "25.9" }) |version| {
        try t.expect(try v.satisfies(version, range));
    }
    for ([_]Text{ "22.15", "23.10.9", "24.9.9", "26", "24.11.1+", "25-", "25-α" }) |version| {
        try t.expect(!try v.satisfies(version, range));
    }
    try t.expect(try v.satisfies("1", ">0 <=1 =v1"));
    try t.expect(!try v.satisfies("1", ">1"));
    try t.expect(!try v.satisfies("1", "<=0"));
    try t.expect(!try v.satisfies("1", "=0"));
    try t.expect(!try v.satisfies("1", "1\u{0085}1"));
}

test "caret compatibility treats zeros as significant" {
    try t.expect(try v.satisfies("0.2.99", "^0.2.3"));
    try t.expect(!try v.satisfies("0.3", "^0.2.3"));
    try t.expect(try v.satisfies("0.0.3", "^0.0.3"));
    try t.expect(!try v.satisfies("0.0.4", "^0.0.3"));
    try t.expect(!try v.satisfies("0.0.1", "^0"));
    try t.expect(try v.satisfies(&overflow, std.fmt.comptimePrint("^{s}", .{overflow})));
}

test "range grammar rejects normalization shortcuts and unsupported comparators" {
    for ([_]Text{ "", " || ", ">= 1", "==1", "1-x", "1.2.3.4", "1.", "1.0.", ".1", "~1" }) |range| {
        try t.expect(!try v.satisfies("1", range));
    }
    for ([_]Text{ "", "v", "1..2", "1.2.3.4", ".1", "V1", "1+build" }) |version| {
        try t.expect(!try v.satisfies(version, ">=0"));
    }
}

test "invalid UTF-8 never reaches a callback" {
    try t.expectError(error.InvalidUtf8, v.normalize(t.allocator, "\xff"));
    try t.expectError(error.InvalidUtf8, v.compare(t.allocator, "1-a", "\xc2", binary));
    try t.expectError(error.InvalidUtf8, v.satisfies("\x80", ">=0"));
    try t.expectError(error.InvalidUtf8, v.satisfies("1", "\x80"));
}

fn exercise(a: std.mem.Allocator) !void {
    const name = try v.normalize(a, "12-rc.1");
    defer a.free(name);
    try t.expectEqual(@as(f64, -1), try v.compare(a, name, "12-rc.2", binary));
}

test "release temporary arrays even when allocation fails" {
    try t.checkAllAllocationFailures(t.allocator, exercise, .{});
}
