# ADR-002: Cache the free-room search in Redis

Status: Accepted, 13 December 2026

## Context
Every search asks PostgreSQL once per room: 2,000 queries for 1,000 searches with
two rooms (measured, docs/cache-experiment.md), and 133 a second at the estimated peak
with 40 rooms (docs/capacity.md). A search answer changes only when someone books or
cancels. The booking rule (S2) must never depend on an old copy.

## Decision
Cache-aside in Redis for GET /rooms/availability only. The key is
availability:v{version}:{checkIn}:{checkOut}, the value is the free room numbers in
text order ("R7,R8"), the TTL is 30 seconds. A successful booking (201) or cancel (204)
raises availability:version, after the unit of work has saved the change in PostgreSQL.
POST and DELETE never read the cache: PostgreSQL is the source of truth.

## Alternatives considered
- No cache: always fresh and simplest, but every search costs one query per room.
- TTL only: simple, but a search can show a booked room for up to 30 seconds
  (we saw it: R7 still listed after Maya's 201, docs/cache-experiment.md "Stale result").
- Invalidation only: fresh after every change, but one missed invalidation keeps
  a wrong copy until Redis restarts.

## Consequences
+ 1,000 searches for the same stay cost 2 database queries instead of 2,000
  (measured: 999 hits, 1 miss).
+ If an invalidation is ever missed, the copy is wrong for at most 30 seconds
  (measured: the stale copy expired after 30 s and the next search was right).
- With two rooms on one laptop the search is not measurably faster (about 1.4–1.7 ms warm,
  both ways): a hit costs two Redis round trips. The gain is in database load, and it grows
  with the number of rooms.
- Every booking empties every cached search: in a busy sale the hit rate falls.
- Redis is one more program to run. While it is down, searches get no answer (tried: 500),
  and a booking or cancel is saved but answers with an error, because the version
  cannot be raised. There is no fallback to PostgreSQL yet, and the app does not reconnect
  to Redis by itself: after Redis came back, searches kept failing until the app restarted.
- Two misses at the same moment both ask PostgreSQL.

## Revisit when
Bookings, not searches, limit the app (P09), or the hit rate measured under
load (P23) is much lower than in docs/cache-experiment.md.
