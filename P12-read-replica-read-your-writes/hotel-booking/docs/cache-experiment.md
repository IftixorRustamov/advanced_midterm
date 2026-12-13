# Cache experiment: the free-room search

PostgreSQL is the source of truth. Redis keeps copies of search answers for 30 seconds.

## Measurements

1,000 searches for 12–14 Nov, one after another, with `dart run tool/measure.dart`.
Re-measured in this folder (P12 code, MacBook, PostgreSQL 18 primary + replica and Redis 8 in Docker), 2026-12-13.

| Run | Searches | Database queries | Cache hits | Average | p95 |
|---|---|---|---|---|---|
| No cache | 1,000 | 2,000 (two rooms × 1,000, one question per room) | 0 | not re-measured here | not re-measured here |
| Cache-aside, TTL 30 s (after `redis-cli FLUSHALL`) | 1,000 | 2 | 999 | 1.8 ms | 3.4 ms |

Real output of the cache-aside run:

```text
1000 searches for 2026-11-12 to 2026-11-14
Average: 1.8 ms
p95: 3.4 ms
Total: 1.8 s
GET /stats difference: {"searches":1000,"databaseQueries":2,"cacheHits":999,"cacheMisses":1}
```

Since P12 the one miss reads the replica (no cookie), not the primary.

The "no cache" row is the P08 Step 1 run; this folder's code always has the cache in front of
the search, so its times were not measured again here. Its query count is not a measurement but
arithmetic: FindFreeRooms asks one question per room.

S1 asks for p95 ≤ 1 second: the cached run meets it with a wide margin (3.4 ms).
The cache removes 1,998 of 2,000 database queries; with 40 rooms it would remove 39,960 of 40,000.

## Stale result (Step 5, before invalidation)

1. Empty cache. Search 12–14 Nov: R7 and R8 (a miss: the answer is cached for 30 s).
2. Maya books R7 for 12–14 Nov: 201 R101.
3. Search again within 30 s: R7 and R8. STALE: R7 is booked.
4. Omar asks for R7 for 13–15 Nov: 409 Unavailable. Booking reads PostgreSQL, not the cache,
   so the booking rule still holds.

(That was P08 before Step 6. This folder's code invalidates, so it cannot show the stale copy any
more; the run below is what it does now.)

## After invalidation (Step 6)

A 201 or a 204 raises `availability:version` after the unit of work has saved the change, so
the next search builds a new key, misses and asks PostgreSQL. In this folder (docs/api-check.md
run, 2026-12-13, P12 code): search → R7, R8; Maya books R7 → 201 R101; Omar R7 13–15 → 409; search again →
`{"rooms":[{"number":"R8","type":"Deluxe"}]}` — fresh, not stale.

## Hot key and the next bottleneck (Step 7)

Measured with the P11 code (folder P11-request-failure-safe-retry; the search path is the same
there apart from the replica):

```text
dart run tool/measure.dart 2026-12-31 2027-01-02
1000 searches for 2026-12-31 to 2027-01-02
Average: 1.4 ms
p95: 1.7 ms
Total: 1.4 s
GET /stats difference: {"searches":1000,"databaseQueries":2,"cacheHits":999,"cacheMisses":1}

docker compose exec cache redis-cli KEYS "availability:*"
availability:v0:2026-11-12:2026-11-14
availability:v0:2026-12-31:2027-01-02
```

One key, `availability:v{version}:2026-12-31:2027-01-02`, answers almost every New Year search: a
hot key. Every booking raises the version and throws that copy away, so the next search asks
PostgreSQL again. Searches now cost Redis, not PostgreSQL; what is left for PostgreSQL is mostly
POST /reservations — and two of those at the same moment could both pass the check, which is P09.
