// lib/reservations/src/booking.dart
import 'dart:async';

import 'package:hotel_booking/notifications/notifications.dart';
import 'package:hotel_booking/rooms/rooms.dart';

import 'domain.dart';

// What BookingService needs from storage: a list in memory answers at once, a database
// answers later (a Future). FutureOr allows both, and BookingService awaits the answer.
abstract interface class ReservationStore {
  FutureOr<int> get count;

  FutureOr<bool> hasOverlap(Room room, DateRange stay);

  // P09: only the store can hand out an id that no other request can also be given.
  FutureOr<String> nextReservationId();

  // P09: save refuses a reservation that overlaps a Confirmed one, with OverlapRejected - even when
  // nobody called hasOverlap first. The list store keeps that promise with a check, PostgreSQL with
  // the exclusion constraint reservations_no_overlap.
  FutureOr<void> save(Reservation reservation);

  // Returns null when no reservation has that id.
  FutureOr<Reservation?> find(String id);

  FutureOr<int> countConfirmed(Room room, DateRange stay);

  // P09 repairs: runs one booking's check-then-save as one unit, guarded by
  // whichever of the repairs the store was built with. The list store, and the PostgreSQL store
  // with the exclusion constraint, simply run it: their save refuses an overlap by itself. The
  // other repairs (an in-process lock, SELECT ... FOR UPDATE on a guard row, optimistic version
  // checking, SERIALIZABLE with retry) wrap it - see postgres_store.dart.
  FutureOr<T> guardBooking<T>(Room room, Future<T> Function() checkAndSave);
}

// P09: the store refused a save because the room already has a Confirmed reservation that shares
// a night. BookingService answers Unavailable, exactly as the pre-check does.
class OverlapRejected implements Exception {
  OverlapRejected(this.message);

  final String message;

  @override
  String toString() => 'OverlapRejected: $message';
}

class BookingResult {
  BookingResult(this.outcome, [this.reservationId, this.notificationFailed = false]);

  final String outcome;
  final String? reservationId;
  final bool notificationFailed;

  @override
  String toString() => reservationId == null ? outcome : '$outcome $reservationId';
}

// Owns the booking rule. Uses only the public contracts of Rooms and Notifications.
class BookingService {
  BookingService(this.rooms, this.store, this.notifications, {this.slowStep = Duration.zero});

  final List<Room> rooms;
  final ReservationStore store;
  final NotificationSender notifications;
  final Duration slowStep;

  Future<List<Room>> findFreeRooms(DateRange stay) async => [
        for (final room in rooms)
          if (!await store.hasOverlap(room, stay)) room,
      ];

  Future<BookingResult> reserve(Guest guest, Room room, DateRange stay) async {
    if (!stay.isValid()) return BookingResult('InvalidDates');

    // P09: the check and the save, exactly as on the slides. The one addition is that they run
    // inside store.guardBooking, so that the repair chosen with HOTEL_REPAIR can close the gap
    // between them in its own way. null means Unavailable.
    final reservation = await store.guardBooking(room, () async {
      if (await store.hasOverlap(room, stay)) return null;

      // A pause that lets other requests run while this one waits.
      await Future<void>.delayed(slowStep);

      final reservation = Reservation(await store.nextReservationId(), guest, room, stay);
      try {
        await store.save(reservation);
      } on OverlapRejected {
        // Another request saved an overlapping reservation after our check and before our save.
        // The check was honest when it ran; it had simply stopped being true.
        return null;
      }
      return reservation;
    });
    if (reservation == null) return BookingResult('Unavailable');

    try {
      // Notifications gets its own message: the five fields it needs, not the Reservation.
      notifications.sendConfirmation(
          Confirmation(reservation.id, guest.email, room.number, stay.checkIn, stay.checkOut));
    } catch (failure) {
      // R6: the booking is already saved, so a failed message must not undo or hide it.
      return BookingResult('Accepted', reservation.id, true);
    }
    return BookingResult('Accepted', reservation.id);
  }

  Future<bool> cancel(String reservationId) async =>
      (await store.find(reservationId))?.cancel() ?? false;
}
