//! Version helpers for @t3tools/shared. T3 deliberately uses a different
//! grammar for provider ranges than for displaying and comparing versions.
const std = @import("std");
const Allocator = std.mem.Allocator;
const Text = []const u8;
const Error = Allocator.Error || error{InvalidUtf8};
const Core = [3]f64;

fn space(cp: u21) bool {
    // ECMAScript whitespace and line terminators.
    return switch (cp) {
        0x09...0x0d, 0x20, 0xa0, 0x1680, 0x2000...0x200a, 0x2028, 0x2029, 0x202f, 0x205f, 0x3000, 0xfeff => true,
        else => false,
    };
}

fn trim(s: Text) Text {
    var iter = std.unicode.Utf8View.initUnchecked(s).iterator();
    var start: ?usize = null;
    var end: usize = 0;
    while (true) {
        const at = iter.i;
        const cp = iter.nextCodepoint() orelse break;
        if (space(cp)) continue;
        if (start == null) start = at;
        end = iter.i;
    }
    return s[start orelse 0 .. end];
}

const Parts = struct {
    main: Text,
    pre: Text,

    fn split(raw: Text) error{InvalidUtf8}!Parts {
        if (!std.unicode.utf8ValidateSlice(raw)) return error.InvalidUtf8;
        var halves = std.mem.splitScalar(u8, trim(raw), '-');
        // JS split("-", 2) discards the third component and anything later.
        return .{ .main = halves.next().?, .pre = halves.next() orelse "" };
    }
};

/// Return an owned string. Keep invalid components visible to the caller.
pub fn normalize(a: Allocator, raw: Text) Error![]u8 {
    const parts = try Parts.split(raw);
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(a);
    var segments = std.mem.splitScalar(u8, parts.main, '.');
    var count: usize = 0;
    while (segments.next()) |piece| {
        const s = trim(piece);
        if (s.len == 0) continue;
        if (count > 0) try out.append(a, '.');
        try out.appendSlice(a, s);
        count += 1;
    }
    while (count > 0 and count < 3) : (count += 1) try out.appendSlice(a, ".0");
    if (parts.pre.len > 0) {
        try out.append(a, '-');
        try out.appendSlice(a, parts.pre);
    }
    return out.toOwnedSlice(a);
}

fn number(text: Text) ?f64 {
    if (text.len == 0) return null;
    for (text) |c| if (!std.ascii.isDigit(c)) return null;
    return std.fmt.parseFloat(f64, text) catch null;
}

fn stripV(s: Text) Text {
    return if (std.mem.startsWith(u8, s, "v")) s[1..] else s;
}

const Grammar = enum { display, range };

fn core(text: Text, comptime grammar: Grammar) ?Core {
    var result: Core = @splat(0);
    var used: usize = 0;
    var segments = std.mem.splitScalar(u8, text, '.');
    while (segments.next()) |piece| {
        var s = piece;
        if (grammar == .display) {
            s = trim(s);
            if (s.len == 0) continue;
        }
        if (used == 0) s = stripV(s);
        if (used == result.len) return null;
        const n = number(s) orelse return null;
        if (grammar == .display and !std.math.isFinite(n)) return null;
        result[used] = n;
        used += 1;
    }
    return if (used > 0) result else null;
}

pub const Version = struct {
    major: f64,
    minor: f64,
    patch: f64,
    prerelease: []const Text,

    pub fn deinit(self: Version, a: Allocator) void {
        a.free(self.prerelease);
    }

    fn components(self: Version) Core {
        return .{ self.major, self.minor, self.patch };
    }
};

/// Returns null for an unparseable version. The component strings borrow
/// from raw. Call version.deinit(a) to free the table of slices.
pub fn parse(a: Allocator, raw: Text) Error!?Version {
    const parts = try Parts.split(raw);
    const nums = core(parts.main, .display) orelse return null;
    var ids: std.ArrayList(Text) = .empty;
    errdefer ids.deinit(a);
    var segments = std.mem.splitScalar(u8, parts.pre, '.');
    while (segments.next()) |piece| {
        const id = trim(piece);
        if (id.len > 0) try ids.append(a, id);
    }
    return .{ .major = nums[0], .minor = nums[1], .patch = nums[2], .prerelease = try ids.toOwnedSlice(a) };
}

