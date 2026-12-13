# Cache experiment: the free-room search

PostgreSQL is the source of truth. Redis keeps copies of search answers for 30 seconds.

All numbers and answers below are pasted from real runs on 13 December 2026: macOS (Apple Silicon),
Dart 3.13.5 (`dart run`, JIT), postgres:18 and redis:8 in Docker. The app listens on port 8008
(PostgreSQL 5438, Redis 6388; see `.env`); the course slides use 5080, 5432 and 6379.

## Measurements

1,000 searches for 12–14 Nov, one after another, with the measurement tool (`dart run tool/measure.dart`).
Times from one laptop; yours will differ.

| Run | Searches | Database queries | Cache hits | Average | p95 |
|---|---|---|---|---|---|
| No cache | 1,000 | 2,000 | 0 | 3.2 ms | 5.6 ms |
| Cache-aside, TTL 30 s | 1,000 | 2 | 999 | 1.7 ms | 2.7 ms |

S1 asks for p95 ≤ 1 second: both runs meet it here by far, with two rooms and one user.
The cache removes 1,998 of 2,000 database queries. With 40 rooms it would remove 39,960 of 40,000.

How the "No cache" row was made: `dart run bin/main.dart --no-cache` runs the final code with the cache
switched off, which is exactly the Step 1 search (stats counted, PostgreSQL asked every time). The cache row
is `dart run bin/main.dart`, then `docker compose exec cache redis-cli FLUSHALL`, then the tool.
Both rows are the first run after starting the app.

### All runs (the table above uses run 1 of each)

| Run | Mode | GET /stats difference | Average | p95 | Total |
|---|---|---|---|---|---|
| 1 | No cache (first run after start) | `{"searches":1000,"databaseQueries":2000,"cacheHits":0,"cacheMisses":0}` | 3.2 ms | 5.6 ms | 3.2 s |
| 2 | No cache | `{"searches":1000,"databaseQueries":2000,"cacheHits":0,"cacheMisses":0}` | 1.7 ms | 2.4 ms | 1.7 s |
| 3 | No cache | `{"searches":1000,"databaseQueries":2000,"cacheHits":0,"cacheMisses":0}` | 1.6 ms | 2.3 ms | 1.6 s |
| 1 | Cache, after FLUSHALL (first run after start) | `{"searches":1000,"databaseQueries":2,"cacheHits":999,"cacheMisses":1}` | 1.7 ms | 2.7 ms | 1.7 s |
| 2 | Cache, after FLUSHALL | `{"searches":1000,"databaseQueries":2,"cacheHits":999,"cacheMisses":1}` | 1.7 ms | 3.6 ms | 1.7 s |
| 3 | Cache, after FLUSHALL | `{"searches":1000,"databaseQueries":2,"cacheHits":999,"cacheMisses":1}` | 1.4 ms | 2.3 ms | 1.4 s |
| 4 | Cache, after FLUSHALL (final verification, first run after a restart, later the same day) | `{"searches":1000,"databaseQueries":2,"cacheHits":999,"cacheMisses":1}` | 3.3 ms | 7.5 ms | 3.3 s |

What the numbers say, honestly:
- The counts are exact and repeatable: 2,000 database queries without the cache, 2 with it, every run.
- Times vary between runs on the same laptop (cache run 4 took twice as long as run 1, with the same
  counts), so a single run's milliseconds prove little; the counts are the result.
- The times are not a clear win on this laptop. Run 1 without the cache is slow mostly because the Dart VM
  is still warming up (runs 2 and 3 of the same app are about 1.6–1.7 ms). Once warm, both modes take
  about 1.4–1.7 ms. With two rooms a miss asks PostgreSQL twice, and a hit asks Redis twice
  (GET availability:version, then GET the key), so both cost two local round trips.
- The cache pays off as the hotel grows: a miss costs one query per room (40 with 40 rooms), a hit stays at
  two Redis commands. At the estimated peak that is 133 PostgreSQL queries a second removed (docs/capacity.md).
- S6 (energy per 1,000 searches) was not measured: there is no power meter in this setup. 1,998 fewer
  database queries per 1,000 searches is the work saved; turning it into watt-hours is P24.

Terminal 2, cache run 1 (exact output):

```text
$ docker compose exec cache redis-cli FLUSHALL
OK
$ dart run tool/measure.dart
1000 searches for 2026-11-12 to 2026-11-14
Average: 1.7 ms
p95: 2.7 ms
Total: 1.7 s
GET /stats difference: {"searches":1000,"databaseQueries":2,"cacheHits":999,"cacheMisses":1}
$ docker compose exec cache redis-cli KEYS "availability:*"
availability:v0:2026-11-12:2026-11-14
```

## Stale result (Step 5, before invalidation)

