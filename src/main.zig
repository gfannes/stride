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

const Lists = @import("Lists.zig");
const Options = @import("Options.zig");
const capacity = 40 * (Lists.max_word + 1) - 1;
var width: usize = 76;
var height: c_int = 14;

fn now() i64 {
    var t: c.struct_timespec = undefined;
    _ = c.clock_gettime(c.CLOCK_MONOTONIC, &t);
    return t.tv_sec * 1000000000 + t.tv_nsec;
}

fn print(y: c_int, x: usize, comptime fmt: []const u8, args: anytype) void {
    if (x >= width) return;
    var buf: [512]u8 = undefined;
    const s = std.fmt.bufPrint(&buf, fmt, args) catch return;
    const left = @divTrunc(c.COLS - @as(c_int, @intCast(width)), 2);
    const top = @divTrunc(c.LINES - height, 2);
    _ = c.mvaddnstr(top + y, left + @as(c_int, @intCast(x)), s.ptr, @intCast(@min(s.len, width - x)));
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

fn passage(line: []const u8) Round {
    var r = Round{ .len = line.len, .copy = true };
    @memcpy(r.buf[0..line.len], line);
    return r;
}

// The wrapping space belongs to the preceding line and is still typed.
fn lineSize(s: []const u8) usize {
    const limit = width - 8;
    if (s.len <= limit) return s.len;
    if (std.mem.lastIndexOfScalar(u8, s[0..limit], ' ')) |i| return i + 1;
    return limit;
}

const categories = [_][]const u8{ "Within word", "Before space", "After space" };

fn quartile(sorted: []const i64, q: usize) i64 {
    const pos = (sorted.len - 1) * q;
    const lo = sorted[pos / 4];
    const hi = sorted[(pos + 3) / 4];
    return lo + @divTrunc((hi - lo) * @as(i64, @intCast(pos % 4)), 4);
}

fn boxplot(values: [5]i64, bar: []u8) void {
    @memset(bar, ' ');
    var x: [5]usize = undefined;
    for (values, 0..) |v, i| {
        const ns: usize = @intCast(std.math.clamp(v, 50000000, 250000000) - 50000000);
        x[i] = 1 + (ns * (bar.len - 3) + 100000000) / 200000000;
    }
    @memset(bar[x[0] .. x[4] + 1], '-');
    @memset(bar[x[1] .. x[3] + 1], '=');
    bar[x[0]] = '|';
    bar[x[4]] = '|';
    bar[x[1]] = '[';
    bar[x[3]] = ']';
    bar[x[2]] = '|';
    if (values[0] < 50000000) bar[0] = '<';
    if (values[4] > 250000000) bar[bar.len - 1] = '>';
}

fn drawPlots(r: *const Round) void {
    const expanded = height >= 22;
    const top: c_int = if (expanded) 10 else 4;
    const stride: c_int = if (expanded) 3 else 2;
    const left = 17;
    print(top, 3, "Clean gaps", .{});
    print(top, left, "50 ms", .{});
    print(top, (width + left) / 2 - 4, "150 ms", .{});
    print(top, width - 9, "250 ms", .{});
    for (categories, r.stats, 0..) |name, stat, i| {
        const y = top + 1 + stride * @as(c_int, @intCast(i));
        print(y, 3, "{s}", .{name});
        if (stat.count == 0) {
            print(y, left, "No samples", .{});
            continue;
        }
        var sorted: [capacity]i64 = undefined;
        const samples = sorted[0..stat.count];
        @memcpy(samples, r.gaps[i][0..stat.count]);
        std.mem.sort(i64, samples, {}, std.sort.asc(i64));
        var values: [5]i64 = undefined;
        for (&values, 0..) |*v, q| v.* = quartile(samples, q);
        var buf: [152]u8 = undefined;
        const bar = buf[0 .. width - left - 3];
        boxplot(values, bar);
        print(y, left, "{s}", .{bar});
        for (&values) |*v| v.* = @divTrunc(v.* + 500000, 1000000);
        print(y + 1, 3, "n={d} min {d} Q1 {d} med {d} Q3 {d} max {d} ms  >=300ms {d}", .{ stat.count, values[0], values[1], values[2], values[3], values[4], stat.pauses });
    }
}

test "boxplot interpolates quartiles and flags both extremes" {
    const gaps = [_]i64{ 10000000, 100000000, 200000000, 400000000 };
    try std.testing.expectEqual(77500000, quartile(&gaps, 1));
    try std.testing.expectEqual(150000000, quartile(&gaps, 2));
    var bar: [23]u8 = undefined;
    boxplot(.{ gaps[0], gaps[1], 150000000, gaps[2], gaps[3] }, &bar);
    try std.testing.expect(bar[0] == '<' and bar[11] == '|' and bar[22] == '>');
    try std.testing.expectEqual(10000000, quartile(gaps[0..1], 3));
}

test "longest possible word round fits" {
    const word: [Lists.max_word]u8 = @splat('z');
    const r = Round.generate(&.{&word});
    try std.testing.expectEqual(capacity, r.len);
}

test {
    _ = Options;
    _ = Lists;
}

const Round = struct {
    const Miss = struct { position: usize, offset_ms: i64 };
    copy: bool = false,

    buf: [capacity]u8 = undefined,
    len: usize = 0,
    pos: usize = 0,
    mistakes: std.ArrayList(Miss) = .empty,
    before_error: Stat = .{},
    recovery: Stat = .{},
    first_miss_ns: i64 = 0,
    offsets_ms: [capacity]i64 = undefined,
    misses: [capacity]usize = @splat(0),
    save_failed: bool = false,
    start: ?i64 = null,
    last: i64 = 0,
    missed: bool = false,
    gaps: [3][capacity]i64 = undefined,
    stats: [3]Stat = @splat(.{}),

    fn mode(r: *const Round, hide: bool) []const u8 {
        return if (r.copy) "Copy" else if (hide) "Recall" else "Preview";
    }

    fn drawCopy(r: *const Round) void {
        print(3, 3, "Type the passage. Type highlighted spaces.", .{});
        var start: usize = 0;
        var rows: c_int = 0;
        var offset: usize = 0;
        while (offset <= r.pos) : (rows += 1) offset += lineSize(r.buf[offset..r.len]);
        var y: c_int = 5 - @max(0, rows - (height - 9));
        while (start < r.len) : (y += 1) {
            const end = start + lineSize(r.buf[start..r.len]);
            if (y >= height - 4) break;
            if (y >= 5) print(y, 3, "{s}", .{r.buf[start..end]});
            if (start <= r.pos and r.pos < end) {
                const reverse = 1 << 18; // ncurses A_REVERSE
                _ = c.attron(reverse);
                print(y, 3 + r.pos - start, "{c}", .{r.buf[r.pos]});
                _ = c.attroff(reverse);
            }
            start = end;
        }
        print(height - 4, 3, "{d}/{d} characters     {d} misses", .{ r.pos, r.len, r.mistakes.items.len });
        if (r.missed) print(height - 3, 3, "Retry the marked character", .{});
        if (r.start == null) print(height - 2, 3, "Tab  Preview     Type to start", .{});
    }

    fn generate(pool: []const []const u8) Round {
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
            r.gaps[group][r.stats[group].count] = t - r.last;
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
        const path = try std.fmt.bufPrintSentinel(&path_buf, "{s}/.config/stride/results/stride.jsonl", .{home}, 0);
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
            drawPlots(r);
            if (height >= 22) {
                print(5, 3, "Clean gaps       Count    Mean    >=300ms   Longest", .{});
                for (r.stats, categories, 0..) |a, name, i| {
                    if (a.count == 0) continue;
                    const p = a.index;
                    print(@intCast(6 + i), 3, "{s:<16} {d:>5}  {d:>5}ms   {d:>5}    {d:>5}ms  {s}|{s}", .{ name, a.count, @divTrunc(a.total, @as(i64, @intCast(a.count)) * 1000000), a.pauses, @divTrunc(a.longest, 1000000), s[p -| 6..p], s[p..@min(p + 6, s.len)] });
                }
            }
            if (r.recovery.count > 0) {
                const recovery = @divTrunc(r.recovery.total, @as(i64, @intCast(r.recovery.count)) * 1_000_000);
                if (r.before_error.count > 0) {
                    const before = @divTrunc(r.before_error.total, @as(i64, @intCast(r.before_error.count)) * 1_000_000);
                    print(height - 3, 3, "Mean time before first miss {d}ms    From miss to correct {d}ms", .{ before, recovery });
                } else print(height - 3, 3, "First character corrected after {d}ms", .{recovery});
            }
            if (r.save_failed) print(height - 2, 3, "Save failed. Check ~/.config/stride/results/stride.jsonl", .{}) else print(height - 2, 3, "Saved to ~/.config/stride/results/stride.jsonl", .{});
            print(height - 1, 3, "Enter  new round     R  repeat     Tab  switch mode", .{});
            return;
        }
        if (r.copy) return r.drawCopy();
        const begin = if (std.mem.lastIndexOfScalar(u8, s[0..r.pos], ' ')) |i| i + 1 else 0;
        const end = r.pos + (std.mem.indexOfScalar(u8, s[r.pos..], ' ') orelse r.len - r.pos);
        const next = @min(end + 1, r.len);
        const tail = next + (std.mem.indexOfScalar(u8, s[next..], ' ') orelse r.len - next);
        print(3, 3, "Read the bold word while finishing the current one.", .{});
        const anchor = width / 3;
        const skip = (r.pos - begin) -| (width - anchor - 4);
        const context = @min(anchor - 3, begin);
        const row = @divTrunc(height, 2) - 1;
        if (skip == 0) print(row, anchor - context, "{s}", .{s[begin - context .. begin]});
        for (begin + skip..end) |i| {
            const mask = hide and r.pos > begin and i >= r.pos;
            print(row, anchor - skip + i - begin, "{c}", .{if (mask) @as(u8, '_') else s[i]});
        }
        print(row + 1, anchor - skip + r.pos - begin, "^", .{});
        _ = c.attron(c.A_BOLD);
        print(row, anchor - skip + next - begin, "{s}", .{s[next..tail]});
        _ = c.attroff(c.A_BOLD);
        print(row, anchor - skip + tail - begin, "{s}", .{s[tail..@min(tail + width, r.len)]});
        if (r.missed) print(row + 2, 3, "Retry '{c}'", .{s[r.pos]}) else if (r.pos == end) print(row + 2, 3, "Space", .{});
        print(height - 4, 3, "{d}/{d} characters     {d} misses", .{ r.pos, r.len, r.mistakes.items.len });
        if (r.start == null) print(height - 2, 3, "Tab  cycle modes     Type to start", .{});
    }
};

