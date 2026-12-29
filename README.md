# Stride

Stride is a terminal typing trainer for practicing rhythm and reading ahead.
From the Stride repository, run `./run.sh` with Zig and ncurses installed on Linux.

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