Reproduce: stop the app, `docker compose down -v`, `docker compose up -d`, then
`dart run bin/main.dart --no-invalidation` (the cache of Step 3, without Step 6's version raise), and send
the four requests within 30 seconds (they took about 1 second here).

1. Empty cache. Search 12–14 Nov: R7 and R8 (a miss: the answer is cached for 30 s).
2. Maya books R7 for 12–14 Nov: 201 R101.
3. Search again within 30 s: R7 and R8. STALE: R7 is booked.
4. Omar asks for R7 for 13–15 Nov: 409 Unavailable. Booking reads PostgreSQL,
   not the cache, so the booking rule still holds.

The real answers:

```text
GET /rooms/availability?checkIn=2026-11-12&checkOut=2026-11-14
200 {"checkIn":"2026-11-12","checkOut":"2026-11-14","rooms":[{"number":"R7","type":"Standard"},{"number":"R8","type":"Deluxe"}],"next":null}

POST /reservations   docs/requests/maya-r7.json
201 {"id":"R101","status":"Confirmed","notificationFailed":false}

GET /rooms/availability?checkIn=2026-11-12&checkOut=2026-11-14
200 {"checkIn":"2026-11-12","checkOut":"2026-11-14","rooms":[{"number":"R7","type":"Standard"},{"number":"R8","type":"Deluxe"}],"next":null}   <- STALE

POST /reservations   docs/requests/omar-r7.json
409 {"title":"Unavailable","status":409,"detail":"The room is booked for at least one night of this stay."}

GET /stats
{"searches":2,"databaseQueries":6,"cacheHits":1,"cacheMisses":1}

redis-cli KEYS "availability:*"      -> availability:v0:2026-11-12:2026-11-14
redis-cli GET availability:v0:2026-11-12:2026-11-14   -> R7,R8
```

databaseQueries 6 = 2 (the first search's miss) + 3 (Maya: overlap, count, insert) + 1 (Omar: overlap).
The third search cost nothing in PostgreSQL: it was a hit, and the hit was wrong.

The TTL bounds the damage: the copy disappeared after 30 seconds (11:41:46 → 11:42:17) and the next
search was a miss with the right answer:

```text
redis-cli KEYS "availability:*"      -> (empty)
GET /rooms/availability?checkIn=2026-11-12&checkOut=2026-11-14
200 {"checkIn":"2026-11-12","checkOut":"2026-11-14","rooms":[{"number":"R8","type":"Deluxe"}],"next":null}
GET /stats -> {"searches":3,"databaseQueries":8,"cacheHits":1,"cacheMisses":2}
```

## After invalidation (Step 6)

`docker compose down -v`, `docker compose up -d`, `dart run bin/main.dart` (the normal app), the same four
requests:

```text
GET /rooms/availability?checkIn=2026-11-12&checkOut=2026-11-14
200 {"checkIn":"2026-11-12","checkOut":"2026-11-14","rooms":[{"number":"R7","type":"Standard"},{"number":"R8","type":"Deluxe"}],"next":null}

POST /reservations   docs/requests/maya-r7.json
201 {"id":"R101","status":"Confirmed","notificationFailed":false}
    redis-cli GET availability:version -> 1

GET /rooms/availability?checkIn=2026-11-12&checkOut=2026-11-14
200 {"checkIn":"2026-11-12","checkOut":"2026-11-14","rooms":[{"number":"R8","type":"Deluxe"}],"next":null}   <- fresh

POST /reservations   docs/requests/omar-r7.json
409 {"title":"Unavailable","status":409,"detail":"The room is booked for at least one night of this stay."}

GET /stats -> {"searches":2,"databaseQueries":8,"cacheHits":0,"cacheMisses":2}
redis-cli KEYS "availability:*" -> availability:version, availability:v0:2026-11-12:2026-11-14,
                                   availability:v1:2026-11-12:2026-11-14
```

The booking raised availability:version from nothing (0) to 1, so the third search built the key
`availability:v1:…`, missed and asked PostgreSQL. The old v0 copy was never read again and expired by itself.
A cancel does the same: `DELETE /reservations/R101` → 204, version 2, and the next search shows R7 and R8 again.

Test check: with the invalidate line removed from POST, `dart test` failed
"a booking and a cancel make the next search fresh" (expected only R8, actual R7 and R8: `+5 -1: Some tests failed.`);
with the line back: `+17: All tests passed!`.

## Hot key and the next bottleneck (Step 7)

```text
$ dart run tool/measure.dart 2026-12-31 2027-01-02
1000 searches for 2026-12-31 to 2027-01-02
Average: 1.5 ms
p95: 2.5 ms
Total: 1.5 s
GET /stats difference: {"searches":1000,"databaseQueries":2,"cacheHits":999,"cacheMisses":1}
```

Then one New Year booking (`docs/requests/maya-r7-new-year.json`, R7 31 Dec–2 Jan → 201 R102) and one search
(→ only R8). `redis-cli KEYS "availability:*"` afterwards:

```text
availability:v3:2026-12-31:2027-01-02   TTL 30   <- the new copy, after the booking raised the version to 3
availability:v2:2026-12-31:2027-01-02   TTL 28   <- the old hot copy, never read again, expires by itself
availability:v2:2026-11-12:2026-11-14   TTL 27
availability:v1:2026-11-12:2026-11-14   TTL 19
availability:v0:2026-11-12:2026-11-14   TTL 19
availability:version                    TTL -1   <- the version number itself never expires
```

- New Year: everyone searches 31 Dec–2 Jan, so one key answers almost every search:
  availability:v{version}:2026-12-31:2027-01-02. Here it answered 999 of 1,000.
- Every booking raises the version, so in a busy sale each booking throws that copy away (and every other
  cached stay with it) and the next search asks PostgreSQL again. Many searches arriving right after a
  booking can all miss at the same moment and all ask PostgreSQL (no protection against that yet).
- Searches now cost Redis, not PostgreSQL. What is left for PostgreSQL is POST /reservations:
  3 questions per booking (overlap, count, insert; visible in the stale-result stats above), and they must
  be exact. Two bookings for R7 at the same moment can still both pass the check (`--race`).
  That is the next bottleneck: P09.

## What happens when Redis stops (tried, for ADR-002)

`docker compose stop cache` while the app was running: the search answered `500 Internal Server Error`
after 0.016 s (the app log: `Bad state: StreamSink is closed` in RedisKeyValueStore.get); GET /stats still
answered 200. After `docker compose start cache` the search still answered 500, because the app keeps its
one Redis connection from start-up and does not reconnect. Restarting the app fixed it (200 with R7 and R8).
