# The interleaving that double-books R7

## What happened (P09 Step 1)

`dart run tool/race_http.dart` with the app started with `HOTEL_SLOW_STEP=1` sends two POSTs for
R7 12–14 Nov, Maya first and Omar 500 ms later. Before P09's repair both were accepted
(201 R101 and 201 R102) and the room had two Confirmed reservations for the same nights.
This folder already has the repair in db/init.sql, so that broken run cannot be repeated here; the
repaired runs are at the bottom.

## The interleaving, statement by statement

| # | Maya's request | Omar's request | What the database holds |
|---|---|---|---|
| 1 | `SELECT count(*) … R7, Confirmed, overlaps 12–14` → 0 | | nothing for R7 |
| 2 | (waits HOTEL_SLOW_STEP) | `SELECT count(*) …` → 0 | nothing for R7 |
| 3 | `SELECT nextval('reservation_ids')` → 101 | (waits) | nothing for R7 |
| 4 | `INSERT R101 … Confirmed` (autocommit) | | R101 |
| 5 | | `SELECT nextval(…)` → 102 | R101 |
| 6 | | `INSERT R102 … Confirmed` (autocommit) | R101, R102 — double booked |

The gap between the check (rows 1–2) and the save (rows 4–6) is the bug. Each check was true
when it ran; it stopped being true before the other request saved.

## Which anomaly this is

Write skew: both requests read the same condition ("no Confirmed overlap") and each wrote a
different row that makes the other's reading false. Repeatable Read does not stop it, because no
row either request read was ever changed; Serializable would (one of them fails to serialise).

## The invariant this breaks

A room never has two Confirmed reservations covering the same night.

## Why locking the reservation rows cannot fix it

At check time there is no row to lock — the conflicting reservation does not exist yet — so
`SELECT … FOR UPDATE` on reservations locks nothing. P09 Step 5 locked a guard row per room instead.

## The four repairs, and what each one cost

| Repair | Did it stop it? | What it cost |
|---|---|---|
| In-process lock (the list store's check) | With one instance, yes (`--race`: "Only one guest has R7."). With two instances, no: each process has its own. | Almost nothing; but it knows nothing about a second copy of the app. |
| `SELECT … FOR UPDATE` on a guard row | Yes | The second booking waits for the first transaction to end. (The waiting time was measured in two psql terminals in P09; not re-measured in this folder.) |
| Optimistic version check on the guard row | Yes | Nobody waits; the loser gets `UPDATE 0` and has to redo its work. (Not re-measured in this folder.) |
| Exclusion constraint `reservations_no_overlap` | Yes, for every writer, including psql | One table, a violation to map to 409, and it would not switch on while the broken R101/R102 pair was in the table (one had to be cancelled first). |

A rule that several processes must obey has to live in what they share: the database.

## What it took to turn the constraint on

`ALTER TABLE … ADD CONSTRAINT reservations_no_overlap` fails with `could not create exclusion
constraint` while the double booking from Step 1 is still there; R102 was cancelled first (a
Cancelled row does not block the constraint), then the constraint was added. db/init.sql now
creates it with the table.

## What I kept

The constraint, with the pre-check kept in front of it for a readable 409. Runs with the P11 code (folder
P11-request-failure-safe-retry, 2026-12-13; P12 does not change the booking path):

```text
$ dart run bin/main.dart --race
Maya and Omar both book R7 for 12-14 Nov at the same moment...
Maya: Accepted R101
Omar: Unavailable
Confirmed reservations for R7 on 12-14 Nov: 1
Only one guest has R7.

$ dart run tool/race_http.dart          (app started with HOTEL_SLOW_STEP=1)
Two bookings for R7, 2026-11-12 to 2026-11-14, sent at the same moment.

Maya -> 201 Created   {"id":"R104","status":"Confirmed","notificationFailed":false}
Omar -> 409 Conflict  {"title":"Unavailable","status":409,"detail":"The room is booked for at least one night of this stay."}

Confirmed reservations for R7 on 12-14 Nov: 1
CORRECT: one booking was accepted and one was refused.

-- psql, bypassing the app entirely
INSERT INTO reservations (id, guest_name, guest_email, room, check_in, check_out, status)
VALUES ('R999', 'Direct Insert', 'direct@example.com', 'R7', '2026-11-13', '2026-11-15', 'Confirmed');
ERROR:  conflicting key value violates exclusion constraint "reservations_no_overlap"
DETAIL:  Key (room, daterange(check_in, check_out, '[)'::text))=(R7, [2026-11-13,2026-11-15)) conflicts with existing key (room, daterange(check_in, check_out, '[)'::text))=(R7, [2026-11-12,2026-11-14)).
```

(R104, not R101, in the HTTP race: the run came after other bookings on the same database, and a
sequence never hands a number out twice.)
