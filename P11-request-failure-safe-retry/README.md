# P11 · Request failure and safe retry

A lost reply and a lost request look identical to the client. This folder reproduces "the guest
who was told her own room is taken" (a retry after a timeout gets 409 for her own booking), then
makes POST /reservations safe to retry: an `Idempotency-Key` claimed in the same transaction as
the booking, the stored answer returned to a repeat, 422 for a reused key, and a retry client with
backoff, full jitter and a deadline.

The project is `hotel-booking/`: the full P10 app (Dart, PostgreSQL 18, Redis 8) plus P11.

## Requirements → where they are met

| Requirement (slides) | Where |
|---|---|
| Step 1 · a test that drops the reply and retries; fails first | `test/api_test.dart` → `the same key twice makes one booking and returns the same id` (red against P10: `Expected: <201> Actual: <409>`, recorded in `docs/design-notes.md`) |
| Step 1 · the bug live over HTTP | `tool/retry_http.dart` (first attempt times out at 500 ms, then retries); run against P10 → 409, see below |
| Step 2 · `idempotency_keys` table, key = primary key | `db/init.sql` (end of file) |
| Step 3 · claim the key and book in ONE transaction; md5 request hash | `bin/main.dart` `unitOfWork` (`pool.runTx`, commit only 2xx); `lib/reservations/src/idempotency.dart` (`IdempotencyStore`, `KeyClaim`, `requestHash`); `lib/reservations/src/postgres_idempotency_store.dart`; in-memory twin `idempotency_store.dart` |
| Store: SAVEPOINT around the INSERT; a deadlock retried once | `lib/reservations/src/postgres_store.dart` `save` |
| Step 4 · 23505 is the signal → answer the stored booking (201, same body) | `PostgresIdempotencyStore.claim`; `lib/api.dart` POST /reservations |
| Step 5 · different hash → 422 `IdempotencyKeyReused`; test | `lib/api.dart`; test `a key used for a different request answers 422` |
| Step 5 · contract: optional header + 422, version 1.3.0 | `docs/openapi.yaml` |
| Step 6 · retry function: 100 ms → 3200 ms cap, full jitter, deadline; test that it stops | `lib/api_retry.dart` `withBackoff`; test `the retry helper stops at its deadline` |
| Checks: two different keys make two bookings; no key = P10 behaviour; `--demo`/`--race` unchanged | test `two different keys make two bookings`; curl runs below; `docs/api-check.md` |
| Step 7 · ADR-005 (Context, Decision, Consequences, Rejected) | `docs/adr-005-idempotent-booking.md` |
| Key lifetime 24 h + cleanup | `bin/main.dart` `forgetOldKeys` (at start, then hourly) |
| Design notes lines (Steps 1, 4) | `docs/design-notes.md` → `# P11 design notes` |
| Earlier deliverables carried along (P03–P10) | `docs/` (requirements, contexts, quality-scenarios, l04-notes, capacity, api-check, cache-experiment, interleaving, queue-trace, ADR-001…004, openapi, diagrams.drawio), `tool/measure.dart`, `tool/race_http.dart`, `tool/burst.dart` |

## How to run (from `hotel-booking/`)

This folder uses its own ports so it can run beside the other practices: PostgreSQL **5441**,
Redis **6392**, HTTP **8011** (the slides use 5432, 6379, 5080). They are the defaults in
`bin/main.dart` and the tools; `HOTEL_DB_PORT`, `HOTEL_REDIS_PORT`, `HOTEL_PORT` override them.

```sh
docker compose up -d --wait          # project asda-p11
dart pub get
dart analyze
dart test                            # +26: All tests passed!
dart run bin/main.dart --demo
dart run bin/main.dart --race

# the guest in the tunnel (first booking slow enough that the client gives up after 500 ms)
HOTEL_SLOW_STEP=1 dart run bin/main.dart              # terminal 1
dart run tool/retry_http.dart --key k-7f3a            # terminal 2: lose the REPLY
dart run tool/retry_http.dart --lose request --body <file>   # lose the REQUEST instead

docker compose down                   # add -v to start from an empty database next time
```

## Real output (MacBook, 2026-12-13)

Before the fix — `tool/retry_http.dart` against the **P10** code:

```text
  514 ms  attempt 1: no answer after 500 ms
  517 ms  retrying in 81 ms (full jitter)
 1629 ms  attempt 2: 409 {"title":"Unavailable","status":409,"detail":"The room is booked for at least one night of this stay."}

The guest is told: this room is not available.
  id  | guest_name | room |  check_in  | check_out  |  status
 R101 | Maya       | R7   | 2026-11-12 | 2026-11-14 | Confirmed        (1 row)
```

After the fix — the same run against the P11 code:

```text
  515 ms  attempt 1: no answer after 500 ms
  516 ms  retrying in 66 ms (full jitter)
 1097 ms  attempt 2: 201 {"id":"R101","status":"Confirmed","notificationFailed":false}

The guest is told: booked, R101.
```

Then two more identical POSTs with `Idempotency-Key: k-7f3a` both answered
`201 {"id":"R101","status":"Confirmed","notificationFailed":false}`; the same key with R8
answered `422 {"title":"IdempotencyKeyReused","status":422,"detail":"This key was used for a different request."}`;
two simultaneous POSTs with one new key both got `201 R103` (the second waited 0.92 s for the
first COMMIT); a refused (409) keyed booking left no key behind. psql:

```text
      key      |           request_hash           | reservation_id
 k-7f3a        | 99c8ae707a99eb75c0e74a65960b1c56 | R101
 k-c941908d    | 5a16b8685bb259a52d870e495b44c98d | R102      <- the --lose request run
 k-same-moment | e21cea67d1cd9f1113f35fc5dd572616 | R103
SELECT md5('Maya|maya@example.com|R7|2026-11-12|2026-11-14');  -> 99c8ae707a99eb75c0e74a65960b1c56
```

`dart test` → `+26: All tests passed!` (8 behaviour + 3 architecture + 15 API).

## Simulated or left out on purpose

- The "network failure" is simulated in the client: a 500 ms timeout on the first attempt (lost
  reply) or a local black-hole socket that never answers (lost request). Nothing breaks the real
  network.
- Email and payments are simulated, as in P04–P10.
- 503 overload is not produced by the app; `withBackoff` treats it as retryable and its
  deadline/backoff is proven by the fake-clock test, not by a live storm.
- The deadlock retry in `PostgresReservationStore.save` was not triggered in these runs.
- The shelf server prints the 422 status line as `HTTP/1.1 422 Status 422` (Dart has no reason
  phrase for 422); the status code and body are as the slides specify.
- Measurements from earlier practices that need older code (P08 "no cache", P09 broken
  race, FOR UPDATE / optimistic timings, P10 "email inside the request") were not re-run here and
  are marked so in their docs; everything else with a number was run in this folder.
