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

The interface centers itself in the terminal and uses up to 152 columns and
28 rows. The minimum size is 76 by 14. Resizing keeps your current round.

## Practice lists

Run `stride --help` for options or `stride --version` for the package version.
When you start practicing, Stride creates missing defaults in
`~/.config/stride/` and leaves existing files alone.

- `words-default.txt` contains whitespace-separated words. Add more files
  named `words-NAME.txt`. Each occurrence gets an equal chance of selection,
  so repeating a word increases its frequency in 40-word rounds.
- `sentences-default.txt` contains one Copy passage per nonblank line.
  Add more files named `sentences-NAME.txt`. A line may contain several sentences.

Stride combines all lists by default. To practice only the words in
`words-basic.txt` and `words-travel.txt`, run
`stride --words basic --words travel`. Names must match exactly.
The filter leaves Copy passages unchanged.

Use printable ASCII, with up to 64 characters per word and 512 per passage.
Stride reports skipped entries by file and line. If either pool is empty,
fix the files before starting a round.

## Results

Stride appends completed rounds to `~/.config/stride/results/stride.jsonl`
using version 2 JSONL. It leaves `~/.stride.jsonl` untouched.

The results table pairs each current distribution (Now) with all earlier
clean gaps from the same mode (Old), across word lists. Stride reconstructs
those gaps from the saved millisecond offsets and excludes retries. N counts
gaps, and >=300 counts pauses of at least 300 ms.

The box spans the middle half of the samples. A vertical bar marks the median
and `*` marks the mean, taking precedence when the two overlap. Whiskers
extend to the extremes. The scale runs from 50 to 200 ms, with `<` and `>`
for overflow. At 110 columns or 21 rows, the table also shows the five
summary values in milliseconds. With both dimensions available it shows
where the longest current gap occurred.

## Improving your rhythm

Compare several fresh rounds in the same mode. If mistakes take a long time to
correct, slow down and aim for accuracy. If pauses cluster around spaces, try
reading the next word as you finish the current one. Check whether pauses of
300 ms or more become less frequent without sacrificing accuracy.

## Ideas for improving Stride

- Add a plain text mode to measure how highlighting affects typing rhythm.
- Offer Backspace correction to practice everyday error recovery.
- Compare space transitions by hand to see whether thumb placement matters.
