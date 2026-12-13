# Design notes: hotel booking app

My notes from each practice, P03 onwards. The test counts, demo lines and race lines match the
runs recorded in each practice's own folder. Timings and measured counts are in docs/cache-experiment.md,
docs/interleaving.md and docs/queue-trace.md, not here.

# P03 design notes

## Why design before code
Low-level design decides which classes the app has (Guest, Room, DateRange, Reservation,
ReservationStore, EmailSender, BookingService), what each one keeps and which methods it
has, and which class calls which, so that a rule such as "no two guests share a night"
has exactly one home before anyone types code.

## Where the methods live
- `cancel()` lives in Reservation, because cancelling only changes the reservation's own
  status from Confirmed to Cancelled; nothing is deleted and no other object needs to know how.
- `hasOverlap(room, stay)` lives in ReservationStore, because only the store can see all the
  reservations, and the question is "does any of them block this room for these nights?".

## Activity traces
- Omar, R7, 13–15 November (Maya has 12–14): first diamond "Check-out after check-in?" Yes.
  Second diamond "A Confirmed booking shares a night?" Yes, the night of the 13th.
  The request ends at "Unavailable · save nothing".
- Nora, R7, 14–16 November (Maya has 12–14): first diamond Yes. Second diamond No: Maya
  checks out on the 14th, so no night is shared. Save the reservation as Confirmed, send the
  confirmation email, end: "Accepted R102".
- Omar, R8, 15–15 November: first diamond "Check-out after check-in?" No. The request ends
  at "InvalidDates · save nothing"; the second diamond is never reached.

## Prediction
I predicted Nora's request for R7, 14–16 November: Accepted, with id R102. Her check-in day is Maya's
check-out day, so the stays share no night, and R101 is the only reservation saved before hers.

## The race
My prediction: when Maya and Omar book R7 for 12–14 November at the same moment, R7 will have
two Confirmed reservations.

What happened: both requests got Accepted (R101 and R102), and R7 has two Confirmed
reservations for the same nights, so R3 is broken. The problem sits between
`store.hasOverlap(room, stay)` and `store.save(reservation)` in `reserve`: both requests
checked before either one saved, and each saved on the strength of its own out-of-date answer.

# P04 design notes

## Refactoring
A refactoring changes how the code is organised (names, files, which class depends on
which) and must not change anything the app does.

Must stay the same:
- The tests from Step 2: all 6 still pass after every move.
- The demo output: the same nine lines as in P03.
- The race demo: still "Double booking!" (refactoring does not fix bugs).

## What our code breaks
- BookingService asks for exactly ReservationStore (D: dependency inversion).
  In P07 we would have to edit BookingService just to use a database.
- BookingService asks for exactly EmailSender (D and O: open/closed).
  Adding SMS confirmations would mean editing BookingService's constructor and `reserve`,
  and no test can make the email fail to prove the booking survives.

## Proof
- Tests: 6 passed (`dart test` → `All tests passed!`), no test body changed.
- Demo: the same nine lines as in P03.
- Race: still double-booked ("Double booking! Both requests checked before either one saved.").

# P06 design notes

## Before
- Tests: 8 passing (the 6 from P04 plus R6 and SMS).
- Demo: the nine lines from P03/P04.
- Race: still "Double booking!".

## Modules

| Module | Public contract (others may use) | Internal code (only the module, the wiring and the tests) |
|---|---|---|
| Rooms | Room, the room catalog promise (RoomCatalog) | InMemoryRoomCatalog |
| Reservations | BookingService, BookingResult, Reservation, DateRange, Guest, ReservationStatus, the store promise (ReservationStore) | InMemoryReservationStore |
| Payments | PaymentStatus, the payment service promise (PaymentService) | SimulatedPaymentService |
| Notifications | Confirmation, the notification sender promise (NotificationSender) | EmailNotificationSender, SmsNotificationSender |

In Dart each module is a folder: `lib/<module>/<module>.dart` is the contract, `lib/<module>/src/` the internal code.

## Architecture rules
1. Reservations uses only the public contracts of other modules: BookingService may use the
   Notifications contract, never the email sender.
2. Rooms does not depend on any other module: it knows nothing about reservations, money or messages.
3. Payments and Notifications do not depend on Reservations: the arrows point one way, from
   Reservations outwards, so there is never a dependency circle.

The checks live in `test/architecture_test.dart` and read the import lines of each module.

## Broken on purpose
I added the email sender's import to booking.dart. Rule 1 failed ("Reservations uses only the
public contracts of other modules"), and the message named
`lib/reservations/src/booking.dart imports package:hotel_booking/notifications/src/email.dart`.
The 8 behaviour tests stayed green; removing the import made every check green again.

## After
- Tests: 11 green (8 behaviour + 3 architecture), the same as "Before" plus the 3 new checks.
- Demo: the same nine lines as "Before".
- Race: still "Double booking!" (P09 fixes it). Same as "Before".

# P07 design notes

## API decisions
- Free rooms come back in text order of the room number, so R10 comes before R7; `after`
  compares text too, and every client knows what "the next page" means.
- A client compares the problem's `title` (Unavailable, InvalidDates, UnknownRoom,
  InvalidRequest, NotFound); `detail` is a sentence for people and may change.
- The room type is not a fixed list in the contract: it is catalog data from the rooms table
  (Standard, Deluxe), so a new type needs no API change.

