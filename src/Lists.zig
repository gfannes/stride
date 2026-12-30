const std = @import("std");
const Lists = @This();
const Text = []const u8;
const Entries = std.ArrayList(Text);
pub const max_word = 64;
pub const max_passage = 512;
words: Entries = .empty,
passages: Entries = .empty,
names: Entries = .empty,

fn exportDefault(dir: std.Io.Dir, io: std.Io, name: Text, data: Text) !void {
    const file = dir.createFile(io, name, .{ .exclusive = true }) catch |err| switch (err) {
        error.PathAlreadyExists => return,
        else => return err,
    };
    defer file.close(io);
    try file.writeStreamingAll(io, data);
}

fn valid(entry: Text, limit: usize) bool {
    if (entry.len > limit) return false;
    for (entry) |ch| if (ch < 32 or ch > 126) return false;
    return entry.len != 0;
}

fn readEntries(self: *Lists, a: std.mem.Allocator, name: Text, data: Text, is_words: bool) !void {
    var lines = std.mem.splitScalar(u8, data, '\n');
    var n: usize = 0;
    while (lines.next()) |raw| {
        n += 1;
        const line = std.mem.trimEnd(u8, raw, "\r");
        if (is_words) {
            var tokens = std.mem.tokenizeAny(u8, line, " \t\r\x0b\x0c");
            while (tokens.next()) |word| {
                if (valid(word, max_word)) try self.words.append(a, word) else std.debug.print("{s}:{d}: skipped word (expected printable ASCII, up to 64 bytes)\n", .{ name, n });
            }
        } else if (std.mem.trim(u8, line, " \t").len != 0) {
            if (valid(line, max_passage)) try self.passages.append(a, line) else std.debug.print("{s}:{d}: skipped passage (expected printable ASCII, up to 512 bytes)\n", .{ name, n });
        }
    }
}

fn contains(names: []const Text, name: Text) bool {
    for (names) |item| if (std.mem.eql(u8, item, name)) return true;
    return false;
}

pub fn load(a: std.mem.Allocator, io: std.Io, home: Text, filters: []const Text) !Lists {
    const path = try std.fs.path.join(a, &.{ home, ".config", "stride" });
    try std.Io.Dir.cwd().createDirPath(io, path);
    const dir = try std.Io.Dir.cwd().openDir(io, path, .{ .iterate = true });
    defer dir.close(io);
    try exportDefault(dir, io, "words-default.txt", @embedFile("words.txt"));
    try exportDefault(dir, io, "sentences-default.txt", @embedFile("passages.txt"));
    var lists: Lists = .{};
    var it = dir.iterate();
    while (try it.next(io)) |entry| {
        if (entry.kind != .file and entry.kind != .sym_link) continue;
        const file = entry.name;
        const words = std.mem.startsWith(u8, file, "words-");
        if (!words and !std.mem.startsWith(u8, file, "sentences-")) continue;
        const start: usize = if (words) 6 else 10;
        if (file.len <= start + 4 or !std.mem.endsWith(u8, file, ".txt")) continue;
        const name = file[start .. file.len - 4];
        if (words and filters.len != 0 and !contains(filters, name)) continue;
        const data = try dir.readFileAlloc(io, file, a, .unlimited);
        try lists.readEntries(a, file, data, words);
        if (words) try lists.names.append(a, try a.dupe(u8, name));
    }
    var missing = false;
    for (filters) |name| if (!contains(lists.names.items, name)) {
        std.debug.print("No matching word list: {s}\n", .{name});
        missing = true;
    };
    if (missing) return error.UnknownWordList;
    if (lists.words.items.len == 0) std.debug.print("No usable words in {s}\n", .{path});
    if (lists.passages.items.len == 0) std.debug.print("No usable passages in {s}\n", .{path});
    if (lists.words.items.len == 0 or lists.passages.items.len == 0) return error.EmptyList;
    try dir.createDirPath(io, "results");
    return lists;
}

test "word weighting and complete passage lines" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var lists: Lists = .{};
    try lists.readEntries(arena.allocator(), "words", "a\tb a\n", true);
    try lists.readEntries(arena.allocator(), "copy", "\r\nOne. Two.\r\n", false);
    try std.testing.expectEqual(3, lists.words.items.len);
    try std.testing.expectEqualStrings("One. Two.", lists.passages.items[0]);
    try std.testing.expect(!valid(&@as([65]u8, @splat(97)), max_word));
    try std.testing.expect(!valid("\xff", max_passage));
}
