# The interleaving that double-books R7

> From P09, unchanged. The measurements below were made in the P09 folder
> (`../../P09-protect-the-last-seat/hotel-booking`, PostgreSQL on 5439, the app on 8009 and a second
> instance on 8010). `HOTEL_REPAIR`, `tool/compare_repairs.dart`, `tool/two_sessions.dart`,
> `db/repairs.sql` and `integration_test/` live only in that folder. This P10 copy keeps the slides'
> end state of P09: the exclusion constraint `reservations_no_overlap`, with 23P01 mapped to 409.
> Re-checked here on 2026-12-13 against this folder's app on 8010 with `HOTEL_SLOW_STEP=1 dart run tool/race_http.dart`:
> Maya 201 Created, Omar 409 Conflict, "Confirmed reservations for R7 on 12-14 Nov: 1".


## What I ran

`tool/race_http.dart` sends two `POST /reservations` for room R7, 2026-11-12 to 2026-11-14, at the
same moment: one for Maya, one for Omar 500 ms later. The app was started with
`HOTEL_SLOW_STEP=1 HOTEL_REPAIR=none HOTEL_TRACE=1` and the exclusion constraint switched off,
which is the P08 state of the app (run on 2026-12-13, after `TRUNCATE reservations` and
`setval('reservation_ids', 101, false)` so the ids match the slides):

```
Two bookings for R7, 2026-11-12 to 2026-11-14, sent at the same moment.

Maya -> 201 Created   {"id":"R101","status":"Confirmed","notificationFailed":false}
Omar -> 201 Created   {"id":"R102","status":"Confirmed","notificationFailed":false}

Confirmed reservations for R7 on 12-14 Nov: 2
DOUBLE BOOKED: the room has two confirmed reservations for the same nights.
```

```
docker compose exec db psql -U hotel -d hotel
SELECT id, room, check_in, check_out, status FROM reservations
WHERE room = 'R7' AND status = 'Confirmed' ORDER BY id;
  id  | room |  check_in  | check_out  |  status
------+------+------------+------------+-----------
 R101 | R7   | 2026-11-12 | 2026-11-14 | Confirmed
 R102 | R7   | 2026-11-12 | 2026-11-14 | Confirmed
(2 rows)
```

## The interleaving, statement by statement

