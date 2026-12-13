# P02 Worksheet — OS introduction, kernels and process lifecycle (Dart port)

Done on my own (Iftixor Rustamov). Everything below is filled from my real runs in `evidence/`.

## 0. Environment and evidence labels

| Item | Value |
|---|---|
| Platform | macOS 27.2.1 (build 26B131), Darwin kernel 27.2.0 (`xnu-13432.41.4~25/RELEASE_ARM64_T8103`), Apple M1, 8 cores, 8 GiB RAM |
| Runtime | Dart SDK 3.13.5 (stable), `macos_arm64` — replaces the lab's Python 3.10+ |
| Inspection tools | `ps` (incl. `ps -M` for threads), `lsof`. macOS has **no Linux `/proc`**. Activity Monitor: **not used** (runs were captured from a script) → its columns are "unavailable" |
| How the runs were done | `tool/capture_evidence.sh` = operator + observer in one script: it starts `dart run bin/parent.dart`, samples `ps`/`lsof` on the printed PIDs, then delivers Enter through a FIFO |
| Labels | **Observed** = macOS runs on 2026-12-13 (`evidence/*`). **Reasoning** = inferred from the code/OS model, not sampled. **Not run** = Windows and Linux (no machine available); compared conceptually only |

## 1. Concept answers (pre-lab slides)

| Question | Answer |
|---|---|
| Double-clicking an app — what does it need? | CPU time to execute instructions, RAM for working data, OS services for files, devices, network. |
| Opening a saved text file? | Storage holds the bytes, the OS arranges the read, RAM holds the working copy, the CPU runs the code that displays it. |
| Three open apps = three at the same instant? | No. They may alternate on one core, run on different cores, or be waiting. |
| Why may an app not take all RAM? | Other processes need memory; the OS controls allocation and protection. |
| Does the kernel know "no more than 20 accepted bookings"? | No. That is an application/database rule; the kernel provides protected services. |
| Where does the supplied script run? | In a language-runtime process in user mode. Here: in a `dartvm` process (observed `COMM` column), requesting OS services through `dart:io` / libc. |
| One child.dart, two started copies? | One script file, two runtime processes (we saw two `dartvm` PIDs, 25194 parent and 25274 child, both from the same Dart SDK binary). |
| Why is "I saw Python/Dart" incomplete? | It does not say *which* process, *when*, or its parent. We record PID, PPID, time and command line. |
| Does separate memory stop two processes saving the same final seat? | No — they can still update shared external data; coordination comes later (P11). |
| Does 2 + 3 need a system call? | No — user-mode arithmetic. Printing or saving the result needs OS services. |
| Entering the kernel = another process scheduled? | No. A mode transition and a context switch are different operations. |
| Key arrives while a process waits — must it run instantly? | No. It becomes ready; the scheduler still has to dispatch it. |
| "Hybrid" kernel = half Windows, half Linux? | No. It describes how kernel services are organised (Windows NT, macOS XNU). |

## 2. Task 1 — a file request through the OS (child saves synthetic text)

```
  USER MODE (process dartvm, PID 25274)                       |  KERNEL MODE
                                                              |
  child.dart  sumOfSquares(1..1000000)   <- stays in user     |
     | (CPU + working RAM only, no system call)               |
     v                                                        |
  child.dart  outputFile().writeAsStringSync(labValues(...))  |
     v                                                        |
  dart:io File API (Dart VM runtime, C++)                     |
     v                                                        |
  libc wrappers  open() / write() / close()  ---- system call =====> XNU kernel:
                                                              |      permission check, VFS + APFS
                                                              |      filesystem, buffer cache, SSD driver
     <------------------------------------------------ result (fd number / bytes written / error)
     v
  child prints "wrote .../output/child-result.txt"
```

| Resource | Where in this run |
|---|---|
| CPU | the calculation; `ps` showed child `%CPU 100.8`, `STAT R`, `TIME 0:01.92` while busy (sample 1, run `exit7`) |
| Working RAM | `result`, `rounds`, the string built by `labValues` — private to PID 25274 |
| Stored file | `output/child-result.txt` (422 bytes) |
| When the process ends | its private working memory is released; the saved file stays (we read it after the child was gone — `ps -p 25274` → no such process) |

"Reject the 21st accepted booking" does **not** belong on this path: it is an application/data rule, not a
kernel decision. This lab saves synthetic text, not bookings.

## 3. Task 2 — observation table (Observed, macOS, run `exit7`, 2026-12-13 11:36)

