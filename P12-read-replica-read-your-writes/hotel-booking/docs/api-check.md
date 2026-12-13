# API check: seven requests against PostgreSQL

Start from an empty database, then start the app (`dart run bin/main.dart`) in a second terminal:

```text
docker compose down -v
docker compose up -d
```

Run each request from the hotel-booking folder. curl prints the body, then the status code
(on macOS and Linux the command is `curl`; on Windows type `curl.exe`).
Write ✓ after a request when your answer is exactly the expected one.

## 1. Search 12–14 Nov: R7 and R8 are free

```text
curl -s -w "\n%{http_code}\n" "http://localhost:8012/rooms/availability?checkIn=2026-11-12&checkOut=2026-11-14"
```

Expected:

```text
{"checkIn":"2026-11-12","checkOut":"2026-11-14","rooms":[{"number":"R7","type":"Standard"},{"number":"R8","type":"Deluxe"}],"next":null}
200
```

## 2. Maya books R7 for 12–14 Nov

```text
curl -s -w "\n%{http_code}\n" -X POST -H "Content-Type: application/json" --data "@docs/requests/maya-r7.json" http://localhost:8012/reservations
```

Expected:

```text
{"id":"R101","status":"Confirmed","notificationFailed":false}
201
```

## 3. Omar asks for R7 for 13–15 Nov: the night of the 13th is Maya’s

```text
curl -s -w "\n%{http_code}\n" -X POST -H "Content-Type: application/json" --data "@docs/requests/omar-r7.json" http://localhost:8012/reservations
```

Expected:

```text
{"title":"Unavailable","status":409,"detail":"The room is booked for at least one night of this stay."}
409
```

## 4. Omar asks for R8 for 15–15 Nov: no night at all

```text
curl -s -w "\n%{http_code}\n" -X POST -H "Content-Type: application/json" --data "@docs/requests/omar-r8.json" http://localhost:8012/reservations
```

Expected:

```text
{"title":"InvalidDates","status":400,"detail":"checkOut must be after checkIn."}
400
```

## 5. Search 12–14 Nov again: only R8 is free

```text
curl -s -w "\n%{http_code}\n" "http://localhost:8012/rooms/availability?checkIn=2026-11-12&checkOut=2026-11-14"
```

Expected:

```text
{"checkIn":"2026-11-12","checkOut":"2026-11-14","rooms":[{"number":"R8","type":"Deluxe"}],"next":null}
200
```

## 6. Cancel R101

```text
curl -s -w "\n%{http_code}\n" -X DELETE http://localhost:8012/reservations/R101
```

Expected:

```text
204
```

## 7. Cancel R101 a second time

```text
curl -s -w "\n%{http_code}\n" -X DELETE http://localhost:8012/reservations/R101
```

Expected:

```text
{"title":"NotFound","status":404,"detail":"There is no confirmed reservation R101."}
404
```

## Restart check: the booking survives

## 8. Maya books R7 for 12–14 Nov again

```text
curl -s -w "\n%{http_code}\n" -X POST -H "Content-Type: application/json" --data "@docs/requests/maya-r7.json" http://localhost:8012/reservations
```

Expected:

```text
{"id":"R102","status":"Confirmed","notificationFailed":false}
201
```

## 9. Stop the app (Ctrl+C in its terminal) and start it again

## 10. After the restart, search 12–14 Nov: R7 is still booked

```text
curl -s -w "\n%{http_code}\n" "http://localhost:8012/rooms/availability?checkIn=2026-11-12&checkOut=2026-11-14"
```

Expected:

```text
{"checkIn":"2026-11-12","checkOut":"2026-11-14","rooms":[{"number":"R8","type":"Deluxe"}],"next":null}
200
```

R7 is still booked after the restart: the reservation lives in PostgreSQL, not in the app's memory.

## The reservations table after the restart check

```text
docker compose exec db psql -U hotel -d hotel -c "SELECT id, guest_name, room, check_in, check_out, status FROM reservations ORDER BY id;"
```

Expected:

```text
  id  | guest_name | room |  check_in  | check_out  |  status
------+------------+------+------------+------------+-----------
 R101 | Maya       | R7   | 2026-11-12 | 2026-11-14 | Cancelled
 R102 | Maya       | R7   | 2026-11-12 | 2026-11-14 | Confirmed
(2 rows)
```

## Run in this folder (P12 code, 2026-12-13)

Run against this folder's app on port 8012 after `docker compose down -v` / `up -d --wait`,
with no `Idempotency-Key` header and no cookie (P11 and P12 must leave that path as P10 had it).
All seven answers and the restart check matched the expected ones above ✓, and psql showed
`R101 | Maya | R7 | 2026-11-12 | 2026-11-14 | Cancelled` and
`R102 | Maya | R7 | 2026-11-12 | 2026-11-14 | Confirmed`.

P12 adds one read to the restart check: `GET /reservations/R101` after the restart answered
`{"id":"R101","room":"R7","checkIn":"2026-11-12","checkOut":"2026-11-14","status":"Cancelled"} 200`.