`HOTEL_TRACE=1` printed every statement the store sent, with the time (request 1 is Maya's,
request 2 is Omar's):

```
11:40:00.655  request 1  [28672 none]  Is R7 already taken? SELECT count(*) -> 0
11:40:01.133  request 2  [28672 none]  Is R7 already taken? SELECT count(*) -> 0
11:40:01.672  request 1  [28672 none]  SELECT nextval('reservation_ids') -> 101
11:40:01.681  request 1  [28672 none]  INSERT R101 (autocommit: visible to everyone now)
11:40:02.139  request 2  [28672 none]  SELECT nextval('reservation_ids') -> 102
11:40:02.143  request 2  [28672 none]  INSERT R102 (autocommit: visible to everyone now)
```

| # | Maya's request | Omar's request | What the database holds |
|---|---|---|---|
| 1 | `POST /reservations` arrives (11:40:00.65) | | no confirmed reservation for R7 |
| 2 | `SELECT count(*)` -> 0 | | unchanged |
| 3 | (in the slow step) | `POST /reservations` arrives, 500 ms later | unchanged |
| 4 | (in the slow step) | `SELECT count(*)` -> 0 (11:40:01.13) | unchanged: Maya has inserted nothing yet |
| 5 | `nextval` -> 101, `INSERT R101` (11:40:01.68) | | R101 exists and, in Dart, is already committed |
| 6 | 201 Created | (still in the slow step: it never looks again) | R101 is visible to everyone |
| 7 | | `nextval` -> 102, `INSERT R102` (11:40:02.14) | nothing refuses it |
| 8 | | 201 Created | R101 and R102 are both Confirmed for the same nights |

A difference from the slides' table, which is the Java one: the Dart PostgreSQL store sends each
statement on its own (autocommit), so there is no `BEGIN ... COMMIT` around a request and R101 is
visible from row 5 on. It makes no difference: Omar's check ran at row 4, before R101 existed, and
nothing checks again. Both requests read "no clash", and both were telling the truth when they
read it. The gap between the check (row 2/4) and the save (row 5/7) is the whole bug: the check
and the save are two separate statements, and another request fits between them.

## Which anomaly this is

Write skew. Each request reads a set of rows (the confirmed reservations that overlap the stay),
finds it empty, and then **inserts a different row**. There is no lost update, because neither
request overwrites the other's row. Raising the isolation level to Repeatable Read does not stop
it: Repeatable Read guarantees that a row you read does not change under you, and no row that
either request read changed. Serializable does stop it, by detecting the dangerous read-write
pattern and aborting one transaction with a serialization failure — measured below.

## The invariant this breaks

> A room never has two Confirmed reservations covering the same night.

## Why locking the reservation rows cannot fix it

The obvious repair is `SELECT ... FOR UPDATE` on the overlapping reservations. It does nothing
here, because at row 2 **there are no overlapping reservations to lock**. `FOR UPDATE` locks the
rows a query returns, and that query returns none. You cannot lock a row that does not exist yet.
That is why Step 5 locks a guard row instead.

## Step 3 · the in-process lock (the list store)

```
dart run bin/main.dart --race
Maya and Omar both book R7 for 12-14 Nov at the same moment...
Maya: Accepted R101
Omar: Unavailable
Confirmed reservations for R7 on 12-14 Nov: 1
Only one guest has R7.
```

## Step 4 · a second instance

Two instances, 8009 and 8010, against the same PostgreSQL, `HOTEL_REPAIR=none`:

```
Two bookings for R7, 2026-11-12 to 2026-11-14, sent at the same moment.
Maya -> http://localhost:8009   Omar -> http://localhost:8010

Maya -> 201 Created   {"id":"R101","status":"Confirmed","notificationFailed":false}
Omar -> 201 Created   {"id":"R102","status":"Confirmed","notificationFailed":false}

Confirmed reservations for R7 on 12-14 Nov: 2
DOUBLE BOOKED: the room has two confirmed reservations for the same nights.
```

The same race with `HOTEL_REPAIR=in-process-lock` (a lock per room inside each process): one
instance gives 201/409 and one Confirmed row; two instances give 201/201 and two rows
(`tool/compare_repairs.dart`, below). A rule that several processes must obey has to live in the
thing they share: the database.

## Step 5 · SELECT … FOR UPDATE on a guard row (measured)

`dart run tool/two_sessions.dart for-update` runs the slides' terminal A and terminal B as two real
PostgreSQL sessions; Maya keeps her transaction open for one second:

```
 0.00s  Maya   BEGIN
 0.01s  Maya   SELECT ... FOR UPDATE returned, so Maya holds the lock on R7
 0.01s  Maya   overlap check sees 0
 0.10s  Omar   BEGIN
 0.10s  Omar   SELECT ... FOR UPDATE  ... waiting ...
 1.02s  Maya   INSERT R101
 1.02s  Maya   COMMIT, which releases the lock
 1.02s  Omar   ... the wait ends, Omar now holds the lock
 1.02s  Omar   overlap check sees 1
 1.02s  Omar   refuses: Unavailable

Omar waited 0.92 seconds for a room he was never going to get.

Confirmed reservations for R7: 1
```

## Step 6 · optimistic version checking (measured)

`dart run tool/two_sessions.dart optimistic`:

```
 0.00s  Maya   BEGIN
 0.01s  Maya   reads version = 0   (a plain SELECT: no lock, no wait)
 0.01s  Maya   overlap check sees 0
 0.10s  Omar   BEGIN
 0.11s  Omar   reads version = 0   (the same 0; Omar did not wait either)
 0.11s  Omar   overlap check sees 0
 0.11s  Omar   UPDATE ... WHERE version = 0 matched 1 row, so Omar owns the claim
 0.12s  Omar   INSERT R102
 0.12s  Omar   COMMIT
 1.03s  Maya   UPDATE ... WHERE version = 0 matched 0 rows, so somebody else booked first
 1.03s  Maya   ROLLBACK, then try again
 1.03s  Maya   BEGIN
 1.04s  Maya   reads version = 1   (a plain SELECT: no lock, no wait)
 1.05s  Maya   overlap check sees 1
 1.05s  Maya   refuses: Unavailable

Nobody waited for a lock. The request that lost did its work 2 times.

Confirmed reservations for R7: 1
```

## Every repair in the real app, raced over HTTP

Each repair is selectable in the running app with `HOTEL_REPAIR`, so that every repair is tested
in the app and not only in psql. `dart run tool/compare_repairs.dart
--pairs 100` prepared the database for each repair on its own (constraint off, except for
`constraint`), started two instances with `HOTEL_SLOW_STEP=1`, ran the race to one instance and to
two instances, then restarted both without the slow step and sent S2's 100 pairs — 200 bookings,
each pair two identical bookings for its own night of R7, one to each instance, all at once.
Real output, 2026-12-13:

| HOTEL_REPAIR | one instance (8009) | two instances (8009 + 8010) | 100 pairs, two instances | measured cost (from HOTEL_TRACE) | result |
|---|---|---|---|---|---|
| none | 201/201 -> 2 | 201/201 -> 2 | 194 x 201, 6 x 409, 94 double-booked night(s), 0.38 s | nothing: and nothing stops it | as expected |
| in-process-lock | 201/409 -> 1 | 201/201 -> 2 | 111 x 201, 89 x 409, 11 double-booked night(s), 0.23 s | Omar waited for the lock, longest: 504 ms | as expected |
| for-update | 201/409 -> 1 | 201/409 -> 1 | 100 x 201, 100 x 409, 0 double-booked night(s), 0.92 s | Omar waited for the lock, longest: 510 ms | as expected |
| optimistic | 201/409 -> 1 | 201/409 -> 1 | 77 x 201, 67 x 409, 56 x 500, 0 double-booked night(s), 5.27 s; 500s: optimistic gave up after 3 attempts (56) | no lock waited for; 2 rollback + redo in the 2 races | as expected |
| serializable | 201/409 -> 1 | 201/409 -> 1 | 34 x 201, 29 x 409, 137 x 500, 0 double-booked night(s), 0.76 s; 500s: still 40001 after 3 attempts | 2 x 40001 rolled back and retried in the 2 races | as expected |
| constraint | 201/409 -> 1 | 201/409 -> 1 | 100 x 201, 100 x 409, 0 double-booked night(s), 0.28 s | 2 INSERT(s) refused with 23P01 -> 409 in the 2 races | as expected |

"-> n" is the number of Confirmed rows for R7 12–14 Nov in PostgreSQL afterwards. The same
repairs are also checked by `dart test integration_test` (8 tests, all green).

What the 100-pair column adds, and the slides do not show:
- `optimistic` and `serializable` never double-booked, but under 100 simultaneous pairs they
  turned a busy moment into errors: 56 and 137 of 200 bookings answered 500 after 3 attempts. The
  optimistic guard row is one per **room**, so bookings of R7 for different nights all fight for
  the same version. SERIALIZABLE with no index on `reservations` takes a predicate lock on the
  whole table, so unrelated bookings conflict too. A retry loop needs a limit, and the limit is
  what the guest then sees.
- `for-update` gave every pair its correct answer, but every booking of R7 queued behind the one
  in front: 0.92 s for the burst against 0.28 s for the constraint.
- `in-process-lock` with two instances still double-booked 11 of 100 nights.

## The four repairs, and what each one cost

| Repair | Did it stop the double booking? | What it cost, measured |
|---|---|---|
| In-process lock | With one instance, yes. With two, no. | Inside one process Omar waited 504 ms for the lock. Across two instances it is worth nothing: 201/201 in the race, 11 of 100 nights double-booked in the burst. |
| `SELECT ... FOR UPDATE` on a guard row | Yes | Omar waited **0.92 seconds** at his `FOR UPDATE` (two psql-like sessions; 510 ms over HTTP, where he arrived 0.5 s later) for a room he was never going to get. Every booking for a room queues behind the one in front: the 100-pair burst took 0.92 s against 0.28 s with the constraint. |
| Optimistic version checking | Yes | **Nobody waited.** Both sessions read `version = 0` without a lock; the loser's `UPDATE ... WHERE version = 0` matched 0 rows, so it rolled back and did its work a second time. Cheap when clashes are rare; under 100 simultaneous pairs on one room 56 of 200 bookings gave up after 3 attempts. |
| Exclusion constraint | Yes | Only covers a rule that fits inside one table; the error arrives as 23P01, which the store must turn into a readable 409; and it could not be switched on until the rows that already broke it were cleaned up (below). Fastest of all in the burst (0.28 s). |
| (SERIALIZABLE, ADR-003's fourth alternative) | Yes | 40001 on the loser, retried, then 409. Under the burst 137 of 200 bookings still failed after 3 attempts: every transaction must expect to be retried. |

The two middle repairs are the pessimistic and the optimistic answer to the same question, and
the timings say exactly how they differ: one makes the loser **wait**, the other makes the loser
**redo**. Neither is wrong. Which one is better depends on how often two guests really do reach
for the same room at the same moment.

Where does a rule have to live if several processes must obey it? In the thing they all share:
the database.

## What it took to turn the constraint on

The constraint could not simply be added. The race above had left two confirmed reservations for
R7, and PostgreSQL refuses to create a constraint that the existing rows already break:

```
ERROR:  could not create exclusion constraint "reservations_no_overlap"
DETAIL:  Key (room, daterange(check_in, check_out, '[)'::text))=(R7, [2026-11-12,2026-11-14)) conflicts with key (room, daterange(check_in, check_out, '[)'::text))=(R7, [2026-11-12,2026-11-14)).
```

So one of the two bookings had to be cancelled first:

```
UPDATE reservations SET status = 'Cancelled' WHERE id = 'R102';
UPDATE 1
ALTER TABLE reservations ADD CONSTRAINT reservations_no_overlap EXCLUDE USING gist (...) WHERE (status = 'Confirmed');
ALTER TABLE
```

That is what adding a constraint to a real database is always like: the rule has been broken for
as long as it went unenforced, and the broken rows are still there. In a real hotel somebody would
have to telephone one of the two guests.

A direct INSERT, past every pre-check, is refused too:

```
INSERT INTO reservations (id, guest_name, guest_email, room, check_in, check_out, status)
VALUES ('R999', 'Direct Insert', 'direct@example.com', 'R7', '2026-11-13', '2026-11-15', 'Confirmed');
ERROR:  conflicting key value violates exclusion constraint "reservations_no_overlap"
DETAIL:  Key (room, daterange(check_in, check_out, '[)'::text))=(R7, [2026-11-13,2026-11-15)) conflicts with existing key (room, daterange(check_in, check_out, '[)'::text))=(R7, [2026-11-12,2026-11-14)).
```

And the race, repaired, against two instances:

```
Two bookings for R7, 2026-11-12 to 2026-11-14, sent at the same moment.
Maya -> http://localhost:8009   Omar -> http://localhost:8010

Maya -> 201 Created   {"id":"R101","status":"Confirmed","notificationFailed":false}
Omar -> 409 Conflict  {"title":"Unavailable","status":409,"detail":"The room is booked for at least one night of this stay."}

Confirmed reservations for R7 on 12-14 Nov: 1
CORRECT: one booking was accepted and one was refused.
```

```
11:45:29.688  request 3  [31328 constraint]  Is R7 already taken? SELECT count(*) -> 0
11:45:30.227  request 1  [31476 constraint]  Is R7 already taken? SELECT count(*) -> 0
11:45:30.695  request 3  [31328 constraint]  SELECT nextval('reservation_ids') -> 101
11:45:30.698  request 3  [31328 constraint]  INSERT R101 (autocommit: visible to everyone now)
11:45:31.239  request 1  [31476 constraint]  SELECT nextval('reservation_ids') -> 102
11:45:31.253  request 1  [31476 constraint]  INSERT R102 refused: 23P01 on reservations_no_overlap
```

Both pre-checks still answer 0, exactly as before; the table itself refuses R102.

## What I kept

The exclusion constraint, with the pre-check left in front of it. The constraint is the only one of
the four that no code path can forget: a new endpoint, a background job, a migration script or
somebody typing `INSERT` into `psql` all hit it. The pre-check stays so that the ordinary case still
answers a clean `409 Unavailable` with a readable message, instead of the app having to explain a
database error to a guest.