Command (operator): `dart run bin/parent.dart --busy-seconds 4` (via `tool/capture_evidence.sh exit7 4`).
Full raw output: `evidence/run-exit7.log`, `evidence/inspect-exit7.txt`.

| Field | Parent | Child | Tool / label |
|---|---|---|---|
| PID | 25194 | 25274 | printed by the lab and matched in `ps` |
| PPID | 25185 (`sh`, the script's shell) | 25194 (= parent PID) | printed (via libc `getppid` FFI) and `ps` agree |
| Name (`COMM`) | `.../dart-sdk/bin/dartvm` | `.../dart-sdk/bin/dartvm` | `ps -o comm` |
| Command line | `dartvm --resolved_executable_name=.../bin/dart … bin/parent.dart --busy-seconds 4` | `dartvm … /…/p02-lab/bin/child.dart --busy-seconds 4` | `ps -o args` |
| State while child calculates (11:36:51) | `S` | `R`, `%CPU 100.8`, `TIME 0:01.92` | `ps -o stat` — sampled |
| State at Enter prompt (11:36:56) | `S`, `%CPU 0.0` | `S`, `%CPU 0.0`, `TIME 0:04.87` | `ps -o stat` — sampled |
| Threads | 7 | 7 | `ps -M -p` (Dart VM is multithreaded; one thread had `UTIME 0:03.99` = the calculation) |
| RSS (resident) | 126 912 KiB busy → 40 576 KiB at prompt | 139 344 KiB busy → 40 832 KiB at prompt | `ps -o rss`, KiB |
| VSZ (virtual) | 489 053 424 KiB (~466 GiB) | 489 053 232 KiB | `ps -o vsz`, KiB — address-space reservations, not RAM |
| Open std streams | — | fd 0 `FIFO` (read), fd 1/2 `REG` → `evidence/run-exit7.log` (write) | `lsof -a -p 25274 -d 0,1,2` |
| After Enter | printed `Child exit code: 7` | gone (`ps -p 25274` → no such process) | `ps` |
| Activity Monitor columns, Linux `/proc` | unavailable | unavailable | not used / not on macOS |

Process tree (observed): `/bin/zsh → sh → dartvm 25194 (parent) → dartvm 25274 (child)` (ancestors above the shell omitted).

Notes on the evidence:
- We started `dart`, but `ps` shows `dartvm` with **the same PID** and PPID = the shell. So the `dart`
  launcher replaced its program with `dartvm` inside the same process — a real-world exec (same PID)
  we did not write ourselves. (Reasoning from the PID/PPID; we did not trace the syscall.)
- In the second run (`exit0`, busy 1 s) the first sample came just after the calculation ended and shows
  `S` with a decaying `%CPU 91.2`: **sampling can miss a short calculation**; an idle snapshot does not
  prove the process never computed (see `evidence/inspect-exit0.txt`).
- Child RSS fell from 139 344 KiB to 40 832 KiB in run `exit7` but stayed at about 140 000 KiB (140 368 →
  140 352 KiB) in run `exit0` (`ps -o rss`, KiB). We record the values;
  we do not rank or explain them from two samples. VSZ ≫ RSS does **not** mean the tool is wrong — they
  measure different things.
- In an interactive terminal fd 0/1/2 would be `/dev/ttys…` and `STAT` would carry `+` (foreground);
  here they are a FIFO and a log file because the script supplied stdin/stdout.

## 4. Task 3 — run, finish and explain

**Prediction (before Enter):** the child saves synthetic lab values to `output/child-result.txt`, exits
with 7, and the parent prints `Child exit code: 7`. Typed input is not stored.

**Observed (`evidence/run-exit7.log`):**

```
[parent 25194 11:36:50.006] started: pid=25194 ppid=25185 platform=macos
[parent 25194 11:36:50.014] starting child: /Users/ymvy/development/flutter/bin/cache/dart-sdk/bin/dart /Users/ymvy/Documents/asda-midterm/P02-os-kernels-process-lifecycle/p02-lab/bin/child.dart --busy-seconds 4
[parent 25194 11:36:50.033] child started: child pid=25274. Parent now waits for the child to exit (blocked, not using CPU).
[child  25274 11:36:50.722] started: pid=25274 ppid=25194 platform=macos dart=3.13.5
[child  25274 11:36:54.732] calculation done: sum_of_squares(1..1000000)=333333833333500000 (rounds=4249, 4001 ms)
[child  25274 11:36:54.732] waiting for Enter -> blocked on stdin. Inspect me from another terminal:
[child  25274 11:36:54.732]   ps -o pid,ppid,stat,time,rss,vsz,comm -p 25274
[child  25274 11:36:56.839] wrote /Users/ymvy/Documents/asda-midterm/P02-os-kernels-process-lifecycle/p02-lab/output/child-result.txt; exiting with code 7
[parent 25194 11:36:56.850] wait finished: child 25274 has terminated
Child exit code: 7
```

`output/child-result.txt` from that run (copy: `evidence/child-result-exit7.txt`):

```
# P02 synthetic lab values (Dart port). Not a booking; typed input is not stored.
run_at=2026-12-13T11:36:56.837193
child_pid=25274
parent_pid=25194
platform=macos
os_version=Version 27.2.1 (Build 26B131)
cpu_count=8
runtime=dart 3.13.5
executable=/Users/ymvy/development/flutter/bin/cache/dart-sdk/bin/dart
calculation=sum_of_squares(1..1000000)
calculation_result=333333833333500000
busy_seconds=4
requested_exit_code=7
```

Matches the prediction. What happened, in order: parent starts → asks the OS to create the child →
parent waits → child prints identity → child calculates (user mode, ~4 s busy) → child blocks reading
stdin → Enter arrives → child writes the file (system calls) → child exits with 7 → the parent's wait
completes → parent prints the exit code.

**Explicit fork / exec / wait (Observed, `evidence/fork-exec-wait.log`, `dart run bin/fork_exec_wait.dart`):**

```
[parent 26631] calling fork()
[parent 26631] fork() returned 26658 -> that is the child PID
[parent 26631] calling waitpid(26658) -> parent blocks until the child exits
[child  before exec] fork() returned 0 -> I am the child; calling execv(/bin/sh)
[child  after exec] now running /bin/sh: pid=26658 ppid=26631
[parent 26631] waitpid returned pid=26658, exited normally=true, exit status=7 (child reaped, no zombie left)
```

- fork returned **26658** in the parent and **0** in the child.
- after `execv("/bin/sh")` the shell reports `$$` = **26658** — exec replaced the program, the PID stayed.
- `waitpid` blocked the parent, then returned status 7 and reaped the child.
- Repeated 30 times: 30 ok, 0 failed/hung (`evidence/fork-exec-wait-30-runs.txt`). Caveat: the Dart VM is
  multithreaded, so the child does only `write()` + `execv()`; this is a teaching demo, not a pattern.

## 5. Task 4 — states and transitions

| Process | From → to | Reason (event) | Evidence |
|---|---|---|---|
| child | new → ready | process created by the parent's start request, admitted | reasoning |
| child | ready → running | scheduler dispatch | reasoning; then sampled `R` at 11:36:51 |
| child | running → blocked | **input unavailable**: `stdin.readLineSync()` → `read()` on an empty FIFO | prompt printed 11:36:54.732; sampled `S`, `%CPU 0.0` at 11:36:56 |
| child | blocked → ready | **input arrived** (Enter written to the FIFO) | reasoning (interval too short to sample) |
| child | ready → running | **scheduler dispatch** | reasoning; file write logged 11:36:56.839 |
| child | running → terminated | `exit(7)` | `ps -p 25274` → gone; parent got 7 |
| parent | running → blocked | waits for child completion (`await child.exitCode`) | sampled `S` in both samples |
| parent | blocked → ready | **child termination makes its completion information available** | reasoning |
| parent | ready → running → terminated | dispatch, prints `Child exit code: 7`, exits 0 | log line 11:36:56.850 |

The parent's wait is an independent story: the parent was blocked while the child was first **running**
(sample 1: parent `S`, child `R`) and later **blocked** on input (sample 2) — a waiting parent does not
imply a waiting child. The saved file belongs to the child's file operation, not to the wait.

Dart detail (reasoning, from how the Dart VM works): `await child.exitCode` leaves the main thread idle in
the VM's event loop; the VM's process-exit handling reaps the child and posts the exit code to the isolate.

```mermaid
stateDiagram-v2
    [*] --> New
    New --> Ready: created + admitted
    Ready --> Running: scheduler dispatch
    Running --> Ready: preempted (timer interrupt)
    Running --> Blocked: must wait (stdin read, child wait)
    Blocked --> Ready: event arrives (Enter / child exited)
    Running --> Terminated: exit(7)
    Terminated --> [*]: parent's wait reaps it
```

Simulator sequence (for the browser simulator): create → dispatch → request input → deliver input →
dispatch → exit. "Deliver input" while *ready* is rejected: only a blocked process is waiting for input.

## 6. Context switch, system calls, user/kernel mode

- **Context switch:** the OS saves the outgoing execution context (registers, next-instruction location)
  and restores another. When our child blocked in `read()`, its thread stopped and the core ran other
  work. It does **not** save the child's variables to disk — only the explicit file write did that.
- **System calls used by this lab (reasoning; not traced — `dtruss` needs SIP disabled):** process start
  (`fork`/`execve` or `posix_spawn` depending on the runtime), `read` (stdin), `write` (stdout, result
  file), `open`/`close` (result file), `wait4`/`waitpid` (child completion), `getpid`/`getppid`, `exit`;
  `kevent` for the Dart event loop. To our reading of the Dart SDK source, `Process.start` on macOS
  forks and then execs in the child — so the portable call is not proof of a literal fork on every run.
- **User vs kernel mode:** `sumOfSquares` ran entirely in user mode (thread `UTIME 0:03.99`, no I/O).
  `read`/`write`/`open` enter kernel mode through a controlled entry and return to the same process;
  only when `read` had to wait did the OS block it and schedule other work.

## 7. fork / exec / wait vs Windows CreateProcess (Windows: **not run**, conceptual)

| | POSIX (Linux/macOS) — observed above | Windows |
|---|---|---|
| Create | `fork()` duplicates the caller; both continue from the call; parent gets child PID, child gets 0 | `CreateProcess` creates a new process **and its initial thread** running the named program — no duplicate-and-continue |
| Run a new program | `exec*()` replaces the program inside the same PID | part of `CreateProcess` (program + command line + startup info) |
| Wait | `waitpid()` blocks, returns exit status and reaps the zombie | `WaitForSingleObject` on the process handle, then `GetExitCodeProcess`, then `CloseHandle` |
| Identifiers | PID | process/thread **handles** and IDs |
| Dart | `Process.start` (portable) or FFI `fork` as in `bin/fork_exec_wait.dart` | `Process.start` works; `bin/fork_exec_wait.dart` refuses to run (no fork) |

## 8. Print-order question

Must the parent's first print appear before the child's first print? **No.** In our 10 runs
(`evidence/print-order-10-runs.txt`) the parent's "child started" line came first **every time**
(the child's Dart VM needs ~0.6 s to start: 11:36:50.033 vs 11:36:50.722). That is one machine's
behaviour, not a guarantee: without a dependency, scheduling and output buffering can change the order.
In `fork_exec_wait` the parent printed "waitpid … blocks" *before* the child's pre-exec line, even though
the child ran concurrently. The only ordering we can claim: **"wait finished" / "Child exit code" came after
the child terminated**, because the wait depends on it. Dart has no `-u` flag; the parent `flush`es before
`fork` so nothing buffered is copied.

## 9. Change one value — EXIT_CODE 7 → 0

| Step | Record |
|---|---|
| Prediction | The parent will report `Child exit code: 0`. The output file will **not** disappear; it will be rewritten by the new run and contain the new PIDs and `requested_exit_code=0`. |
| Change | `bin/child.dart`: `const int EXIT_CODE = 7;` → `const int EXIT_CODE = 0;` (only this line) |
| Command | `sh tool/capture_evidence.sh exit0 1` (= `dart run bin/parent.dart --busy-seconds 1`, Enter after the prompt) |
| Output | `[child  25975 11:37:16.586] wrote …/output/child-result.txt; exiting with code 0` / `Child exit code: 0` |
| Saved file | `child_pid=25975`, `parent_pid=25930`, `busy_seconds=1`, `requested_exit_code=0` (copy: `evidence/child-result-exit0.txt`) |
| Conclusion | Prediction confirmed. Exit status and file contents are **different outputs**: changing the return value changed what `wait` reported, not whether the file was written. 0 conventionally means success, but the meaning comes from the program's contract. |
| Restore | `EXIT_CODE` set back to 7 (`dart test` checks this). `output/child-result.txt` is left from this last run. |

## 10. Runtime decision (ADR-P02-001, provisional)

| | |
|---|---|
| **Requirement** | The team must be able to run and inspect a backend on its available computers (macOS arm64 here; classmates on Windows/Linux). |
| **Options** | (a) C#/.NET — the course's provisional route; (b) **Dart** — the agreed alternative for this student (course slides offer Dart variants); (c) Java — mentioned by the course as another alternative |
| **Provisional choice** | **Dart** for the course project, because the later practices are followed with their Dart variants and the SDK (3.13.5) already runs and can be inspected here (`ps`, `lsof` worked on `dartvm`). |
| **Cost** | Smaller server-side ecosystem than .NET/Java (DB drivers, observability libraries to check); the VM is multithreaded (7 threads even for a tiny script) so fork-style tricks are unsafe; different from the course's main examples. |
| **Evidence / unknowns** | This lab only shows that a Dart process can be started, inspected and waited on. It says **nothing** about performance, concurrency correctness or the capacity rule — we do not choose by one tiny process. |
| **Unanswered deployment question** | Where will the backend run in production (Linux container? which host?), and does the course require a .NET deployment for assessment? |
| **Reconsider when** | the deployment target or a required library is not available for Dart, or later load/concurrency evidence (P11, P25) shows a problem. |

## 11. Quiz / short cases (choice + deciding fact)

| Case | Answer | Deciding fact |
|---|---|---|
| Child asked for keyboard input, none available | **Blocked** | missing event (input) |
| One child file, two started copies | **One file, two processes** | process identity |
| fork returns 0 — parent or child? | **Child** (parent gets the child PID; we saw 26658 vs 0) | process identity |
| 4100 forks 4101, 4101 execs — new program's PID? | **4101** (we saw 26658 before and after exec) | exec keeps identity |
| Has all input, another task uses the only core | **Ready** | waiting for CPU, not an event |
| Parent waiting ⇒ child waiting? | **No** (sample 1: parent `S`, child `R`) | independent states |
| Kernel entry ⇒ context switch? | **No** | privilege vs scheduling |
| Context switch saves my document? | **No** | execution state ≠ saved file |
| After input arrives, which extra event? | **Dispatch** | ready needs CPU |
| Large VSZ, small RSS — tool wrong? | **No** (489 053 232 vs 40 832 KiB) | different measures |
| Windows handle 12 = Linux fd 12? | **No** | different contracts |
| Linux PID in WSL2 = Windows PID? | **Don't assume** | different process environments |
| `os.fork` unchanged on Windows? | **No** — use the portable subprocess/`Process.start` route | platform-specific API |
| Separate memory stops double-booking the final seat? | **No** | shared external data |
| Parent's first print must come first? | **No** | no ordering dependency |
| Exit code 7 → 0: what does the parent report? | **0**, file remains with `requested_exit_code=0` | exit status ≠ saved file |
| Hardest distinction (for me) | Blocked vs ready. I kept wanting to call the child "ready" the moment Enter arrived. Blocked = waiting for an event (input); ready = it has its input and just needs the CPU, so it still needs a dispatch. | missing event vs missing CPU |

## 12. Self-review — one correction

I worked alone, so I re-read my own observation notes against the slide's checklist for the observation
table ("labelled memory": say which measure, which tool, which unit). The note under §3 said:

- **Before:** "RSS fell from ~139 MB to ~41 MB in run `exit7` but stayed ~140 MB in run `exit0`."

That is wrong on the unit: `ps -o rss` reports KiB, and 139 344 KiB is about 136 MiB, not 139 MB. It
also didn't say whose RSS it was. I changed it to the exact values with tool and unit:

- **After:** "Child RSS fell from 139 344 KiB to 40 832 KiB in run `exit7` but stayed at about 140 000 KiB
  (140 368 → 140 352 KiB) in run `exit0` (`ps -o rss`, KiB)."

I also checked that the Windows column in §7 is marked *not run, conceptual* — it already was.

## 13. Exit explanation

The kernel manages the protected stuff — CPU time, memory, files — and my child process only got at it
through system calls: `read` on stdin and `open`/`write`/`close` for `child-result.txt`. The calculation
itself never left user mode. My child (PID 25274) was blocked at the Enter prompt until the newline arrived
on its stdin (a FIFO from my capture script): `ps` showed `S` with 0.0 % CPU, while 5 s earlier it was `R`
at 100.8 %. Ready would have meant it already had its input and was only waiting for the CPU. In the
fork demo, fork created child 26658, and exec replaced its program with `/bin/sh` but kept PID 26658.
The saved file is not the process's working memory, so it was still there after the child exited and
was reaped — I read it after `ps -p 25274` said the process was gone.
