# Stride

Stride is a terminal typing trainer for practicing rhythm and reading ahead.

Run `zig build run` from the repository with Zig 0.17.0 on Linux. The build
links directly to `/lib64/libncursesw.so.6` and `/lib64/libtinfo.so.6`.

- `rake install` builds and installs Stride into `$gubg/bin` when that directory
  exists. Otherwise it builds locally into `zig-out/bin`.
- `rake test` runs the Zig tests.

Before typing, press Tab to cycle through Preview (highlights the next word),
Recall (hides the rest of each word after its first letter), and Copy (technical prose).
Retry mistakes in place without Backspace. After a round, press R to repeat or
Enter for a new exercise. Press Ctrl-C to quit.

Stride appends each completed round to `~/.stride.jsonl`, including speed,
accuracy, and keystroke timings for analyzing pauses and error recovery.

## Improving your rhythm

Compare several fresh rounds in the same mode. If mistakes take a long time to
correct, slow down and aim for accuracy. If pauses cluster around spaces, try
reading the next word as you finish the current one. Check whether pauses of
300 ms or more become less frequent without sacrificing accuracy.

## Ideas for improving Stride

- Add a plain text mode to measure how highlighting affects typing rhythm.
- Offer Backspace correction to practice everyday error recovery.
- Compare space transitions by hand to see whether thumb placement matters.
