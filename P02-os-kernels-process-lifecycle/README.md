# P02 — OS introduction, kernels and process lifecycle

**Goal:** trace and inspect one small process: a parent starts a child, the child calculates, blocks
waiting for Enter while we inspect its PID, saves synthetic lab values and exits with a code the parent
reports. Then change one value (EXIT_CODE 7 → 0) and record the result. 80-minute lab, not an app.

**Dart port.** The course's lab ZIP (`starter/parent.py`, `child.py`, `fork_exec_wait.py`) is Python and
needs a login, so it was not available. `p02-lab/` is a faithful Dart port of the behaviour the slides
describe: `subprocess.Popen([sys.executable, "-u", child])` → `Process.start(Platform.resolvedExecutable,
[child], mode: inheritStdio)`, `child.wait()` → `await child.exitCode`, `os.fork/execv/waitpid` →
the same libc calls through `dart:ffi`. Output lines (e.g. `Child exit code: 7`), the output file path and
the `EXIT_CODE` constant follow the slides.

## Folder

```
P02-os-kernels-process-lifecycle/
├── README.md
└── p02-lab/
    ├── bin/parent.dart          parent: prints PID/PPID, starts child, waits, prints "Child exit code: N"
    ├── bin/child.dart           child: identity, bounded calculation, blocks on Enter, writes file, exit(EXIT_CODE)
    ├── bin/fork_exec_wait.dart  explicit POSIX fork → exec(/bin/sh) → waitpid via dart:ffi (macOS/Linux)
    ├── tool/capture_evidence.sh runs the lab and samples ps/lsof while the child is running and blocked
    ├── output/child-result.txt  synthetic lab values from the latest run (the EXIT_CODE=0 experiment)
    ├── evidence/                real captured runs (logs, ps/lsof samples, result-file copies)
    ├── test/lab_test.dart       4 tests
    └── Worksheet.md             all worksheet answers, filled from the real runs
```

## Requirements → where it is met

| Slide requirement | Where |
|---|---|
| Parent starts a child with the same runtime, prints both PIDs (child prints PPID) | `bin/parent.dart` `main`; `bin/child.dart` `parentPid()` (libc `getppid` via FFI — `dart:io` has none) |
| Child prints identity, does a short bounded calculation (user mode) | `bin/child.dart` `sumOfSquares`; `--busy-seconds N` makes it long enough for `ps` to see `R` |
| Child waits for Enter (blocked) while you inspect its PID | `stdin.readLineSync()` in `bin/child.dart`; real `ps`/`lsof` in `evidence/inspect-exit7.txt` |
| Child writes synthetic lab values to `output/child-result.txt`; typed input not stored | `labValues()` / `outputFile()` in `bin/child.dart` |
| Parent waits and reports the exit code (7) | `await child.exitCode` → `Child exit code: 7` |
| Explicit fork / exec / wait (Linux/macOS) | `bin/fork_exec_wait.dart`, `evidence/fork-exec-wait.log` |
| Blocked vs ready vs running, print order | Worksheet §5, §8; `evidence/print-order-10-runs.txt` |
| Change-one-value experiment (EXIT_CODE 7 → 0) with prediction | `const int EXIT_CODE` in `bin/child.dart`; Worksheet §9; `evidence/run-exit0.log` |
| Observation table: PID, PPID, name, threads, labelled memory, "unavailable" fields | Worksheet §3 |
| File request through the OS, user/kernel boundary | Worksheet §2 |
| States, transitions, context switch, system calls, user/kernel mode | Worksheet §5, §6 |
| fork/exec/wait vs Windows CreateProcess | Worksheet §7 |
| Runtime decision (ADR) with an unanswered deployment question | Worksheet §10 |
| Quiz, self-review correction, exit explanation | Worksheet §11–13 |

## How to run (from `p02-lab/`)

