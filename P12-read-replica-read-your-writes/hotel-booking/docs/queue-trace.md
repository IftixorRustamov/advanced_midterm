# The confirmation email, taken out of the request

All runs below were made with the P11 code (folder P11-request-failure-safe-retry, port 8011;
P12 does not touch the notification queue) on a MacBook, PostgreSQL 18 and Redis 8
in Docker, a fresh database before each burst (`docker compose down -v`, `up -d --wait`),
2026-12-13. `dart run tool/burst.dart` sends 30 legal bookings (R7 and R8, one night each,
1–15 December) one after another.

## What the email was costing the guest

P10 Step 1 measured this before the queue existed: with `HOTEL_EMAIL_SECONDS=1` every booking
waited one second for the simulated mail server, so 30 bookings in a row took about 30 s. This
folder's code always has the queue, so that "before" run cannot be repeated here and no number for
it is given.

## With a queue in front of the sender

Same one-second sender. Every booking in the bursts below answered in under 0.1 s
(slowest 79–81 ms, 30 bookings in 0.3 s): the request no longer waits for the email.

## Why an unbounded queue is not the answer

`HOTEL_EMAIL_SECONDS=1 HOTEL_QUEUE_CAPACITY=10000 dart run bin/main.dart`, then the burst:

```text
Sending 30 bookings, one after another...

Accepted: 30
Rejected: 0
Slowest booking: 79 ms
Total: 0.3 s

GET /stats
{"searches":0,"databaseQueries":90,"cacheHits":0,"cacheMisses":0,"notificationsAccepted":30,"notificationsRejected":0,"notificationsCompleted":0,"notificationsQueued":29}
```

accepted 30, rejected 0, queued 29: every guest was answered at once and 29 emails sit in
memory behind a worker that sends one a second. A burst of 30,000 would leave about 30,000 in
memory with nothing refusing any of them — until the process runs out of memory and takes the
bookings down with the emails.

## With a bound, and counted rejections

`HOTEL_EMAIL_SECONDS=1 dart run bin/main.dart` (capacity 10), then the burst:

```text
Accepted: 30
Rejected: 0
Slowest booking: 81 ms
Total: 0.3 s

GET /stats
{"searches":0,"databaseQueries":90,"cacheHits":0,"cacheMisses":0,"notificationsAccepted":11,"notificationsRejected":19,"notificationsCompleted":0,"notificationsQueued":10}

GET /stats, 11 s later
{"searches":0,"databaseQueries":90,"cacheHits":0,"cacheMisses":0,"notificationsAccepted":11,"notificationsRejected":19,"notificationsCompleted":11,"notificationsQueued":0}
```

- accepted + rejected = 11 + 19 = 30, and queued (10) never went above the bound.
- Every booking succeeded (Accepted: 30): a refused email is not a refused room.
- 11 s later accepted 11 = completed 11 + queued 0: everything the queue took, it finished.

rejected above zero in normal running (no burst) would mean the bound, the worker count or the
sender is wrong; queued says which.

## What stopping the app does

Ctrl+C (SIGINT) straight after a bounded burst — the app log:

```text
Listening on http://localhost:8011
Draining the notification queue...
Notification worker stopped. accepted=11 completed=11 queued=0
```

The drain waited for the 10 queued emails before the worker stopped, so a polite shutdown owed
nobody an email. Without the drain the counters would still balance (accepted = completed +
queued) at the moment they are read; the queued jobs vanish a moment later with the process, and
nothing records that.

## What this design still loses

`kill -9`, a crashed container or a power cut loses every queued confirmation, and no counter
changes and nothing is logged: the reservation is durable and the job is not. (A forced kill was
used between runs here; the app printed nothing.) The honest fix is a transactional outbox — write
the job into the database in the same transaction as the booking, so the two are saved or lost
together. P17 builds it.
