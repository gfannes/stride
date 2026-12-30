const std = @import("std");
const Args = @import("rubr.zig").cli.Args;
const Options = @This();

words: std.ArrayList([]const u8) = .empty,
action: enum { play, help, version } = .play,

pub fn parse(args: *Args) !Options {
    var options: Options = .{};
    _ = args.pop();
    while (args.pop()) |arg| {
        if (arg.is("-h", "--help")) {
            options.action = .help;
        } else if (arg.is("-v", "--version")) {
            options.action = .version;
        } else if (std.mem.eql(u8, arg.arg, "--words")) {
            const name = args.pop() orelse return error.MissingWordList;
            if (name.arg.len == 0 or name.arg[0] == '-') return error.MissingWordList;
            try options.words.append(args.a, name.arg);
        } else {
            std.debug.print("Unknown argument: {s}\n", .{arg.arg});
            return error.UnknownArgument;
        }
    }
    return options;
}

pub const help =
    \\Usage: stride [--words NAME]...
    \\  --words NAME    Load words-NAME.txt from ~/.config/stride (default: all lists)
    \\  -v, --version   Show version
    \\  -h, --help      Show help
    \\
;

test "repeatable exact word list names" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var args = Args{ .a = arena.allocator() };
    try args.setupFromData(&.{ "stride", "--words", "one", "--words", "two" });
    const options = try parse(&args);
    try std.testing.expectEqualStrings("two", options.words.items[1]);
}
