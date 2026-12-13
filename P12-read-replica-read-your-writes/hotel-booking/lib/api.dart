// lib/api.dart
/// The HTTP API: three endpoints that turn HTTP requests into BookingService calls and back,
/// and GET /stats with what the searches cost and what the notification queue is doing.
/// P11: POST /reservations reads an optional Idempotency-Key, and every handler hands its answer
/// back to the unit of work, which commits a 2xx and rolls back anything else.
/// P12: GET /reservations/{id}, and the reads that may be a moment old - that page and the search's
/// cache miss - go where ReadYourWrites says: the replica, or the primary for a guest who has just
/// written. Writes are untouched: they still go through the unit of work, on the primary.
/// It lives outside the four modules and uses only their public contracts. bin/main.dart decides
/// which store the endpoints use, through the unit of work.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import 'api_cache.dart';
import 'api_reads.dart';
import 'notifications/notifications.dart';
import 'reservations/reservations.dart';
import 'rooms/rooms.dart';

/// Runs one request's work with a BookingService and the idempotency keys, then saves whatever
/// changed - in PostgreSQL, in one transaction that commits only when the answer is 2xx.
typedef UnitOfWork = Future<Response> Function(
    FutureOr<Response> Function(BookingService service, IdempotencyStore keys) work);

const fields = ['guestName', 'guestEmail', 'room', 'checkIn', 'checkOut'];
const bodyDetail = 'The body must be JSON with guestName, guestEmail, room, checkIn and checkOut.';
const dateDetail = 'checkIn and checkOut must be dates such as 2026-11-12.';

// The four counters of GET /stats. A plain ++ is exact: Dart runs every request on one isolate.
class Stats {
  int searches = 0;
  int databaseQueries = 0;
  int cacheHits = 0;
  int cacheMisses = 0;

  Map<String, int> toJson() => {
        'searches': searches,
        'databaseQueries': databaseQueries,
        'cacheHits': cacheHits,
        'cacheMisses': cacheMisses,
      };
}

// Passes every call on to the real store and counts it: each call is one question to the database.
class CountingReservationStore implements ReservationStore {
  CountingReservationStore(this._store, this._stats);

  final ReservationStore _store;
  final Stats _stats;

  @override
  FutureOr<int> get count {
    _stats.databaseQueries++;
    return _store.count;
  }

  @override
  FutureOr<bool> hasOverlap(Room room, DateRange stay) {
    _stats.databaseQueries++;
    return _store.hasOverlap(room, stay);
  }

  @override
  FutureOr<String> nextReservationId() {
    _stats.databaseQueries++;
    return _store.nextReservationId();
  }

  @override
  FutureOr<void> save(Reservation reservation) {
    _stats.databaseQueries++;
    return _store.save(reservation);
  }

  @override
  FutureOr<Reservation?> find(String id) {
    _stats.databaseQueries++;
    return _store.find(id);
  }

  @override
  FutureOr<int> countConfirmed(Room room, DateRange stay) {
    _stats.databaseQueries++;
    return _store.countConfirmed(room, stay);
  }
}

Response json(int status, Object? body) =>
    Response(status, body: jsonEncode(body), headers: {'content-type': 'application/json'});

// Problem details (RFC 9457): every error has the same three keys.
Response problem(int status, String title, String detail) => Response(status,
    body: jsonEncode({'title': title, 'status': status, 'detail': detail}),
    headers: {'content-type': 'application/problem+json'});

// A date written exactly like 2026-11-12, otherwise null.
DateTime? parseDate(Object? text) {
  if (text is! String || !RegExp(r'^[0-9]{4}-[0-9]{2}-[0-9]{2}$').hasMatch(text)) return null;
  final day = DateTime.tryParse('${text}T00:00:00Z');
  return day != null && day.toIso8601String().startsWith(text) ? day : null;
}

