# P07 · Capacity estimate and an HTTP API with PostgreSQL

Goal: estimate the load, write the API contract in OpenAPI, put the P06 modular monolith (Rooms,
Reservations, Payments, Notifications) behind an HTTP API in Dart (shelf + shelf_router), and keep the
reservations in PostgreSQL. The booking rule stays in BookingService.

## Requirements → where they are met

| Requirement (slides) | Where |
|---|---|
| Capacity estimate: 5 assumptions, 5 results, 2 things to measure in P08 | `hotel-booking/docs/capacity.md` |
| PostgreSQL in Docker, tables rooms + reservations, R7 and R8 | `hotel-booking/docker-compose.yml`, `hotel-booking/db/init.sql` |
| API contract: 3 operations, 5 error titles (RFC 9457 problem details) | `hotel-booking/docs/openapi.yaml` |
| Web app; serves GET /openapi.yaml; `--demo` and `--race` unchanged | `hotel-booking/bin/main.dart` (`main`, `runApi`, `runDemo`, `runRace`) |
| 3 endpoints outside the four modules, `toHttp`, `problem`, `limit`/`after` paging | `hotel-booking/lib/api.dart` (`createApi`) |
| Request bodies for curl | `hotel-booking/docs/requests/maya-r7.json`, `omar-r7.json`, `omar-r8.json` |
| 4 API tests through the shelf handler (no network) | `hotel-booking/test/api_test.dart` |
| PostgreSQL room catalog (Rooms internal) | `hotel-booking/lib/rooms/src/postgres_catalog.dart` (`PostgresRoomCatalog`) |
| PostgreSQL reservation store + unit of work (`saveChanges`) (Reservations internal) | `hotel-booking/lib/reservations/src/postgres_store.dart` |
| BookingService awaits the store; `RoomCatalog.all()` is `FutureOr` | `hotel-booking/lib/reservations/src/booking.dart`, `hotel-booking/lib/rooms/rooms.dart` |
| The wiring picks the PostgreSQL stores, one store per request | `hotel-booking/bin/main.dart` (`runApi`, `unitOfWork`) |
| 7 requests with ✓ and the restart check | `hotel-booking/docs/api-check.md` |
| 15 green: 8 behaviour + 3 architecture + 4 API | `hotel-booking/test/` |
| design-notes P07 sections: API decisions, API tests, After | `hotel-booking/docs/design-notes.md` |
| Earlier docs the folder layout lists (P03–P06, L04) | `hotel-booking/docs/requirements.md`, `quality-scenarios.md`, `contexts.md`, `adr-001-modular-monolith.md`, `diagrams.drawio`, `l04-notes.md` |

## How to run (from `hotel-booking/`)

Ports are in `hotel-booking/.env` (`HOTEL_DB_PORT=5437`, `HOTEL_HTTP_PORT=8007`). docker compose reads that
file and so does `bin/main.dart`; an environment variable with the same name wins. The slides use 5432/5080.

```bash
cd hotel-booking
dart pub get
docker compose up -d                  # PostgreSQL 18, project asda-p07, host port 5437
dart test                             # 15 tests
dart run bin/main.dart --demo         # the P06 demo, lists in memory
dart run bin/main.dart --race         # still double-books (P09 fixes it)
dart run bin/main.dart                # the API on http://localhost:8007
# second terminal:
curl -s -w "\n%{http_code}\n" "http://localhost:8007/rooms/availability?checkIn=2026-11-12&checkOut=2026-11-14"
curl -s -w "\n%{http_code}\n" -X POST -H "Content-Type: application/json" --data "@docs/requests/maya-r7.json" http://localhost:8007/reservations
curl -s -w "\n%{http_code}\n" -X DELETE http://localhost:8007/reservations/R101
docker compose exec db psql -U hotel -d hotel -c "SELECT * FROM reservations ORDER BY id;"
docker compose down                   # add -v to start from an empty database
```

## Real sample output (13 December 2026)

```text
$ dart analyze
No issues found!
$ dart test
+15: All tests passed!
$ curl ... "/rooms/availability?checkIn=2026-11-12&checkOut=2026-11-14"
{"checkIn":"2026-11-12","checkOut":"2026-11-14","rooms":[{"number":"R7","type":"Standard"},{"number":"R8","type":"Deluxe"}],"next":null}
200
$ curl ... POST maya-r7.json      -> {"id":"R101","status":"Confirmed","notificationFailed":false} 201
$ curl ... POST omar-r7.json      -> {"title":"Unavailable","status":409,"detail":"The room is booked for at least one night of this stay."} 409
$ curl ... POST omar-r8.json      -> {"title":"InvalidDates","status":400,"detail":"checkOut must be after checkIn."} 400
$ curl ... DELETE R101 (twice)    -> 204, then {"title":"NotFound","status":404,"detail":"There is no confirmed reservation R101."} 404
after an app restart the search still lists only R8; psql: R101 Cancelled, R102 Confirmed
```

All seven requests plus the restart check are in `hotel-booking/docs/api-check.md`.

## Simulated or left out on purpose
- Ports differ from the slides (8007/5437 instead of 5080/5432) so this folder can run next to other
  practice folders; `docs/openapi.yaml` `servers` says 8007. Use `curl` on macOS/Linux, `curl.exe` on Windows.
- Email/SMS senders and the payment service are simulated (counters, no network), as in P04–P06.
- The race (`--race`) still double-books, and the API has the same race between check and insert: P09.
- The OpenAPI file was checked by parsing it and resolving every `$ref` (3 operations, 5 error titles,
  0 broken refs); it was not opened in editor.swagger.io from this machine.
- `diagrams.drawio` carries the earlier pages (Use cases, Classes, Sequence - book/cancel, Activity - book,
  Classes - after, Context map, Modules) plus "API - cancel" (the slide's cancel walk-through).
