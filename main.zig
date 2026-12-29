const std = @import("std");
const c = struct {
    extern fn getenv([*:0]const u8) ?[*:0]const u8;
    extern fn time(?*i64) i64;
    extern fn initscr() ?*anyopaque;
    extern fn endwin() c_int;
    extern fn raw() c_int;
    extern fn noecho() c_int;
    extern fn curs_set(c_int) c_int;
    extern fn erase() c_int;
    extern fn refresh() c_int;
    extern fn getch() c_int;
    extern fn mvaddnstr(c_int, c_int, [*]const u8, c_int) c_int;
    extern fn attron(c_int) c_int;
    extern fn attroff(c_int) c_int;
    extern var COLS: c_int;
    extern var LINES: c_int;
    const ERR = -1;
    const A_BOLD = 1 << 21;
    extern fn srand(c_uint) void;
    extern fn rand() c_int;
    const struct_timespec = extern struct { tv_sec: i64, tv_nsec: i64 };
    extern fn clock_gettime(c_int, *struct_timespec) c_int;
    const CLOCK_MONOTONIC = 1;
};

const words = std.mem.tokenizeScalar;
const pool = blk: {
    @setEvalBranchQuota(10000);
    var it = words(u8, "the of and to in is it you that he was for on are with as his they at be this have from or one had by word but what some we can out other were all there when up use your how said an each she which do their time if will way about many then them write would like so these her long make thing see him two has look more day could go come did my sound no most people over know water than call first who may down side been now find any new work part take get place made live where after back little only round man year came show every good give under name very through just form much great think say help line before turn right too mean move old same tell boy following want air well also play small end put home read hand large next need land here must big high such follow act why ask men change went light kind off house picture try again animal point mother world near build self earth father head stand own page should found answer school grow study still learn plant cover food sun four between state keep eye never last let thought city tree cross hard start might story saw far sea draw left late run while press close night real life few stop open walk example begin always those both paper together group often important until children leave around", ' ');
    var list: [256][]const u8 = undefined;
    var n = 0;
    while (it.next()) |w| {
        list[n] = w;
        n += 1;
    }
    break :blk list[0..n].*;
};

fn now() i64 {
    var t: c.struct_timespec = undefined;
    _ = c.clock_gettime(c.CLOCK_MONOTONIC, &t);
    return t.tv_sec * 1000000000 + t.tv_nsec;
}

fn print(y: c_int, x: usize, comptime fmt: []const u8, args: anytype) void {
    var buf: [160]u8 = undefined;
    const s = std.fmt.bufPrint(&buf, fmt, args) catch return;
    _ = c.mvaddnstr(y, @intCast(x), s.ptr, @intCast(s.len));
}

const Stat = struct {
    count: usize = 0,
    total: i64 = 0,
    pauses: usize = 0,
    longest: i64 = 0,
    index: usize = 0,

    fn add(s: *Stat, gap: i64, pos: usize) void {
        s.count += 1;
        s.total += gap;
        if (gap >= 300000000) s.pauses += 1;
        if (gap > s.longest) {
            s.longest = gap;
            s.index = pos;
        }
    }
};

const passages = std.mem.trimEnd(u8, @embedFile("passages.txt"), "\n");
const passage_count = 1 + std.mem.countScalar(u8, passages, '\n');

fn passage(index: usize) Round {
    var lines = std.mem.splitScalar(u8, passages, '\n');
    for (0..index) |_| _ = lines.next();
    const line = lines.next().?;
    var r = Round{ .len = line.len, .copy = true };
    @memcpy(r.buf[0..line.len], line);
    return r;
}

// The wrapping space belongs to the preceding line and is still typed.
fn lineSize(s: []const u8) usize {
    if (s.len <= 68) return s.len;
    return std.mem.lastIndexOfScalar(u8, s[0..68], ' ').? + 1;
}

