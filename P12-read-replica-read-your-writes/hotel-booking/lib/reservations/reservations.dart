// lib/reservations/reservations.dart
/// Reservations: who has which room for which nights. Owns the booking rule, and since P11 the
/// idempotency keys that say which booking request produced which reservation.
/// This file is the module's public contract.
library;

export 'src/booking.dart';
export 'src/domain.dart';
export 'src/idempotency.dart' show IdempotencyStore, KeyClaim, requestHash;
