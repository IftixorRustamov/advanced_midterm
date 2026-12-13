# P09 · Protect the last seat: repair the double booking four ways

Reproduce the double booking with two concurrent HTTP requests, write the interleaving down, try
the four repairs (in-process lock, `SELECT … FOR UPDATE` on a guard row, optimistic version
checking, a PostgreSQL exclusion constraint), measure what each costs, and keep the one no code path
can forget. Dart 3.13, PostgreSQL 18 and Redis 8 in Docker. Everything is in `hotel-booking/`.

## Requirements → where they are met

| Slide requirement / deliverable | Where |
|---|---|
| Step 1 · id sequence (`reservation_ids`, `nextReservationId`) | `db/init.sql`; `lib/reservations/src/booking.dart` (contract), `store.dart`, `postgres_store.dart`; `lib/api.dart` (counting store passes it on) |
| Step 1 · `HOTEL_SLOW_STEP`, `HOTEL_PORT` | `bin/main.dart` `runApi` |
| Step 1 · race tool, two bookings at the same moment | `tool/race_http.dart` |
| Step 2 · the interleaving, anomaly named (write skew) | `docs/interleaving.md` |
| Step 3 · in-process lock / list store refuses an overlap in `save` | `lib/reservations/src/store.dart` `save`; `dart run bin/main.dart --race` |
| Step 4 · second instance double-books again | `HOTEL_PORT=8010`; `docs/interleaving.md` "Step 4" |
| Step 5 · `SELECT … FOR UPDATE` on `room_booking_guard`, wait measured | `db/repairs.sql`; `tool/two_sessions.dart for-update`; `HOTEL_REPAIR=for-update` in `postgres_store.dart` |
| Step 6 · optimistic version check, redo measured | `tool/two_sessions.dart optimistic`; `HOTEL_REPAIR=optimistic` |
| Step 7 · btree_gist + `reservations_no_overlap` | `db/init.sql`; switch-on over dirty data in `docs/interleaving.md` |
| Step 7 · SQLSTATE 23P01 on `reservations_no_overlap` → `OverlapRejected` → 409 | `postgres_store.dart` `save`; `booking.dart` `reserve` |
| Step 7 · the two concurrency tests (19 green) | `test/api_test.dart` (last two tests) |
| Step 8 · ADR-003 with the rejected repairs and their measured costs | `docs/adr-003-booking-concurrency.md` |
| S2: 100 pairs at the same moment → 0 double bookings | `tool/compare_repairs.dart --pairs 100`; `docs/quality-scenarios.md` S2 |
| Steps 3–7 · each repair switched on in the app and raced over HTTP (plus SERIALIZABLE for comparison) | `HOTEL_REPAIR=none\|in-process-lock\|for-update\|optimistic\|serializable\|constraint`; `tool/compare_repairs.dart`; `integration_test/repairs_test.dart` |
| Earlier docs (P03–P08) | `docs/` (requirements, quality scenarios, contexts, capacity, OpenAPI 1.1.0, api-check, cache-experiment, ADR-001/002, diagrams.drawio with two new P09 pages) |

## How to run

This folder uses its own ports so it can sit next to the other practices: PostgreSQL **5439**,
Redis **6390**, the app **8009** (second instance **8010**). The slides use 5432/6379/5080/5081.

```bash
cd hotel-booking
docker compose up -d                      # project asda-p09: db + cache
dart pub get
dart analyze
dart test                                 # 19 checks
dart run bin/main.dart --demo
dart run bin/main.dart --race             # the list store: "Only one guest has R7."

# Step 1/4/7: the race over HTTP (terminal 1 and 2: the app, terminal 3: the tool)
HOTEL_SLOW_STEP=1 dart run bin/main.dart
HOTEL_SLOW_STEP=1 HOTEL_PORT=8010 dart run bin/main.dart
dart run tool/race_http.dart                          # both to 8009
dart run tool/race_http.dart http://localhost:8010    # Omar to the second instance

# Steps 5 and 6 as two real sessions, timed
dart run tool/two_sessions.dart for-update
dart run tool/two_sessions.dart optimistic

# every repair, raced over HTTP with one and two instances (+ S2's 100 pairs)
dart run tool/compare_repairs.dart --pairs 100
dart test integration_test                # the same repairs as 8 package:test tests

docker compose down
```