const Round = struct {
    const Miss = struct { position: usize, offset_ms: i64 };
    copy: bool = false,

    buf: [512]u8 = undefined,
    len: usize = 0,
    pos: usize = 0,
    mistakes: std.ArrayList(Miss) = .empty,
    before_error: Stat = .{},
    recovery: Stat = .{},
    first_miss_ns: i64 = 0,
    offsets_ms: [512]i64 = undefined,
    misses: [512]usize = @splat(0),
    save_failed: bool = false,
    start: ?i64 = null,
    last: i64 = 0,
    missed: bool = false,
    stats: [3]Stat = @splat(.{}),

    fn mode(r: *const Round, hide: bool) []const u8 {
        return if (r.copy) "Copy" else if (hide) "Recall" else "Preview";
    }

    fn drawCopy(r: *const Round) void {
        print(3, 3, "Type the passage. Use a space at each line break.", .{});
        var start: usize = 0;
        var y: c_int = 5;
        while (start < r.len) : (y += 1) {
            const end = start + lineSize(r.buf[start..r.len]);
            print(y, 3, "{s}", .{r.buf[start..end]});
            if (start <= r.pos and r.pos < end) {
                const reverse = 1 << 18; // ncurses A_REVERSE
                _ = c.attron(reverse);
                print(y, 3 + r.pos - start, "{c}", .{r.buf[r.pos]});
                _ = c.attroff(reverse);
            }
            start = end;
        }
        print(10, 3, "{d}/{d} characters     {d} misses", .{ r.pos, r.len, r.mistakes.items.len });
        if (r.missed) print(11, 3, "Retry the marked character", .{});
        if (r.start == null) print(12, 3, "Tab  Preview     Type to start", .{});
    }

    fn generate() Round {
        var r = Round{};
        for (0..40) |i| {
            if (i != 0) {
                r.buf[r.len] = ' ';
                r.len += 1;
            }
            const word = pool[@as(usize, @intCast(c.rand())) % pool.len];
            @memcpy(r.buf[r.len..][0..word.len], word);
            r.len += word.len;
        }
        return r;
    }

    fn deinit(r: *Round) void {
        r.mistakes.deinit(std.heap.page_allocator);
    }

    fn key(r: *Round, ch: u8, t: i64) !void {
        if (r.start == null) r.start = t;
        const p = r.pos;
        const offset = @divTrunc(t - r.start.?, 1_000_000);
        if (ch != r.buf[p]) {
            try r.mistakes.append(std.heap.page_allocator, .{ .position = p, .offset_ms = offset });
            if (!r.missed) r.first_miss_ns = t;
            if (!r.missed and p > 0) r.before_error.add(t - r.last, p);
            r.misses[p] += 1;
            r.missed = true;
            return;
        }
        if (p > 0 and !r.missed) {
            const group: usize = if (ch == ' ') 1 else if (r.buf[p - 1] == ' ') 2 else 0;
            r.stats[group].add(t - r.last, p);
        }
        r.missed = false;
        if (r.misses[p] > 0) {
            r.recovery.add(t - r.first_miss_ns, p);
        }
        r.offsets_ms[p] = offset;
        r.last = t;
        r.pos += 1;
    }

    fn speed(r: *const Round) f64 {
        const elapsed = @max(1, r.last - r.start.?);
        return @as(f64, @floatFromInt(r.len - 1)) * 12e9 / @as(f64, @floatFromInt(elapsed));
    }

    fn accuracy(r: *const Round) f64 {
        return 100.0 * @as(f64, @floatFromInt(r.len)) / @as(f64, @floatFromInt(r.len + r.mistakes.items.len));
    }

    fn save(r: *const Round, hide: bool) !void {
        const home = std.mem.span(c.getenv("HOME") orelse return error.NoHome);
        if (home.len == 0) return error.NoHome;
        var path_buf: [4096]u8 = undefined;
        const path = try std.fmt.bufPrintSentinel(&path_buf, "{s}/.stride.jsonl", .{home}, 0);
        try r.append(path, hide);
    }

    fn append(r: *const Round, path: [:0]const u8, hide: bool) !void {
        var out: std.Io.Writer.Allocating = .init(std.heap.page_allocator);
        defer out.deinit();
        try std.json.Stringify.value(.{
            .version = 2,
            .incorrect_keys = r.mistakes.items,
            .completed_unix_s = c.time(null),
            .mode = r.mode(hide),
            .wpm = r.speed(),
            .accuracy_pct = r.accuracy(),
            .errors = r.mistakes.items.len,
            .target = r.buf[0..r.len],
            .correct_offsets_ms = r.offsets_ms[0..r.len],
            .misses_by_position = r.misses[0..r.len],
            .clean_gaps_ns = .{ .within_word = r.stats[0], .before_space = r.stats[1], .after_space = r.stats[2] },
        }, .{}, &out.writer);
        try out.writer.writeByte('\n');
        const line = out.writer.buffered();
        const linux = std.os.linux;
        const fd: i32 = @truncate(@as(isize, @bitCast(linux.open(path, .{ .ACCMODE = .WRONLY, .CREAT = true, .APPEND = true }, 0o600))));
        if (fd < 0) return error.OpenFailed;
        const written = linux.write(fd, line.ptr, line.len);
        if (linux.close(fd) != 0 or written != line.len) return error.SaveFailed;
    }

    fn draw(r: *const Round, hide: bool) void {
        const s = r.buf[0..r.len];
        if (r.pos == r.len) {
            print(3, 3, "{d:.1} wpm    {d:.1}% accuracy    {d} misses", .{ r.speed(), r.accuracy(), r.mistakes.items.len });
            print(5, 3, "Clean gaps       Count    Mean    >=300ms   Longest", .{});
            for (r.stats, [_][]const u8{ "Within word", "Before space", "After space" }, 0..) |a, name, i| {
                if (a.count == 0) continue;
                const p = a.index;
                print(@intCast(6 + i), 3, "{s:<16} {d:>5}  {d:>5}ms   {d:>5}    {d:>5}ms  {s}|{s}", .{ name, a.count, @divTrunc(a.total, @as(i64, @intCast(a.count)) * 1000000), a.pauses, @divTrunc(a.longest, 1000000), s[p -| 6..p], s[p..@min(p + 6, s.len)] });
            }
            if (r.recovery.count > 0) {
                const recovery = @divTrunc(r.recovery.total, @as(i64, @intCast(r.recovery.count)) * 1_000_000);
                if (r.before_error.count > 0) {
                    const before = @divTrunc(r.before_error.total, @as(i64, @intCast(r.before_error.count)) * 1_000_000);
                    print(9, 3, "Mean time before first miss {d}ms    From miss to correct {d}ms", .{ before, recovery });
                } else print(9, 3, "First character corrected after {d}ms", .{recovery});
            }
            if (r.save_failed) print(10, 3, "Save failed. Check HOME and permissions for ~/.stride.jsonl", .{}) else print(10, 3, "Saved to ~/.stride.jsonl", .{});
            print(11, 3, "Enter  new round     R  repeat     Tab  switch mode", .{});
            return;
        }
        if (r.copy) return r.drawCopy();
        const begin = if (std.mem.lastIndexOfScalar(u8, s[0..r.pos], ' ')) |i| i + 1 else 0;
        const end = r.pos + (std.mem.indexOfScalar(u8, s[r.pos..], ' ') orelse r.len - r.pos);
        const next = @min(end + 1, r.len);
        const tail = next + (std.mem.indexOfScalar(u8, s[next..], ' ') orelse r.len - next);
        print(3, 3, "Read the bold word while finishing the current one.", .{});
        print(5, 3, "{s:>16}", .{s[begin -| 16..begin]});
        for (begin..end) |i| {
            const mask = hide and r.pos > begin and i >= r.pos;
            print(5, 19 + i - begin, "{c}", .{if (mask) @as(u8, '_') else s[i]});
        }
        print(6, 19 + r.pos - begin, "^", .{});
        _ = c.attron(c.A_BOLD);
        print(5, 19 + next - begin, "{s}", .{s[next..tail]});
        _ = c.attroff(c.A_BOLD);
        print(5, 19 + tail - begin, "{s}", .{s[tail..@min(tail + 32, r.len)]});
        if (r.missed) print(8, 3, "Retry '{c}'", .{s[r.pos]}) else if (r.pos == end) print(8, 3, "Space", .{});
        print(10, 3, "{d}/{d} characters     {d} misses", .{ r.pos, r.len, r.mistakes.items.len });
        if (r.start == null) print(12, 3, "Tab  cycle modes     Type to start", .{});
    }
};

