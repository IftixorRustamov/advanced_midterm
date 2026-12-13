# API check: seven requests against PostgreSQL

> From P09: the commands and results below were run in the P09 folder (ports 5439/8009).
> In this folder, use port 8010. The banner now reads `Listening on http://localhost:8010` (no `repair:` label).


(From P07, run again in this folder on 2026-12-13 against PostgreSQL on localhost:5439 and the app on
localhost:8009. macOS: `curl` instead of `curl.exe`.)

Start from an empty database, then start the app in a second terminal:

```text
docker compose down -v
docker compose up -d
dart run bin/main.dart
```

Each line below was run from the hotel-booking folder; curl prints the body, then the status code.
✓ means the answer was exactly the expected one.

| # | Request | Answer (body, then status) | |
|---|---|---|---|
| 1 | `curl -s -w "\n%{http_code}\n" "http://localhost:8009/rooms/availability?checkIn=2026-11-12&checkOut=2026-11-14"` | `{"checkIn":"2026-11-12","checkOut":"2026-11-14","rooms":[{"number":"R7","type":"Standard"},{"number":"R8","type":"Deluxe"}],"next":null}` 200 | ✓ |
| 2 | `curl -s -w "\n%{http_code}\n" -X POST -H "Content-Type: application/json" --data "@docs/requests/maya-r7.json" http://localhost:8009/reservations` | `{"id":"R101","status":"Confirmed","notificationFailed":false}` 201 | ✓ |
| 3 | same, with `omar-r7.json` (R7 13–15: the night of the 13th is Maya's) | `{"title":"Unavailable","status":409,"detail":"The room is booked for at least one night of this stay."}` 409 | ✓ |
| 4 | same, with `omar-r8.json` (R8 15–15: no night at all) | `{"title":"InvalidDates","status":400,"detail":"checkOut must be after checkIn."}` 400 | ✓ |
| 5 | the search of 1 again | `{"checkIn":"2026-11-12","checkOut":"2026-11-14","rooms":[{"number":"R8","type":"Deluxe"}],"next":null}` 200 | ✓ |
| 6 | `curl -s -w "\n%{http_code}\n" -X DELETE http://localhost:8009/reservations/R101` | (no body) 204 | ✓ |
| 7 | the same DELETE again | `{"title":"NotFound","status":404,"detail":"There is no confirmed reservation R101."}` 404 | ✓ |

## Restart check: the booking survives

| # | Step | Answer | |
|---|---|---|---|
| 8 | Maya books R7 for 12–14 Nov again | `{"id":"R102","status":"Confirmed","notificationFailed":false}` 201 | ✓ |
| 9 | Stop the app (Ctrl+C) and start it again | `Listening on http://localhost:8009  (repair: constraint)` | ✓ |
| 10 | Search 12–14 Nov | `{"checkIn":"2026-11-12","checkOut":"2026-11-14","rooms":[{"number":"R8","type":"Deluxe"}],"next":null}` 200 | ✓ |

R7 is still booked after the restart: the reservation lives in PostgreSQL, not in the app's memory.

```text
docker compose exec db psql -U hotel -d hotel -c "SELECT id, guest_name, room, check_in, check_out, status FROM reservations ORDER BY id;"
  id  | guest_name | room |  check_in  | check_out  |  status
------+------------+------+------------+------------+-----------
 R101 | Maya       | R7   | 2026-11-12 | 2026-11-14 | Cancelled
 R102 | Maya       | R7   | 2026-11-12 | 2026-11-14 | Confirmed
(2 rows)
```