/// Caller-supplied equivalent of String.localeCompare. Negative means left
/// sorts first. The CLI uses en-US ICU. No locale is assumed by the library.
pub const Collate = *const fn (Text, Text) error{CollationFailed}!i8;
const CompareError = Error || error{CollationFailed};

fn identifier(left: Text, right: Text, collate: Collate) CompareError!f64 {
    const l = number(left);
    const r = number(right);
    if (l) |x| return if (r) |y| x - y else -1;
    if (r != null) return 1;
    return @floatFromInt(try collate(left, right));
}

/// Preserve the numeric difference, including JS non-finite results for
/// overflowing numeric prerelease components. Invalid versions compare raw.
pub fn compare(a: Allocator, left: Text, right: Text, collate: Collate) CompareError!f64 {
    const lhs = try parse(a, left);
    defer if (lhs) |v| v.deinit(a);
    const rhs = try parse(a, right);
    defer if (rhs) |v| v.deinit(a);
    if (lhs == null or rhs == null) return @floatFromInt(try collate(left, right));
    for (lhs.?.components(), rhs.?.components()) |x, y| {
        if (x != y) return x - y;
    }
    const l = lhs.?.prerelease;
    const r = rhs.?.prerelease;
    if (l.len == 0 and r.len == 0) return 0;
    if (l.len == 0) return 1;
    if (r.len == 0) return -1;
    for (0..@min(l.len, r.len)) |i| {
        const diff = try identifier(l[i], r[i], collate);
        if (diff != 0) return diff;
    }
    return if (l.len < r.len) -1 else if (l.len > r.len) 1 else 0;
}

fn matches(version: Core, term: Text) bool {
    const Op = enum { eq, lt, le, gt, ge, caret };
    const op: Op, const target_text: Text = if (std.mem.startsWith(u8, term, ">="))
        .{ .ge, term[2..] }
    else if (std.mem.startsWith(u8, term, "<="))
        .{ .le, term[2..] }
    else switch (term[0]) {
        '>' => .{ .gt, term[1..] },
        '<' => .{ .lt, term[1..] },
        '=' => .{ .eq, term[1..] },
        '^' => .{ .caret, term[1..] },
        else => .{ .eq, term },
    };
    const target = core(target_text, .range) orelse return false;
    const order = std.mem.order(f64, &version, &target);
    return switch (op) {
        .eq => order == .eq,
        .lt => order == .lt,
        .le => order != .gt,
        .gt => order == .gt,
        .ge => order != .lt,
        .caret => {
            if (order == .lt or version[0] != target[0]) return false;
            if (target[0] != 0) return true;
            if (version[1] != target[1]) return false;
            return target[1] != 0 or version[2] == target[2];
        },
    };
}

fn groupMatches(version: Core, group: Text) bool {
    var it = std.unicode.Utf8View.initUnchecked(group).iterator();
    var start: ?usize = null;
    var found = false;
    while (true) {
        const end = it.i;
        const cp = it.nextCodepoint();
        if (cp == null or space(cp.?)) {
            if (start) |i| {
                if (!matches(version, group[i..end])) return false;
                found = true;
                start = null;
            }
            if (cp == null) return found;
        } else if (start == null) start = end;
    }
}

/// Match the self-contained T3 provider grammar. Ignore a well-formed
/// version suffix. Targets are strict, with no suffix or separated operator.
pub fn satisfies(raw: Text, range: Text) error{InvalidUtf8}!bool {
    if (!std.unicode.utf8ValidateSlice(raw) or !std.unicode.utf8ValidateSlice(range)) return error.InvalidUtf8;
    const text = trim(raw);
    const end = std.mem.findScalar(u8, text, '-') orelse text.len;
    if (end < text.len) {
        const suffix = text[end + 1 ..];
        if (suffix.len == 0) return false;
        for (suffix) |c| if (!std.ascii.isAlphanumeric(c) and c != '.' and c != '-') return false;
    }
    const version = core(text[0..end], .range) orelse return false;
    var groups = std.mem.splitSequence(u8, range, "||");
    while (groups.next()) |group| if (groupMatches(version, group)) return true;
    return false;
}

test {
    _ = @import("tests.zig");
}