pub fn main() !void {
    c.srand(@truncate(@as(u64, @intCast(now()))));
    if (c.initscr() == null) return error.Terminal;
    defer _ = c.endwin();
    _ = c.raw();
    _ = c.noecho();
    _ = c.curs_set(0);
    var index = @as(usize, @intCast(c.rand())) % passage_count;
    var hide = false;
    var r = Round.generate();
    defer r.deinit();
    while (true) {
        _ = c.erase();
        print(1, 3, "STRIDE    {s}                         Ctrl-C  quit", .{r.mode(hide)});
        const small = c.COLS < 76 or c.LINES < 14;
        if (small) print(3, 0, "Resize to 76 x 14", .{}) else r.draw(hide);
        _ = c.refresh();
        const k = c.getch();
        const t = now();
        if (k == 3 or k == 27 or k == c.ERR) break;
        if (small) continue;
        if (k == 9 and (r.start == null or r.pos == r.len)) {
            r.deinit();
            if (r.copy) {
                r = Round.generate();
            } else if (hide) {
                hide = false;
                r = passage(index);
            } else {
                hide = true;
                r = .{ .buf = r.buf, .len = r.len };
            }
        } else if (r.pos == r.len) {
            if (k == 10 or k == 13 or k == 'r' or k == 'R') r.deinit();
            if (k == 10 or k == 13) {
                if (r.copy) {
                    index = (index + 1) % passage_count;
                    r = passage(index);
                } else r = Round.generate();
            }
            if (k == 'r' or k == 'R') r = .{ .copy = r.copy, .buf = r.buf, .len = r.len };
        } else if (k >= 32 and k <= 126) {
            try r.key(@intCast(k), t);
            if (r.pos == r.len) r.save(hide) catch {
                r.save_failed = true;
            };
        }
    }
}