// Turns a booking answer into an HTTP status code and a JSON body (L04).
Response toHttp(BookingResult result) {
  if (result.outcome == 'Accepted') {
    return json(201, {
      'id': result.reservationId,
      'status': 'Confirmed',
      'notificationFailed': result.notificationFailed
    });
  }
  if (result.outcome == 'Unavailable') {
    return problem(409, 'Unavailable', 'The room is booked for at least one night of this stay.');
  }
  return problem(400, 'InvalidDates', 'checkOut must be after checkIn.');
}

// A day as the API writes it: 2026-11-12.
String day(DateTime date) => date.toIso8601String().substring(0, 10);

Handler createApi(List<Room> rooms, UnitOfWork unitOfWork, ReadWork reads, ReadYourWrites ownWrites,
    Stats stats, AvailabilityCache cache,
    {NotificationCounts Function()? notificationCounts}) {
  final router = Router();

  router.get('/openapi.yaml', (Request request) {
    return Response.ok(File('docs/openapi.yaml').readAsStringSync(),
        headers: {'content-type': 'application/yaml'});
  });

  // P10: the queue's four counters next to the cache's, when the app is wired with a queue.
  router.get('/stats', (Request request) {
    final counts = notificationCounts?.call();
    return json(200, {
      ...stats.toJson(),
      if (counts != null) ...{
        'notificationsAccepted': counts.accepted,
        'notificationsRejected': counts.rejected,
        'notificationsCompleted': counts.completed,
        'notificationsQueued': counts.queued,
      },
    });
  });

  router.get('/rooms/availability', (Request request) async {
    final query = request.url.queryParameters;
    final checkIn = parseDate(query['checkIn']);
    final checkOut = parseDate(query['checkOut']);
    if (checkIn == null || checkOut == null) return problem(400, 'InvalidDates', dateDetail);
    final stay = DateRange(checkIn, checkOut);
    if (!stay.isValid()) return problem(400, 'InvalidDates', 'checkOut must be after checkIn.');
    final limitText = query['limit'] ?? '20';
    final limit = int.tryParse(limitText) ?? 0;
    if (!RegExp(r'^[0-9]{1,3}$').hasMatch(limitText) || limit < 1 || limit > 100) {
      return problem(400, 'InvalidRequest', 'limit must be a whole number from 1 to 100.');
    }

    stats.searches++;
    // Cache-aside (L04): Redis first; only on a miss ask PostgreSQL, then keep a copy.
    final key = await cache.key(query['checkIn']!, query['checkOut']!);
    final cached = await cache.get(key);
    final List<Room> free;
    ReadFrom? answeredBy; // stays null when Redis answered
    if (cached != null) {
      stats.cacheHits++;
      final numbers = cached.split(',');
      free = rooms.where((room) => numbers.contains(room.number)).toList();
    } else {
      stats.cacheMisses++;
      // P12: a miss is a read that may be a moment old, so it goes where the router says - the
      // replica, or the primary for a guest who has just written - and Hotel-Read-From says which.
      var found = <Room>[];
      final read = await reads(ownWrites.choose(request), (service) async {
        found = await service.findFreeRooms(stay);
        return Response.ok(null);
      });
      if (read.answer.statusCode != 200) return answered(read);
      free = found;
      answeredBy = read.from;
      await cache.set(key, (free.map((room) => room.number).toList()..sort()).join(','));
    }
    // Cursor pagination (L04): the rooms after the last one the client has seen, in text order.
    final after = query['after'] ?? '';
    final rest = free.where((room) => room.number.compareTo(after) > 0).toList()
      ..sort((a, b) => a.number.compareTo(b.number));
    final page = rest.take(limit).toList();
    final answer = json(200, {
      'checkIn': query['checkIn'],
      'checkOut': query['checkOut'],
      'rooms': [
        for (final room in page) {'number': room.number, 'type': room.type},
      ],
      'next': rest.length > page.length ? page.last.number : null,
    });
    return answeredBy == null ? answer : answered(ReadAnswer(answer, answeredBy));
  });

  // P12: one reservation - the guest's booking page. It reads the replica, except for a guest who
  // has just written: she reads the primary, which certainly has her booking.
  router.get('/reservations/<id>', (Request request, String id) async {
    return answered(await reads(ownWrites.choose(request), (service) async {
      final found = await service.findReservation(id);
      if (found == null) return problem(404, 'NotFound', 'There is no reservation $id.');
      return json(200, {
        'id': found.id,
        'room': found.room.number,
        'checkIn': day(found.stay.checkIn),
        'checkOut': day(found.stay.checkOut),
        'status': found.status == ReservationStatus.confirmed ? 'Confirmed' : 'Cancelled',
      });
    }));
  });

  router.post('/reservations', (Request request) async {
    if (request.mimeType != 'application/json') return problem(400, 'InvalidRequest', bodyDetail);
    Object? json;
    try {
      json = jsonDecode(await request.readAsString());
    } on FormatException {
      return problem(400, 'InvalidRequest', bodyDetail);
    }
    final body = json is Map ? json : const {};
    if (!fields.every((field) => body[field] is String && body[field] != '')) {
      return problem(400, 'InvalidRequest', bodyDetail);
    }
    final checkIn = parseDate(body['checkIn']);
    final checkOut = parseDate(body['checkOut']);
    if (checkIn == null || checkOut == null) return problem(400, 'InvalidDates', dateDetail);
    final room = rooms.where((room) => room.number == body['room']).firstOrNull;
    if (room == null) return problem(400, 'UnknownRoom', 'There is no room ${body['room']}.');

    final guest = Guest(body['guestName'] as String, body['guestEmail'] as String);
    final stay = DateRange(checkIn, checkOut);

    // P11: no Idempotency-Key header means exactly the P10 behaviour. Only a request that carries
    // one takes the new path.
    final key = request.headers['idempotency-key'];
    if (key != null && (key.isEmpty || key.length > 255)) {
      return problem(400, 'InvalidRequest', 'Idempotency-Key must be 1 to 255 characters.');
    }
    final hash = requestHash(body['guestName'] as String, body['guestEmail'] as String,
        body['room'] as String, body['checkIn'] as String, body['checkOut'] as String);

    final answer = await unitOfWork((service, keys) async {
      if (key == null) return toHttp(await service.reserve(guest, room, stay));

      // 1. Claim the key. The database decides who was first.
      final claim = await keys.claim(key, hash);
      if (!claim.claimed) {
        // 2. Seen before. Is it the same request, or the same key on a different one?
        if (claim.storedHash != hash) {
          return problem(422, 'IdempotencyKeyReused', 'This key was used for a different request.');
        }
        // The same request again: the answer the first attempt gave, built the same way, so the
        // body is the same byte for byte. notificationFailed is false: the booking is long saved.
        return toHttp(BookingResult('Accepted', claim.storedReservationId));
      }

      // 3. A new key: do the booking exactly as P10 does.
      final booking = await service.reserve(guest, room, stay);
      if (booking.outcome == 'Accepted') {
        // 4. The key now answers for this reservation.
        await keys.complete(key, booking.reservationId!);
      } else {
        await keys.release(key); // refused: let a later attempt try again
      }
      return toHttp(booking);
    });
    if (answer.statusCode == 201) {
      await cache.invalidate(); // after the unit of work: the booking is saved in PostgreSQL
      return ownWrites.remember(answer); // P12: her next reads go to the primary for a while
    }
    return answer;
  });

  router.delete('/reservations/<id>', (Request request, String id) async {
    final answer = await unitOfWork((service, keys) async => await service.cancel(id)
        ? Response(204)
        : problem(404, 'NotFound', 'There is no confirmed reservation $id.'));
    if (answer.statusCode == 204) {
      await cache.invalidate(); // after the unit of work: the cancel is saved in PostgreSQL
      return ownWrites.remember(answer); // P12: a cancel is a write too
    }
    return answer;
  });

  return router.call;
}
