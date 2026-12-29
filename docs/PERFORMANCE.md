# Performance

Measured on 29 December 2026 on a MacBook Pro with M3 Pro and 18 GB of memory, macOS 26.3.1, with an optimised build and 127 installed apps. **The display was asleep.** The numbers show the work the app does; they leave out the screen and dropped frames, which still need a check on an awake display.

Values are the median, the time that 95% stay within, and the slowest. The 95% value is given only for 100 runs or more.

| Goal | Result | Met |
|---|---|---|
| Launcher visible within 100 ms of the shortcut | 19 / 21 / 22 ms; 43 ms the first time after Dyno starts | Yes |
| Results found within 16 ms of a letter | 0.6 / 1.0 / 1.4 ms | Yes |
| Results found **and drawn** within 16 ms | 6 / 14 / 37 ms | 95% of letters. The first letter of a word replaces the whole list |
| Emoji found and drawn within 16 ms | 8 / 15 / 25 ms | 95% of letters |
| Clipboard with pictures found and drawn within 16 ms | 10 / 24 / 28 ms | **Not for every letter.** Typing itself waits 6 / 17 / 20 ms |
| Close to 0% processor use when idle | 0.07% of one core, 2 wakeups a second | Yes |

## Method

`bash scripts/measure.sh [launcher] [emoji] [pictures] [texts] [files] [island] [dashboard] [frames]` builds an optimised copy with its own data folder and times the real windows. Without a name it runs every part.

- The launcher opens through the same call as the shortcut. The time ends when the drawn frame has been handed to the window server. It leaves out the delivery of the key press and the wait for the next screen refresh, at most 8 ms at 120 Hz or 17 ms at 60 Hz.
- Searching types eight words letter by letter, three times, over 318 entries that all have a usage history. Nothing is searched beforehand to warm it up.
- The clipboard is searched on another thread. “Letter to results” runs from the letter until the new rows are drawn, including the wait for the answer; “blocked” is the longest time in which the next letter would have had to wait.
- `frames` needs an awake display that nobody is using. It watches the refreshes of the screen while both windows open and close and counts those the main thread missed. It has not been run on an awake display yet.
- “Pause” is the longest time in which the main thread could not answer.

## Launcher

| | Median | 95% within | Slowest |
|---|---|---|---|
| Opening, half a second after closing (120) | 18.5 ms | 21.1 ms | 22.0 ms |
| Opening, 30 ms after closing (120) | 17.3 ms | 19.9 ms | 21.7 ms |
| Finding and drawing results for a letter (246) | 6.0 ms | 14.0 ms | 36.7 ms |
| Finding them, without drawing (164) | 0.6 ms | 1.0 ms | 1.4 ms |
| Emoji, first opening | 60.0 ms | | |
| Emoji, opening (100) | 12.2 ms | 13.1 ms | 13.9 ms |
| Emoji, finding and drawing (117) | 8.2 ms | 15.4 ms | 25.3 ms |

### Clipboard

| 30 screenshots | Median | 95% within | Slowest |
|---|---|---|---|
| First opening | 38.8 ms | | |
| Longest pause while the pictures appear | 4.1 ms | | |
| Going from picture to picture (120) | 7.4 ms | 8.6 ms | 14.1 ms |
| Letter to results (138) | 10.4 ms | 24.0 ms | 27.8 ms |
| Blocked by a letter (138) | 5.9 ms | 17.2 ms | 20.0 ms |

| Long texts (114 each) | Median | 95% within | Slowest |
|---|---|---|---|
| 200 of 5 KB, letter to results | 10.0 ms | 36.1 ms | 59.1 ms |
| 200 of 5 KB, blocked | 5.5 ms | 15.0 ms | 32.4 ms |
| 200 of 50 KB, letter to results | 10.8 ms | 33.7 ms | 68.7 ms |
| 200 of 50 KB, blocked | 5.1 ms | 13.0 ms | 30.7 ms |
| 1,000 of 1 KB, letter to results | 10.1 ms | 36.4 ms | 71.2 ms |
| 1,000 of 1 KB, blocked | 5.2 ms | 16.3 ms | 32.7 ms |

