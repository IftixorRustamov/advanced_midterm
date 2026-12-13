# P10 · Bounded async processing: take the email out of the request

Measure what a slow confirmation email costs the guest, move it to a bounded in-memory queue with a
background worker, show an unbounded queue filling up, add a bound with counted rejections, drain the
queue on shutdown, and record the concurrency model in ADR-004. Dart 3.13, PostgreSQL 18 and Redis 8
in Docker. Everything is in `hotel-booking/`, which is a full copy of the app starting from the
slides' P09 end state (the exclusion constraint).

## Requirements → where they are met

| Slide requirement / deliverable | Where |
|---|---|
| Step 1 · `sendSeconds` on the email sender, default 0 | `lib/notifications/src/email.dart` |
| Step 1 · `HOTEL_EMAIL_SECONDS` read in the wiring | `bin/main.dart` `runApi` |
| Step 1 · the burst tool (30 legal bookings, R7/R8, 1–15 Dec, then GET /stats) | `tool/burst.dart` |
| Step 1 · the "before" measurement | `docs/queue-trace.md` "What the email was costing the guest" |
| Step 2 · contract allows a Future; `reserve` awaits it; the queued sender | `lib/notifications/notifications.dart`, `lib/reservations/src/booking.dart`, `lib/notifications/src/queued.dart` |
| Step 2 · booking in milliseconds | `docs/queue-trace.md` "With a queue in front of the sender" |
| Step 3 · the unbounded burst, plus the 30,000 line | `docs/queue-trace.md` "Why an unbounded queue is not the answer" (`HOTEL_QUEUE_CAPACITY=10000`) |
| Step 4 · bound (capacity 10, 1 worker), full-queue policy (refuse and count) | `queued.dart` `sendConfirmation`; `HOTEL_QUEUE_CAPACITY`, `HOTEL_WORKERS` in `bin/main.dart` |
| Step 4 · four counters on GET /stats; OpenAPI 1.2.0 | `lib/api.dart` (`notificationCounts`); `docs/openapi.yaml` Stats schema |
| Step 5 · backpressure readings (straight after and about 11 s later), the rejected>0 line | `docs/queue-trace.md` "With a bound, and counted rejections" |
| Step 5 · the three queue tests (22 green) | `test/api_test.dart` (last three tests, built with `aConfirmation`) |
| Step 6 · `close({drain})` and the shutdown hook (SIGINT, and SIGTERM as well) | `queued.dart` `close`; `bin/main.dart` `stop` |
| Step 6 · drain vs no drain, and "What this design still loses" (outbox, P17) | `docs/queue-trace.md` last two sections |
| Step 7 · six shapes, five rejected with reasons about the work | `docs/design-notes.md` "# P10 design notes" |
| Step 8 · ADR-004 (context, decision, alternatives, consequences, when to revisit) | `docs/adr-004-notification-concurrency.md` |
| Quality scenario for the booking latency | `docs/quality-scenarios.md` S7 (new), S3 updated |
| Diagrams | `docs/diagrams.drawio`: two new pages, "P10 - Bounded queue" and "P10 - Shutdown and what is lost" |
| Earlier docs (P03–P09) | `docs/` (requirements, contexts, capacity, api-check, cache-experiment, interleaving, ADR-001/002/003, …) |

## How to run

This folder uses its own ports: PostgreSQL **5440**, Redis **6390**, the app **8010**. The slides use
5432/6379/5080. The P09 folder uses Redis 6390 and port 8010 for its second instance too, so do not run
P09 and P10 at the same time.

```bash
cd hotel-booking
docker compose up -d                      # project asda-p10: db + cache
dart pub get
dart analyze
dart test                                 # 22 checks
dart run bin/main.dart --demo
dart run bin/main.dart --race

# terminal 1: the app with a slow mail server (one second per email)
HOTEL_EMAIL_SECONDS=1 dart run bin/main.dart
# terminal 2
dart run tool/burst.dart
curl -s http://localhost:8010/stats       # again about 11 s later
# terminal 1: Ctrl+C drains the queue and prints the counters

# the variants measured in docs/queue-trace.md
HOTEL_EMAIL_SECONDS=1 HOTEL_EMAIL_QUEUE=off dart run bin/main.dart      # Step 1: email inside the request
HOTEL_EMAIL_SECONDS=1 HOTEL_QUEUE_CAPACITY=10000 dart run bin/main.dart # Step 3: effectively unbounded
HOTEL_EMAIL_SECONDS=1 HOTEL_DRAIN=0 dart run bin/main.dart              # Step 6: stop without draining
HOTEL_EMAIL_SECONDS=1 HOTEL_WORKERS=3 dart run bin/main.dart            # three workers, same bound

# the burst books the same 30 nights every time: empty the table between runs
docker compose exec -T db psql -U hotel -d hotel -c "TRUNCATE reservations; SELECT setval('reservation_ids', 101, false);"

docker compose down
```

## Real output (2026-12-13)

```text
$ dart test
+22: All tests passed!

$ dart run tool/burst.dart          (HOTEL_EMAIL_SECONDS=1 HOTEL_EMAIL_QUEUE=off: before)
Accepted: 30
Rejected: 0
Slowest booking: 1146 ms
Total: 30.6 s

$ dart run tool/burst.dart          (HOTEL_EMAIL_SECONDS=1, default bound 10)
Accepted: 30
Rejected: 0
Slowest booking: 106 ms
Total: 0.3 s
{"searches":0,"databaseQueries":90,"cacheHits":0,"cacheMisses":0,"notificationsAccepted":11,"notificationsRejected":19,"notificationsCompleted":0,"notificationsQueued":10}
{"searches":0,"databaseQueries":90,"cacheHits":0,"cacheMisses":0,"notificationsAccepted":11,"notificationsRejected":19,"notificationsCompleted":11,"notificationsQueued":0}     (about 11 s later)

Terminal 1 after SIGINT, 3 s after a burst:
Stopping the app with 11 confirmations accepted and 3 sent so far...

Draining the notification queue: 7 to go
Notification worker stopped.

accepted=11  completed=11  queued=0
Nobody was owed an email.

The same with HOTEL_DRAIN=0:
Stopping the app with 11 confirmations accepted and 3 sent so far...

(no drain) Notification worker stopped.

accepted=11  completed=4  queued=7
accepted == completed + queued: True
```

Every measurement, with the commands, is in `hotel-booking/docs/queue-trace.md`.

## What is simulated or left out

- The email sender is simulated. It sends nothing and waits `HOTEL_EMAIL_SECONDS` to behave like a
  slow mail server. SMS is not on the queue.
- The queue is in memory. A killed process (`kill -9`, a crash) loses it, and nothing records what
  was lost. The durable fix, a transactional outbox, is P17 and is not built here.
- The drain has no time limit, as in the slides.
- Measurement switches:
  - `HOTEL_EMAIL_QUEUE=off`: sends the email inside the request again, to show the Step 1 "before".
  - `HOTEL_DRAIN=0`: stops without draining, to show what Step 6's drain saves.
- SIGTERM is handled like SIGINT, so a normal deploy's stop drains the queue too.
- With the queue in front, a refused confirmation is counted on GET /stats, not reported in the
  booking response (`notificationFailed` stays false). See R6 in `docs/requirements.md` and ADR-004.
- Ctrl+C was sent as `kill -INT <pid>` to the app's process (the same signal).
- The P09 repair switches (`HOTEL_REPAIR`, `compare_repairs.dart`, `two_sessions.dart`,
  `integration_test/`) live only in `../P09-protect-the-last-seat/`. The P09 docs copied here say so
  at the top.
