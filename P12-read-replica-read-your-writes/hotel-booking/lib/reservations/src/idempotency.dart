// lib/reservations/src/idempotency.dart
import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';

/// What the server found when it tried to claim a key.
///
///     claimed = true     nobody had used this key: this is a new request, so do the work
///     claimed = false    the key is already there, with the hash and the answer stored under it
class KeyClaim {
  const KeyClaim(this.claimed, [this.storedHash, this.storedReservationId]);

  final bool claimed;
  final String? storedHash;
  final String? storedReservationId;
}

// P11: the store of idempotency keys. A list in memory answers at once, a database answers later
// (a Future), so every answer is FutureOr - the same deal ReservationStore makes.
//
// It lives in the Reservations module, next to the reservations themselves, for one reason: the key
// and the booking must be written in the SAME transaction, and two modules holding two database
// connections cannot promise that. The key records which booking request produced which
// reservation, so this is its data.
abstract interface class IdempotencyStore {
  /// Try to claim the key.
  ///
  /// The key is the primary key of its table, so a second claim collides in the database rather
  /// than in application code - which is also what makes two SIMULTANEOUS attempts safe: the second
  /// waits for the first transaction to finish before it finds out.
  FutureOr<KeyClaim> claim(String key, String requestHash);

  /// The booking succeeded: record which reservation this key produced.
  FutureOr<void> complete(String key, String reservationId);

  /// The booking was refused, so the key must not stay behind: a later attempt has to be free to
  /// try again. A rolled-back transaction would also undo the claim - this is the orderly case,
  /// where nothing crashed and the server simply answered 409.
  FutureOr<void> release(String key);
}

/// P11 Step 3: md5 of guestName|guestEmail|room|checkIn|checkOut, in that order - the same value
/// PostgreSQL's md5() gives for the same text. Nothing that changes between attempts (a timestamp,
/// an attempt counter, a trace id) is in it, or every retry would look like a different request.
///
/// The hash catches client mistakes, not attackers: md5 is short and built into PostgreSQL.
String requestHash(
        String guestName, String guestEmail, String room, String checkIn, String checkOut) =>
    md5.convert(utf8.encode([guestName, guestEmail, room, checkIn, checkOut].join('|'))).toString();