test "separate spaces and exclude retries" {
    var r = Round{};
    defer r.deinit();
    @memcpy(r.buf[0..5], "ab cd");
    r.len = 5;
    for ("ab cxd", [_]i64{ 0, 100, 400, 850, 900, 1500 }) |ch, ms| try r.key(ch, ms * 1000000);
    try std.testing.expectEqual(1, r.mistakes.items.len);
    try std.testing.expectEqualSlices(i64, &.{ 0, 100, 400, 850, 1500 }, r.offsets_ms[0..r.len]);
    try std.testing.expectEqualSlices(usize, &.{ 0, 0, 0, 0, 1 }, r.misses[0..r.len]);
    try std.testing.expectEqual(1, r.stats[0].count);
    try std.testing.expectEqual(1, r.stats[1].pauses);
    try std.testing.expectEqual(450000000, r.stats[2].total);
    try std.testing.expectEqual(r.len, r.pos);
}

test "copy passages fit the minimum terminal and accept every character" {
    for (0..passage_count) |index| {
        var r = passage(index);
        var rows: usize = 0;
        var offset: usize = 0;
        while (offset < r.len) : (rows += 1) {
            offset += lineSize(r.buf[offset..r.len]);
            if (offset < r.len) try std.testing.expectEqual(' ', r.buf[offset - 1]);
        }
        try std.testing.expect(rows > 0 and rows <= 5);
        for (r.buf[0..r.len], 0..) |ch, i| {
            try std.testing.expect(ch >= 32 and ch <= 126);
            try r.key(ch, @intCast(i));
        }
        try std.testing.expectEqual(r.len, r.pos);
        try std.testing.expectEqualStrings("Copy", r.mode(false));
    }
}

test "first character and repeated misses count once per recovery" {
    var r = Round{ .len = 2 };
    defer r.deinit();
    @memcpy(r.buf[0..2], "ab");
    for ("xayzb", [_]i64{ 10, 70, 180, 230, 480 }) |ch, ms| try r.key(ch, ms * 1_000_000);
    try std.testing.expectEqualSlices(Round.Miss, &.{
        .{ .position = 0, .offset_ms = 0 },
        .{ .position = 1, .offset_ms = 170 },
        .{ .position = 1, .offset_ms = 220 },
    }, r.mistakes.items);
    try std.testing.expectEqual(1, r.before_error.count);
    try std.testing.expectEqual(110_000_000, r.before_error.total);
    try std.testing.expectEqual(2, r.recovery.count);
    try std.testing.expectEqual(360_000_000, r.recovery.total);
}