`two_sessions.dart`, `compare_repairs.dart` and `integration_test/` empty the reservations table;
the last two put the schema back the way P09 leaves it (constraint on, no guard table).

## Real output (2026-12-13)

```text
$ dart test
+19: All tests passed!

$ dart run tool/race_http.dart http://localhost:8010      (HOTEL_REPAIR=none: the P08 state)
Maya -> 201 Created   {"id":"R101","status":"Confirmed","notificationFailed":false}
Omar -> 201 Created   {"id":"R102","status":"Confirmed","notificationFailed":false}
Confirmed reservations for R7 on 12-14 Nov: 2
DOUBLE BOOKED: the room has two confirmed reservations for the same nights.

$ dart run tool/race_http.dart http://localhost:8010      (default: the exclusion constraint)
Maya -> 201 Created   {"id":"R101","status":"Confirmed","notificationFailed":false}
Omar -> 409 Conflict  {"title":"Unavailable","status":409,"detail":"The room is booked for at least one night of this stay."}
Confirmed reservations for R7 on 12-14 Nov: 1
CORRECT: one booking was accepted and one was refused.

$ dart run tool/two_sessions.dart for-update
Omar waited 0.92 seconds for a room he was never going to get.
```

| HOTEL_REPAIR | one instance | two instances | 100 pairs, two instances |
|---|---|---|---|
| none | 201/201 → 2 | 201/201 → 2 | 94 double-booked nights |
| in-process-lock | 201/409 → 1 | 201/201 → 2 | 11 double-booked nights |
| for-update | 201/409 → 1 | 201/409 → 1 | 0 double-booked, 0.92 s |
| optimistic | 201/409 → 1 | 201/409 → 1 | 0 double-booked, but 56 × 500 (gave up after 3 attempts) |
| serializable | 201/409 → 1 | 201/409 → 1 | 0 double-booked, but 137 × 500 (40001 after 3 attempts) |
| constraint (kept) | 201/409 → 1 | 201/409 → 1 | 0 double-booked, 0.28 s |

Full outputs, traces and psql errors: `hotel-booking/docs/interleaving.md`.

## Simulated, changed or left out on purpose

- The confirmation email is simulated (a counter), as in every practice so far.
- Ports differ from the slides (see above); the tools default to this folder's ports.
- The slides do Steps 5–6 by hand in two psql windows; `tool/two_sessions.dart` runs the same
  statements in two real sessions so the wait is timed reliably.
- Measurement switches:
  - `HOTEL_REPAIR=none|in-process-lock|for-update|optimistic|serializable|constraint`: runs the app
    with that repair, so each of the four repairs (and SERIALIZABLE) is shown holding or failing in
    the real app. The default, `constraint`, is the slides' end state.
  - `HOTEL_TRACE=1`: prints each statement with its time (the measured waits in `docs/interleaving.md`).
- The pool has 10 connections instead of the package default of 1, so a repair that holds a
  transaction waits at its lock, not for a connection. `BookingService.reserve` runs its unchanged
  check-and-save inside `store.guardBooking(room, …)` so the repair can be chosen at start-up.
- The Dart store autocommits each statement, so the trace has no `BEGIN … COMMIT` around a request
  (the slides' table is the Java one); `docs/interleaving.md` explains why the anomaly is the same.
- `docs/requests/`, ADR-001/002, contexts, quality scenarios, L04 notes and the P03–P06 drawio pages
  are short versions of the earlier practices' docs, so this folder stands on its own.
