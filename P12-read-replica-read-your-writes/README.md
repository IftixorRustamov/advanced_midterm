# P12 · Read replica and read-your-writes

A second PostgreSQL server follows the primary by streaming replication. This folder measures how
far behind it runs, moves the free-room search (on a cache miss) and a new booking page
`GET /reservations/{id}` to it, reproduces "the guest who cannot find her booking", and fixes it
with read-your-writes: after a booking or cancel, a cookie sends that guest's reads to the primary
for 5 seconds.

The project is `hotel-booking/`: the full P11 app (Dart, PostgreSQL 18, Redis 8) plus P12.

## Requirements → where they are met

| Requirement (slides) | Where |
|---|---|
| Step 1 · replica service (`pg_basebackup`, standby), primary `command` + pg_hba volume | `docker-compose.yml` |
| Step 1 · pg_hba line for replication; replication slot | `db/pg_hba.conf`; last line of `db/init.sql` |
| Step 1 · three checks (streaming/async, in recovery, read-only refusal) | run below; `docs/design-notes.md` |
| Step 2 · measure the lag quiet / under a burst; which number to trust | `docs/replica-lag.md` (psql script ×3, plus `tool/replica_lag.dart` timing to the last row) |
| Step 3 · `GET /reservations/{id}` via `findReservation`, 404 `NotFound` | `lib/api.dart`; `lib/reservations/src/booking.dart` `findReservation` |
| Step 3 · second connection pool to the replica (`HOTEL_REPLICA_PORT`), reads function with fallback to the primary, `Hotel-Read-From` | `bin/main.dart` (`replica`, `readOn`, `reads`, `cameFromPostgres`); `lib/api_reads.dart` (`ReadFrom`, `ReadAnswer`, `answered`) |
| Step 3 · search cache miss goes through the reads function | `lib/api.dart` GET /rooms/availability |
| Step 3 · test app with a replica that is behind; failing test; empty refresh live | `test/api_test.dart` `newAppWithStore(replicaIsBehind:, now:)`; red run below; curl run below |
| Step 4 · cookie after 201/204; router with injected clock, `HOTEL_READ_YOUR_WRITES_SECONDS` (default 5) | `lib/api_reads.dart` `ReadYourWrites.remember/choose`; `lib/api.dart`; `bin/main.dart` |
| Step 4 · tests: `a booking can be read back`, `a guest sees her own booking while the replica is behind`, `someone who has not written reads the replica`, `her reads go back to the replica when the window ends` → 30 green | `test/api_test.dart` |
| Step 4 · contract: getReservation, Hotel-Read-From, Set-Cookie on 201/204, version 1.4.0 | `docs/openapi.yaml` |
| Step 5 · stop the replica; then `remote_apply` and stop it again; two lines | `docs/replica-lag.md` → "When a machine stops" |
| Step 6 · ADR-006 (Context, Decision, Consequences, Rejected) | `docs/adr-006-read-replica.md` |
| Design notes lines | `docs/design-notes.md` → `# P12 design notes` |
| Request files maya-r8, nora-r7, nora-r8, ali-r7 | `docs/requests/` |
| Earlier deliverables carried along (P03–P11, ADR-001…005) | `docs/`, `tool/` |

## How to run (from `hotel-booking/`)

Ports of this folder: primary **5442**, replica **5443**, Redis **6393**, HTTP **8012** (slides:
5432, 5433, 6379, 5080). They are the defaults; `HOTEL_DB_PORT`, `HOTEL_REPLICA_PORT`,
`HOTEL_REDIS_PORT`, `HOTEL_PORT` override them.

```sh
docker compose up -d --wait            # project asda-p12: db, replica, cache
dart pub get && dart analyze && dart test          # +30: All tests passed!
docker compose exec db psql -U hotel -d hotel -c "SELECT client_addr, state, sync_state FROM pg_stat_replication;"
dart run tool/replica_lag.dart         # timed lag: single rows and three 200 000-row bursts
dart run bin/main.dart                 # the API on http://localhost:8012

# the empty refresh, and the fix
docker compose exec replica psql -U hotel -d hotel -c "SELECT pg_wal_replay_pause();"
curl -i -c docs/cookies.txt -X POST http://localhost:8012/reservations -H "Content-Type: application/json" --data "@docs/requests/maya-r8.json"
curl -i -b docs/cookies.txt http://localhost:8012/reservations/R102      # primary, 200
curl -i http://localhost:8012/reservations/R102                          # replica, 404
docker compose exec replica psql -U hotel -d hotel -c "SELECT pg_wal_replay_resume();"

docker compose down                    # -v to start again from an empty database
```

## Real output (MacBook, 2026-12-13)

```text
 client_addr |   state   | sync_state          pg_is_in_recovery = t
 172.26.0.4  | streaming | async               INSERT on the replica:
                                               ERROR:  cannot execute INSERT in a read-only transaction
Replica log: started streaming WAL from primary at 0/3000000 on timeline 1

Lag: single-row writes 0.9 / 1.6 / 4.9 ms (fastest / median / slowest of 20);
     200 000-row bursts: the replica had the last row 189, 61 and 199 ms after COMMIT.

Replay paused, no cookie:
POST maya-r7.json  -> 201  set-cookie: hotel-wrote-at=1797145031336; Max-Age=5; Path=/; SameSite=Lax; HttpOnly
GET /reservations/R101 -> 404 hotel-read-from: replica  {"title":"NotFound","status":404,"detail":"There is no reservation R101."}
(resume)  GET /reservations/R101 -> 200 hotel-read-from: replica

Replay paused, with the cookie:
POST maya-r8.json (-c cookies) -> 201 R102
GET R102 -b cookies -> 200 hotel-read-from: primary {"id":"R102","room":"R8","checkIn":"2026-11-12","checkOut":"2026-11-14","status":"Confirmed"}
GET R102 no cookie  -> 404 hotel-read-from: replica
GET R102 -b cookies, 6 s later -> 404 hotel-read-from: replica

Step 5: replica stopped -> GET R101 200 from primary; nora-r7 booked "201 in 0.030703 s".
        remote_apply + replica stopped -> ali-r7 "000 in 10.002281 s", COMMIT waiting in SyncRep,
        Ali count 0; replica started -> count 1. Reset -> sync_state async.
```

Before the router existed (Step 3), the test failed exactly as the slides say:
`a guest sees her own booking while the replica is behind — Expected: <200> Actual: <404>`.

## Simulated or left out on purpose

- Primary and replica run on one laptop, so lag numbers are much smaller than between machines.
- The replica is made "behind" with `pg_wal_replay_pause()`, as the slides do; the unit tests use
  a second in-memory store that never receives a write.
- Curl's cookie jar drops the cookie itself after `Max-Age=5`, so the "6 s later" read sent no
  cookie; the window ending on the server side is proven by the hand-moved clock test.
- No read timeout for a replica that accepts connections and then hangs (ADR-006 says so).
- The app does not log 499 for a client that hung up (slide mentions it); the lost answer to Ali
  is shown by curl's `000` and the row that appeared afterwards.
- Measurements in the earlier practices' docs that need older code (queue, race, P08 no-cache) were made with
  the P11 code in the P11 folder and are labelled so; P12 does not change those paths.
