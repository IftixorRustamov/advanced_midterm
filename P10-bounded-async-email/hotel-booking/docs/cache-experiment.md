# Cache experiment: the free-room search

PostgreSQL is the source of truth. Redis keeps copies of search answers for 30 seconds.

(From P08, measured again in the P09 folder on 2026-12-13, Apple-silicon laptop,
PostgreSQL 18 and Redis 8 in Docker, the app on localhost:8009.)

Re-run in this P10 folder on 2026-12-13 (PostgreSQL 5440, Redis 6390, the app on 8010, cache on,
`dart run tool/measure.dart`):

```
1000 searches for 2026-11-12 to 2026-11-14
Average: 2.3 ms
p95: 5.1 ms
Total: 2.3 s
GET /stats difference: {"searches":1000,"databaseQueries":2,"cacheHits":999,"cacheMisses":1}
```

## Measurements

1,000 searches for 12–14 Nov, one after another, with `dart run tool/measure.dart`.
The "No cache" row was measured with a scratch copy of this app whose search skips Redis
(P08 Step 1 behaviour); the copy was deleted afterwards.

| Run | Searches | Database queries | Cache hits | Average | p95 |
|---|---|---|---|---|---|
| No cache | 1,000 | 2,000 | 0 | 3.0 ms | 4.3 ms |
| Cache-aside, TTL 30 s | 1,000 | 2 | 999 | 2.0 ms | 4.7 ms |

```text
1000 searches for 2026-11-12 to 2026-11-14          (no cache)
Average: 3.0 ms
p95: 4.3 ms
Total: 3.0 s
GET /stats difference: {"searches":1000,"databaseQueries":2000,"cacheHits":0,"cacheMisses":1000}

1000 searches for 2026-11-12 to 2026-11-14          (cache-aside, after FLUSHALL)
Average: 2.0 ms
p95: 4.7 ms
Total: 2.0 s
GET /stats difference: {"searches":1000,"databaseQueries":2,"cacheHits":999,"cacheMisses":1}
```

S1 asks for p95 ≤ 1 second: both runs meet it by far, with two rooms and one user. The cache
removes 1,998 of 2,000 database queries. The p95 did not improve on this laptop (4.3 ms → 4.7 ms;
the cached run was the first run after the app started, so it also paid for warming up); the
average did (3.0 → 2.0 ms). The query count is the robust result; the times are within noise.

## Stale result (Step 5, before invalidation)

Run with a scratch copy whose POST does not call `cache.invalidate()` (P08 Step 5 behaviour):

1. Empty cache. Search 12–14 Nov: R7 and R8 (a miss: the answer is cached for 30 s).
2. Maya books R7 for 12–14 Nov: 201 R101.
3. Search again within 30 s: R7 and R8. STALE: R7 is booked.
4. Omar asks for R7 for 13–15 Nov: 409 Unavailable. Booking reads PostgreSQL,
   not the cache, so the booking rule still holds.

```text
{"checkIn":"2026-11-12","checkOut":"2026-11-14","rooms":[{"number":"R7","type":"Standard"},{"number":"R8","type":"Deluxe"}],"next":null} 200
{"id":"R101","status":"Confirmed","notificationFailed":false} 201
{"checkIn":"2026-11-12","checkOut":"2026-11-14","rooms":[{"number":"R7","type":"Standard"},{"number":"R8","type":"Deluxe"}],"next":null} 200
{"title":"Unavailable","status":409,"detail":"The room is booked for at least one night of this stay."} 409
```

## After invalidation (Step 6)

The same four requests with this folder's code, where a 201 or 204 raises `availability:version`:

```text
{"checkIn":"2026-11-12","checkOut":"2026-11-14","rooms":[{"number":"R7","type":"Standard"},{"number":"R8","type":"Deluxe"}],"next":null} 200
{"id":"R101","status":"Confirmed","notificationFailed":false} 201
{"checkIn":"2026-11-12","checkOut":"2026-11-14","rooms":[{"number":"R8","type":"Deluxe"}],"next":null} 200
{"title":"Unavailable","status":409,"detail":"The room is booked for at least one night of this stay."} 409
```

The third answer is R8 only: the stale copy is never read again.

## Hot key and the next bottleneck (Step 7)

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

- New Year: everyone searches 31 Dec–2 Jan, so one key answers almost every search:
  availability:v{version}:2026-12-31:2027-01-02.
- Every booking raises the version, so in a busy sale each booking throws that copy
  away and the next search asks PostgreSQL again.
- Searches now cost Redis, not PostgreSQL. What is left for PostgreSQL is
  POST /reservations, and those questions must be exact. That is the next bottleneck: P09.