## API tests
- Search: `GET /rooms/availability?checkIn=2026-11-12&checkOut=2026-11-14` → 200 and the exact body with R7 and R8.
- Book, then book again: POST Maya for R7 12–14 Nov → 201 `{"id":"R101",…}`; POST Omar for R7 13–15 Nov → 409 Unavailable.
- Wrong dates: POST with checkOut equal to checkIn → 400 InvalidDates as `application/problem+json`.
- Cancel twice: POST Maya, then `DELETE /reservations/R101` twice → 204, then 404 NotFound.

## After
- Checks: 15 green (8 behaviour + 3 architecture + 4 API).
- The seven requests of docs/api-check.md against PostgreSQL answer as expected.
- Restart check: Maya's second booking (R102) is still there after the app restarts, because it is a row in PostgreSQL.

# P08 design notes

## Cache rule
Booking never reads the cache: POST and DELETE ask PostgreSQL, the source of truth; only
`GET /rooms/availability` reads Redis.

## After
- Checks: 17 green (8 behaviour + 3 architecture + 6 API, including the two cache tests).
- The two measurements (no cache, cache-aside with TTL 30 s) are in docs/cache-experiment.md:
  the cache turns one database query per room per search into one per room per cached copy.
- Stale result: without invalidation a search within 30 s still listed R7 after Maya booked it,
  but Omar still got 409, because booking reads PostgreSQL. Fix: every successful POST and
  DELETE raises `availability:version`, so the next search misses and sees R8 only.

# P09 design notes

## What was wrong
The booking rule was checked by code that reads, decides and then writes. Two requests can
both read "no clash" before either writes: write skew, not a lost update, so Repeatable Read
does not stop it and `SELECT … FOR UPDATE` on the reservations has no row to lock.

## Where a rule must live
If several processes must obey a rule, it has to live in the thing they all share: the
database. A lock inside the app protects one process's threads and nothing else.

## Repair kept
The exclusion constraint `reservations_no_overlap` in PostgreSQL, with the pre-check in
`BookingService.reserve` kept in front of it for a readable 409. The store turns SQLSTATE
23P01 on that constraint (and only that one) into OverlapRejected, and the service answers
Unavailable. Reasons and costs of the other three repairs: ADR-003 and docs/interleaving.md.

# P10 design notes

I went through the six shapes from the slides one by one:

- Actor per room: rejected, because it would serialise bookings per room and move the booking rule out of the database, which ADR-003 just put there.
- Reactive pipeline: rejected, because this work has only one stage; backpressure built into a many-stage protocol is more than one email needs.
- Fork–join: rejected, because the email is not a part of the booking and nobody waits for it to finish.
- Structured concurrency: rejected, because a task may not outlive its scope, and the whole point is that the email outlives the request.
- Software transactional memory: rejected, because there is no shared mutable state to compose; the queue is the only shared thing.
- Kept: a bounded in-memory queue with one worker and counted rejections, because the request does not own this work, it has one stage and it needs a limit.
- What it still cannot do: survive the process dying; `kill -9` loses every queued confirmation and nothing records it (the transactional outbox in P17 fixes that).

# P11 design notes

- Step 1: the test `the same key twice makes one booking and returns the same id` posts Maya's R7
  booking twice with `Idempotency-Key: k-7f3a` and expects 201 with the same body both times and
  one reservation. Against the P10 code the retry got `409 Unavailable` — for Maya's own room
  (`Expected: <201> Actual: <409>`, 22 other checks green). Over HTTP, `tool/retry_http.dart`
  against the P10 app gave the same: attempt 1 timed out at 500 ms, attempt 2 got 409, and psql
  showed exactly one row, R101 for Maya.
- Step 4: a 23505 (unique violation) on `INSERT INTO idempotency_keys` now means "this request
  has been seen before": roll back to the savepoint, read the stored hash and reservation id, and
  answer with that booking instead of booking again. Any other error is rethrown.
- Step 5: same key + different hash is a client bug, answered 422 IdempotencyKeyReused, never
  guessed at.
- Step 6: retries only on a timeout, a refused connection or a 503; never on 400/409/422.
  Backoff 100 ms doubling to 3200 ms, full jitter, deadline measured on a monotonic clock.
- The pool has one connection and the transaction holds it, so on one instance a second attempt
  with the same key waits for the first one's COMMIT (seen live: two simultaneous curls with
  `k-same-moment` both got `201 R103`, the second after 0.92 s). Across instances the primary key
  makes the second INSERT wait for the first transaction instead.

# P12 design notes

- Step 1: the replica streams from the primary (`streaming | async`), says
  `pg_is_in_recovery = t`, and refuses `INSERT INTO rooms` with "cannot execute INSERT in a
  read-only transaction".
- Step 3: the refresh said 404 while the booking existed because the read went to the replica,
  and the replica (replay paused) had not applied R101 yet — it answered truthfully about the rows
  it had. Nothing was broken; it was behind (`bytes_behind` 9 024 on the primary). The test
  `a guest sees her own booking while the replica is behind` failed with
  `Expected: <200> Actual: <404>` before the router existed.
- Step 4: after a 201 or 204 the answer sets `hotel-wrote-at`; for 5 s her reads go to the
  primary. The window is ~25× the worst burst lag I measured (199 ms) and about 1 000× the slowest single booking (4.9 ms).
- Live, with replay paused: a search miss without the cookie read the replica and cached
  "R8 free" although R102 had just booked R8 — the 30-second stale-cache consequence in ADR-006,
  seen for real. The primary's constraint still refuses anybody who acts on it.
- Nothing inside a booking or a cancel asks the router: the pre-check, the key and the INSERT all
  run in the P11 transaction on the primary.