```sh
dart pub get
# Terminal 1 (operator)
dart run bin/parent.dart                    # or: dart run bin/parent.dart --busy-seconds 5
# Terminal 2 (observer), using the child PID the lab printed
ps -o pid,ppid,stat,time,%cpu,rss,vsz,comm -p <CHILD_PID>,<PARENT_PID>
ps -M -p <CHILD_PID>                        # threads
lsof -a -p <CHILD_PID> -d 0,1,2             # stdin/stdout/stderr
# back in Terminal 1: press Enter, then
cat output/child-result.txt

dart run bin/fork_exec_wait.dart            # explicit fork/exec/wait (macOS/Linux only)
sh tool/capture_evidence.sh mylabel 4       # the same two-terminal routine, scripted, into evidence/
dart test
```

Experiment: edit `bin/child.dart` → `const int EXIT_CODE = 0;`, rerun `dart run bin/parent.dart`,
press Enter, record, then restore `7` (`dart test` checks it is 7).

## Real sample output (macOS 27.2.1 arm64, Apple M1, Dart 3.13.5, 2026-12-13)

```
[parent 25194 11:36:50.033] child started: child pid=25274. Parent now waits for the child to exit (blocked, not using CPU).
[child  25274 11:36:50.722] started: pid=25274 ppid=25194 platform=macos dart=3.13.5
[child  25274 11:36:54.732] calculation done: sum_of_squares(1..1000000)=333333833333500000 (rounds=4249, 4001 ms)
[child  25274 11:36:54.732] waiting for Enter -> blocked on stdin. Inspect me from another terminal:
[child  25274 11:36:56.839] wrote /Users/ymvy/Documents/asda-midterm/P02-os-kernels-process-lifecycle/p02-lab/output/child-result.txt; exiting with code 7
[parent 25194 11:36:56.850] wait finished: child 25274 has terminated
Child exit code: 7
```

`ps` while the child calculates, then while it waits for Enter (`evidence/inspect-exit7.txt`; paths shortened, `<-` notes added):

```
  PID  PPID STAT      TIME  %CPU    RSS      VSZ COMM
25194 25185 S      0:00.85   0.1 126912 489053424 .../dart-sdk/bin/dartvm      <- parent, waiting
25274 25194 R      0:01.92 100.8 139344 489053232 .../dart-sdk/bin/dartvm      <- child, running
...
25194 25185 S      0:00.85   0.0  40576 489048608 .../dart-sdk/bin/dartvm
25274 25194 S      0:04.87   0.0  40832 489048928 .../dart-sdk/bin/dartvm      <- child, blocked on stdin
```

Experiment (EXIT_CODE = 0): `Child exit code: 0`, file rewritten with `requested_exit_code=0`.
fork/exec/wait: `fork() returned 26658` / child `pid=26658` after exec / `exit status=7`; 30/30 repeats ok.
`dart test` → `+4: All tests passed!`

## Simulated, left out or different on purpose

- **Python → Dart.** No Python was run. Dart has no `-u` flag (the parent `flush`es where order matters)
  and no PPID API (libc `getppid` via `dart:ffi`). The process name in `ps` is `dartvm`, not `python3`:
  the `dart` launcher execs `dartvm` under the same PID.
- **fork in Dart** is a teaching demo only: the Dart VM is multithreaded, so the forked child does nothing
  but `write()` and `execv()`. Real Dart code should use `Process.start`.
- **Evidence was captured by a script** (`tool/capture_evidence.sh`) that feeds Enter through a FIFO,
  so fds 0/1/2 are a FIFO and a log file, not a terminal.
- **Not run:** Windows (CreateProcess) and Linux (`/proc`) — compared conceptually only. Activity Monitor
  was not used. System calls were not traced (`dtruss` needs SIP disabled); Worksheet §6 labels them as reasoning.
- The browser simulator and the online worksheet are course web tools; the sequence and answers are in Worksheet.md.
- The slides' project context here is a university lab-seat enrollment system (P01 used concert tickets).
  This lab saves synthetic values only and proves nothing about booking capacity.