pub fn main(init: std.process.Init) !void {
    const a = init.arena.allocator();
    var args = @import("rubr.zig").cli.Args{ .a = a };
    try args.setupFromOS(init.minimal.args);
    const options = Options.parse(&args) catch |err| {
        std.debug.print("{s}\n{s}", .{ @errorName(err), Options.help });
        std.process.exit(2);
    };
    switch (options.action) {
        .help => return std.Io.File.stdout().writeStreamingAll(init.io, Options.help),
        .version => return std.Io.File.stdout().writeStreamingAll(init.io, "stride " ++ @import("package").version ++ "\n"),
        .play => {},
    }
    const home = std.mem.span(c.getenv("HOME") orelse return error.NoHome);
    if (home.len == 0) return error.NoHome;
    const lists = Lists.load(a, init.io, home, options.words.items) catch |err| {
        std.debug.print("Cannot load Stride configuration: {s}\n", .{@errorName(err)});
        std.process.exit(1);
    };
    const names = try std.mem.join(a, ", ", lists.names.items);
    std.debug.print("Word lists: {s}\n", .{names});
    const passage_count = lists.passages.items.len;
    c.srand(@truncate(@as(u64, @intCast(now()))));
    if (c.initscr() == null) return error.Terminal;
    defer _ = c.endwin();
    _ = c.raw();
    _ = c.noecho();
    _ = c.curs_set(0);
    var index = @as(usize, @intCast(c.rand())) % passage_count;
    var hide = false;
    var r = Round.generate(lists.words.items);
    defer r.deinit();
    while (true) {
        _ = c.erase();
        width = @intCast(@min(152, @max(0, c.COLS)));
        height = @min(28, c.LINES);
        if (width >= 76 and height >= 14) {
            print(2, 3, "Lists: {s}", .{names[0..@min(names.len, width - 11)]});
            print(1, 3, "STRIDE    {s}                         Ctrl-C  quit", .{r.mode(hide)});
        }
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
                r = Round.generate(lists.words.items);
            } else if (hide) {
                hide = false;
                r = passage(lists.passages.items[index]);
            } else {
                hide = true;
                r = .{ .buf = r.buf, .len = r.len };
            }
        } else if (r.pos == r.len) {
            if (k == 10 or k == 13 or k == 'r' or k == 'R') r.deinit();
            if (k == 10 or k == 13) {
                if (r.copy) {
                    index = (index + 1) % passage_count;
                    r = passage(lists.passages.items[index]);
                } else r = Round.generate(lists.words.items);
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
    var lines = std.mem.tokenizeScalar(u8, @embedFile("passages.txt"), '\n');
    while (lines.next()) |line| {
        var r = passage(line);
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
