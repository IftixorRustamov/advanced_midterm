# ADR-004: Send confirmation emails from a bounded queue

- Status: accepted
- Date: 2026-12-13
- Supersedes: nothing. Extends ADR-003 (the booking rule in the database).

## Context

Sending the confirmation email inside the booking request made a booking of about 7 ms take more
than a second (`docs/queue-trace.md`: one booking 1.08 s, 30 bookings 30.6 s with
`HOTEL_EMAIL_SECONDS=1`). The guest waits for a mail server for no reason. The room is theirs as
soon as the reservation is committed, and the 201 response already tells them so. The email adds
nothing to that answer.

Taking the email out of the request needs somewhere to put it. The obvious first answer, an
unbounded queue, swaps a slow request for unbounded memory growth. A burst of 30 bookings left 29
jobs in memory (measured, `HOTEL_QUEUE_CAPACITY=10000`). A burst of 30,000 would leave 30,000 and
need about 8 h 20 min to drain at one email per second. If the process died first, those emails
would be lost.

## Decision

Send confirmations from a **bounded in-memory queue** drained by a background worker
(`lib/notifications/src/queued.dart`).

- The queue holds 10 jobs and there is 1 worker (`HOTEL_QUEUE_CAPACITY`, `HOTEL_WORKERS`).
- When the queue is full, a job is **refused and counted**, not waited for. The booking still
  succeeds, because a confirmation is not a booking. Measured: 30 bookings answered 201 in 0.3 s,
  with 11 confirmations accepted and 19 rejected.
- `GET /stats` publishes four counters: `notificationsAccepted`, `notificationsRejected`,
  `notificationsCompleted` and `notificationsQueued`. Once nothing is in flight,
  `accepted = completed + queued`.
- Stopping the app (SIGINT or SIGTERM) drains the queue before the worker stops. Measured: 7 queued
  emails were sent, the app exited 7.9 s after the signal, and the shutdown printed "Nobody was owed
  an email."

The concurrency model is **one bounded queue with a worker**, the simplest design that has a
limit. The four questions answer it: the request does not own the work (it only causes it), there
is one stage, it needs a limit, and the only shared mutable state is the queue itself. The
alternatives below are all reasonable in other situations, and all bigger than this work needs.

## Alternatives considered

**No queue: keep sending inside the request.** This is the simplest option, and the measurement
already rules it out. Every guest waits a second for a mail server, and if the mail server goes
down, booking goes down with it.

**An unbounded queue.** It is one line shorter than a bounded one, but it has no answer to "what
happens when the consumer is slower than the producer for long enough". Memory grows until the
process dies. Rejected: without a bound, the limit is the machine's memory, and nobody chose it.

**An actor per room.** One mailbox per room, with messages handled one at a time. It would also
serialise each room's bookings. Rejected: that moves the booking rule out of the database, which
ADR-003 has just decided against, and it is a much larger change than sending an email needs.

**A reactive pipeline.** Backpressure is built into the protocol, and pipelines compose well when
there are many stages. Rejected for now: this work has one stage, and a pipeline library with its
operators is a lot to take on for one email.

**Fork–join.** Wrong shape. Fork–join splits one piece of work into parts and waits for all of
them. The email is not part of the booking, and nobody waits for it.

**Structured concurrency.** It is the right default for work a request owns, because a task cannot
outlive the scope that started it. That is exactly why it does not fit: the email has to outlive
the request.

**Software transactional memory.** It solves a different problem: changing shared in-memory state
without locks. There is no shared state to compose here. The queue is the only shared thing, and on
one Dart isolate it is already safe without locks.

## Consequences

- A booking answers in milliseconds (7 ms measured once the pool is warm) and no longer depends on
  the mail server being up.
- **Under a burst, some guests get a room and no email.** In the measured burst that was 19 of 30
  guests. The number is counted and visible (`notificationsRejected`), not a silent delay, but those
  guests are still not told.
- **The queue is in memory.** A clean shutdown drains it. `kill -9`, a crash or a power cut loses
  what was queued, and nothing records which guests were owed an email. In the run without the
  drain, 7 jobs were still counted as queued when the process exited, and then they were gone.
- The counters are the monitoring. If `notificationsRejected` is above zero in normal running, the
  bound, the worker count or the sender is wrong.
- The drain has no time limit. A queue that is still being filled would keep a shutdown waiting.
- The booking and the confirmation now succeed and fail independently. That is what makes the first
  consequence possible and the second one tolerable.

## When to revisit

- When a lost confirmation stops being acceptable. The fix is a transactional outbox, which P17
  builds.
- When `notificationsRejected` is regularly above zero. Then the bound, the worker count or the
  sender is wrong, and `notificationsQueued` shows which.
- When a second kind of background job appears. At two queues with hand-rolled workers, a real job
  runner becomes cheaper than maintaining our own.
