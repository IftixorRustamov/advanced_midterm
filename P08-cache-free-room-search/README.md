# P08 · Cache the free-room search, measure it, find the stale-cache risk

Goal: start from P07, add GET /stats and a measurement tool, measure 1,000 searches, add a Redis cache
(cache-aside, key `availability:v{version}:{checkIn}:{checkOut}`, TTL 30 s), measure again, reproduce
the stale result, fix it with a version raised on every booking and cancel, and record ADR-002.
Booking always reads PostgreSQL.

## Requirements → where they are met

| Requirement (slides) | Where |
|---|---|
| GET /stats with searches, databaseQueries, cacheHits, cacheMisses | `hotel-booking/lib/api.dart` (`Stats`, route `/stats`) |
| Count every database question (decorator around the store) | `hotel-booking/lib/api.dart` (`CountingReservationStore`), wired in `hotel-booking/bin/main.dart` |
| Contract 1.1.0 with GET /stats and the Stats schema | `hotel-booking/docs/openapi.yaml` |
| Measurement tool: 1,000 searches, average, p95, total, /stats difference | `hotel-booking/tool/measure.dart` |
| Redis in docker-compose, no volume; `redis-cli ping` → PONG | `hotel-booking/docker-compose.yml` (service `cache`) |
| Cache-aside for the search only, TTL 30 s, versioned key | `hotel-booking/lib/api_cache.dart` (`AvailabilityCache`, `RedisKeyValueStore`), search route in `lib/api.dart` |
| Measure before and after (real numbers) | `hotel-booking/docs/cache-experiment.md` "Measurements" |
| Stale result: search, book R7, search (R7 still listed), Omar 409 | `hotel-booking/docs/cache-experiment.md` "Stale result" |
| Invalidation: INCR availability:version after a 201 / 204 | `hotel-booking/lib/api.dart` (POST and DELETE routes) |
| 2 new cache tests (17 green in total) | `hotel-booking/test/api_test.dart` (`InMemoryKeyValueStore`, last two tests) |
| Hot key and the next bottleneck | `hotel-booking/docs/cache-experiment.md` "Hot key and the next bottleneck" |
| ADR-002 | `hotel-booking/docs/adr-002-cache-availability.md` |
| design-notes P08 sections: Cache rule, After | `hotel-booking/docs/design-notes.md` |
| "To measure later" answered | `hotel-booking/docs/capacity.md` "Measured in P08" |

## How to run (from `hotel-booking/`)

Ports are in `hotel-booking/.env` (`HOTEL_DB_PORT=5438`, `HOTEL_REDIS_PORT=6388`, `HOTEL_HTTP_PORT=8008`);
docker compose, `bin/main.dart` and `tool/measure.dart` all read it. The slides use 5432, 6379 and 5080.

```bash
cd hotel-booking
dart pub get
docker compose up -d                       # project asda-p08: db (5438) and cache (6388)
docker compose exec cache redis-cli ping   # PONG
dart test                                  # 17 tests
dart run bin/main.dart --demo
dart run bin/main.dart --race
dart run bin/main.dart                     # terminal 1: the API on http://localhost:8008
# terminal 2:
docker compose exec cache redis-cli FLUSHALL
dart run tool/measure.dart                 # 12-14 Nov
dart run tool/measure.dart 2026-12-31 2027-01-02
docker compose exec cache redis-cli KEYS "availability:*"
curl -s http://localhost:8008/stats
docker compose down
```

Measurement switches:
- `dart run bin/main.dart --no-cache`: shows Step 1, the search always asks PostgreSQL (the "No cache" row).
- `dart run bin/main.dart --no-invalidation`: shows Step 5, the cache without the version raise (the stale result).

## Real sample output (13 December 2026)

```text
$ dart test
+17: All tests passed!
$ docker compose exec cache redis-cli ping
PONG

no cache   (dart run bin/main.dart --no-cache, then dart run tool/measure.dart)
1000 searches for 2026-11-12 to 2026-11-14
Average: 3.2 ms
p95: 5.6 ms
Total: 3.2 s
GET /stats difference: {"searches":1000,"databaseQueries":2000,"cacheHits":0,"cacheMisses":0}

with cache (dart run bin/main.dart, FLUSHALL, dart run tool/measure.dart)
1000 searches for 2026-11-12 to 2026-11-14
Average: 1.7 ms
p95: 2.7 ms
Total: 1.7 s
GET /stats difference: {"searches":1000,"databaseQueries":2,"cacheHits":999,"cacheMisses":1}

stale result (--no-invalidation): search R7,R8 -> Maya 201 R101 -> search R7,R8 (STALE) -> Omar 409 Unavailable
after invalidation:               search R7,R8 -> Maya 201 R101 -> search R8 only     -> Omar 409 Unavailable
```

The counts are the solid result (1,998 of 2,000 database queries removed). Warm, both modes take about
1.4–1.7 ms with two rooms, and single runs vary (one later cache run took 3.3 ms average): see
`hotel-booking/docs/cache-experiment.md` for all runs and why.

## Simulated or left out on purpose
- Ports differ from the slides (8008/5438/6388) so this folder can run next to other practice folders.
- Without a switch the app is the final P08 app; `--no-cache` and `--no-invalidation` are only for the
  measurements above.
- S6 (energy per 1,000 searches) is not measured: no power meter. Only the saved database queries are measured.
- No fallback when Redis is down. Tried: searches answer 500, and they keep failing after Redis comes back
  until the app is restarted, because the app keeps one Redis connection from start-up (noted in ADR-002).
- Email/SMS and payments stay simulated; the double-booking race is still there (P09).
- `diagrams.drawio` has the earlier pages plus "API - cancel" and "Cache - search" (the slide walk-throughs).