The text of an entry is prepared for searching once, up to 20,000 characters. The slow letters are those that bring back a full list after few or no matches: building its rows takes most of that time, not the search and not the detail pane.

| Copying something, main thread blocked (12 each) | Median | Slowest |
|---|---|---|
| Picture of 3024 × 1964 | 1.2 ms | 14.4 ms |
| Picture of 5120 × 2880 | 1.9 ms | 6.1 ms |
| Plain text of 5 MB | 1.2 ms | 1.3 ms |
| Text of 5 MB with accents and emoji | 17.8 ms | 18.4 ms |

What remains is macOS handing over the contents of the clipboard. That has to happen at once and on the main thread: a moment later the clipboard can hold something else. Everything after it runs on another thread.

Rows use small pictures that are made on another thread; only the detail pane loads the full one.

### Files

Files that were opened before are read from Spotlight once when the page opens, in 37 ms on another thread (179 ms the first time), and answer from the first letter. Spotlight is asked for all files from the third letter, after a pause in typing. It answers on another thread, and a running query is stopped when the text changes.

| | Median | Slowest |
|---|---|---|
| “rea”, one search (3) | 159 ms | 1,706 ms |
| “readme”, one search (3) | 141 ms | 142 ms |
| “budget”, one search (3) | 305 ms | 313 ms |
| “index”, one search (3) | 179 ms | 4,890 ms |
| “a b”, one search (3) | 555 ms | 4,411 ms |
| Typed 100 ms apart, last letter to results (4) | 478 ms | 491 ms |
| Typed 150 ms apart (4) | 528 ms | 702 ms |
| Typed 200 ms apart (4) | 456 ms | 3,956 ms |

The slowest one is the first time Spotlight is asked for a very common word. Dyno cannot shorten that; the files opened before are there meanwhile.

### Windows

All apps are asked for their windows at the same time, off the main thread. A test has one app that does not answer: the windows of the others arrive without waiting for it. Switching between real windows was not timed, because it needs the Accessibility permission.

## Island

The window has its final size from the first frame; the shape grows inside it. The page is laid out once, invisibly, a second after Dyno starts. The real window is opened and closed the way the menu-bar icon does it.

| | Median | 95% within | Slowest |
|---|---|---|---|
| Very first opening until its first picture | 53.2 ms | | |
| Opening until its first picture (100) | 44.3 ms | 49.1 ms | 51.1 ms |
| Longest pause while it grows (100) | 4.8 ms | 5.9 ms | 6.8 ms |
| Longest pause just after, when the first figures arrive (100) | 12.7 ms | 15.2 ms | 15.6 ms |
| Longest pause while it closes, with the last change of the window's size (100) | 16.3 ms | 17.7 ms | 18.4 ms |

The pause while closing is its first frame. It is about one frame at 60 Hz and two at 120 Hz; most of it is SwiftUI taking the page apart. Preparing the page blocks the main thread once, for 50–70 ms.

The open dashboard uses 1.0% of one core and 46 MB, measured on its own for 20 seconds. Measured directly after all other parts in one process it was 1.3% and 140 MB.

## Idle

`python3 scripts/measure-idle.py <pid> <seconds>` reads the kernel's counters for the app, for every running helper, including helpers of helpers, and for helpers that have already ended. The last group matters: Activity Monitor shows short-lived helpers as separate processes, so an app can look idle while it starts one every second.

| Collapsed island, nothing playing | App | Helpers | Together |
|---|---|---|---|
| Dyno 1.0 as installed, in use for 39 days, 30 s | 0.73% | 2.78% | 3.50% |
| Dyno 1.0 code, separate data, 40 s | 0.60% | 2.20% | 2.81% |
| This version as packaged, clipboard history on, 60 s, three runs | 0.07% | 0.00% | **0.07%** |

With the screen on, the packaged version with a person's own data used 0.06–0.08% in four periods of 10 s while nobody touched the Mac, with 2 wakeups a second and 61 MB. In a minute in which that person used the island it was 0.9%.

Two helpers were running. Memory footprint 46 MB. All values are shares of one core.

Not measured: dropped frames, animations and battery use with the screen on.
