# ADR-006: reads that may be a moment old go to a replica

## Status
Accepted (P12), 2026-12-13

## Context
The hotel app sent every read and every write to one PostgreSQL. Reads far outnumber writes:
every booking is preceded by searches, and every booking page is refreshed. A second PostgreSQL
that copies the first (a streaming replica, `docker-compose.yml` service `replica`) can take the
reads — but it copies a moment later.

Measured on my laptop (docs/replica-lag.md): a single-row write reached the replica in about
1–5 ms (median 1.6 ms, slowest 4.9 ms); after a burst of 200 000 rows the replica had the last row
61–199 ms after COMMIT, with up to 30 MB still unapplied straight after the burst. A guest who
books and refreshes inside that moment is told her booking does not exist — reproduced with
replay paused: `POST maya-r7.json` → 201 R101, then `GET /reservations/R101` → 404,
`Hotel-Read-From: replica`.

## Decision
Writes, and every read inside a write, go to the primary: the pre-check, the idempotency key
(P11) and the INSERT all run in the booking's transaction there. The same for a cancel.

Reads that may be a moment old go to the replica:
  - GET /rooms/availability, on a cache miss (a hit is answered by Redis, as since P08)
  - GET /reservations/{id}, the guest's booking page (new in P12)

Except for a guest who has just written. A booking (201) or a cancel (204) sets the cookie
`hotel-wrote-at` (the write's time, `Max-Age=5`); while it is younger than 5 seconds, that
client's reads go to the primary (`ReadYourWrites` in lib/api_reads.dart, window from
`HOTEL_READ_YOUR_WRITES_SECONDS`). 5 s is about 25 times the worst burst lag measured (199 ms)
and about 1 000 times the slowest single booking.

If the replica is stopped, restarting or refusing connections, the read is asked again on the
primary (`reads` in bin/main.dart). Every database read answers with `Hotel-Read-From: primary`
or `replica`; a search answered by Redis has no such header.

The primary does not wait for the replica before it confirms a booking (asynchronous
replication; `sync_state = async`).

## Consequences
The replica takes every read except those of guests who wrote in the last five seconds. A guest
always sees her own booking and her own cancel on the device she made them from: with replay
paused, `GET /reservations/R102` with the cookie → 200 from the primary; without it → 404 from
the replica; six seconds later with the cookie jar → 404 from the replica again.

Someone else may see the hotel up to the replica's lag behind. A search that misses the cache
straight after a booking can read the replica before it has the booking, and put that answer in
the cache, where it stays for the cache's 30 seconds. We saw exactly this: with replay paused,
a search without the cookie answered "R8 free" from the replica just after R102 booked R8, and the
next search was a cache hit with the same stale answer. The guest who acts on it is refused with
409 by the primary's exclusion constraint, so the room is never sold twice — she is told late.
That cached answer reaches the guest who booked too: her search with the cookie still asks Redis
first. Her booking page is never cached, so it is always right.

The promise belongs to the device. Maya on her laptop has no cookie and reads the replica like
anybody else.

Five seconds is a guess about the future: a replica that falls further behind than that (a long
burst, a replica restarting) breaks the promise again.

A replica that takes the connection and then never answers — frozen, or behind a network that
drops packets silently — is not detected (the replica pool has only a 1 s connect timeout). Reads
sent to it wait; in this Dart app each instance has one primary connection, so waiting reads do
not hold it, but the guests reading wait. Limiting that wait is a timeout (L06.1); P12 does not
add one.

If the primary is lost, bookings the replica had not received yet are lost with it: the guest
was told they were made. A replica for reads does not protect bookings.

Stopping the replica stops nothing (Step 5, experiment 1): reads fall back to the primary and
bookings carry on (`201 in 0.030703 s`).

## Rejected
Every read on the primary: correct, and the replica does nothing.

Waiting for the replica before confirming (`synchronous_commit = remote_apply`): no read is ever
stale, and on one laptop it cost well under a millisecond per commit — but every booking waits for
a second machine, and while the replica is down no booking is confirmed at all. Step 5 showed it:
Ali's booking got no answer for 10 s (`000 in 10.002281 s`), the COMMIT waited in `SyncRep`, and
when the replica came back R105 was saved without Ali being told — P11's lost reply again, which
only his Idempotency-Key makes safe to retry.

Remembering the guest's last write position (the LSN) and using the replica only once it has
replayed that far: precise, and no window to guess. It needs a query to the replica on every read
and the position carried in the cookie; worth it when five seconds is too long or too short to be
safe.

Keeping the "who wrote recently" note in the app's memory instead of a cookie: invisible to a
second app instance, which docs/capacity.md and P09 already assume exists.
