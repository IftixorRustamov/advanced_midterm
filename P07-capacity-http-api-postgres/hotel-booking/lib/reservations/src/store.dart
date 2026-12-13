// lib/reservations/src/store.dart
import 'package:hotel_booking/rooms/rooms.dart';

import 'booking.dart';
import 'domain.dart';

// Keeps reservations in a list; it answers at once. PostgresReservationStore keeps the same
// promise with SQL and answers later (P07).
class InMemoryReservationStore implements ReservationStore {
  final List<Reservation> _rows = [];

  @override
  int get count => _rows.length;

  @override
  bool hasOverlap(Room room, DateRange stay) => _rows.any((row) => row.blocks(room, stay));

  @override
  void save(Reservation reservation) => _rows.add(reservation);

  @override
  Reservation? find(String id) {
    for (final row in _rows) {
      if (row.id == id) return row;
    }
    return null;
  }

  @override
  int countConfirmed(Room room, DateRange stay) =>
      _rows.where((row) => row.blocks(room, stay)).length;
}
