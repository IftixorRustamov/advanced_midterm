// lib/reservations/src/postgres_store.dart
import 'dart:async';
import 'dart:io';

import 'package:hotel_booking/rooms/rooms.dart';
import 'package:postgres/postgres.dart' hide DateRange; // the stay is our own DateRange

import 'booking.dart';
import 'domain.dart';

// The name of the exclusion constraint in db/init.sql, and PostgreSQL's SQLSTATE for "a row
// conflicted with an exclusion constraint". The store recognises exactly this one violation and
// leaves every other error alone.
const noOverlapConstraint = 'reservations_no_overlap';
const exclusionViolation = '23P01';

// Confirmed reservations of a room that share at least one night with a stay.
const confirmedOverlaps = "FROM reservations WHERE room = @room AND status = 'Confirmed' "
    'AND check_in < @checkOut:date AND @checkIn:date < check_out';

// SQLSTATEs a SERIALIZABLE transaction may fail with, and that a retry is the answer to.
const serializationFailure = '40001';
const deadlockDetected = '40P01';

// A retry loop always needs a limit, or a busy moment becomes an outage.
const maxAttempts = 3;

// ---------------------------------------------------------------------------------------------
// P09 repairs: the four repairs of P09, plus SERIALIZABLE from ADR-003's
// alternatives, as something you can choose when the app starts (HOTEL_REPAIR, read in
// bin/main.dart). The slides try Steps 3-6 by hand in psql and keep only Step 7; here every one of
// them runs in the real app, so tool/compare_repairs.dart can race each of them over HTTP.
//
//   none            P08's behaviour: check, pause, save. Nothing closes the gap.
//   in-process-lock Step 3/4: an async lock per room inside this one process.
//   for-update      Step 5: SELECT ... FOR UPDATE on the room's guard row, held until COMMIT.
//   optimistic      Step 6: read the guard row's version, claim it with UPDATE ... WHERE version
//                   = the one read; 0 rows means someone else booked first, so roll back and redo.
//   serializable    ADR-003 alternative: the whole booking in a SERIALIZABLE transaction, retried
//                   on 40001/40P01.
//   constraint      Step 7, the one P09 keeps (the default): the exclusion constraint refuses the
//                   INSERT with 23P01, which save turns into OverlapRejected.
//
// Every mode but "constraint" is only a real test of itself when the constraint is switched off;
// tool/compare_repairs.dart switches it off and on again around each run.
// ---------------------------------------------------------------------------------------------
enum Repair {
  none('none'),
  inProcessLock('in-process-lock'),
  forUpdate('for-update'),
  optimistic('optimistic'),
  serializable('serializable'),
  constraint('constraint');

  const Repair(this.label);

  final String label;

  static Repair parse(String? text) => Repair.values.firstWhere(
      (repair) => repair.label == (text ?? 'constraint'),
      orElse: () => throw ArgumentError(
          'HOTEL_REPAIR must be one of ${Repair.values.map((r) => r.label).join(', ')}'));

  // The modes that need room_booking_guard (db/repairs.sql).
  bool get needsGuardRow => this == forUpdate || this == optimistic;
}

// Step 3's lock, for the PostgreSQL path: one async lock per room, inside this one process.
// Dart runs one request's code at a time, but a request that awaits (the database, the slow step)
// lets the next one in, so a lock that spans the awaits is needed here - unlike in the list store.
// A second process has its own RoomLocks, which is the whole lesson of Step 4.
class RoomLocks {
  final Map<String, Future<void>> _tails = {};

  Future<T> run<T>(String room, Future<T> Function() work, void Function(int waitedMs) waited) async {
    final previous = _tails[room] ?? Future<void>.value();
    final done = Completer<void>();
    _tails[room] = done.future;
    final watch = Stopwatch()..start();
    try {
      await previous;
      waited(watch.elapsedMilliseconds);
      return await work();
    } finally {
      done.complete();
      if (identical(_tails[room], done.future)) _tails.remove(room);
    }
  }
}

// The optimistic claim matched 0 rows: somebody else booked this room since we read the version.
class _VersionMoved implements Exception {}

// One line per statement when HOTEL_TRACE=1, with the wall-clock time, so two instances' lines can
// be put in one list in time order (docs/interleaving.md).
bool traceOn = Platform.environment['HOTEL_TRACE'] == '1';
int _requests = 0;

// Keeps reservations in PostgreSQL. bin/main.dart creates one per request (a unit of work): it
// remembers the reservations it hands out, and saveChanges writes their changes.
class PostgresReservationStore implements ReservationStore {
  PostgresReservationStore(this._pool, this._rooms,
      {this.repair = Repair.constraint, RoomLocks? locks})
      : _locks = locks ?? RoomLocks();

  final Pool<void> _pool;
  final List<Room> _rooms;
  final Repair repair;
  final RoomLocks _locks;
  // Each found reservation and the status it had in the database.
  final Map<Reservation, ReservationStatus> _loaded = {};
  final int _request = ++_requests;
  // While a repair holds a transaction open, every statement of this request goes through it.
  TxSession? _tx;
  int? _readVersion;

  Session get _db => _tx ?? _pool;

  void _trace(String line) {
    if (!traceOn) return;
    final now = DateTime.now().toIso8601String().substring(11, 23);
    stdout.writeln('$now  request $_request  [$pid ${repair.label}]  $line');
  }

  @override
  Future<T> guardBooking<T>(Room room, Future<T> Function() checkAndSave) async {
    switch (repair) {
      case Repair.none:
      case Repair.constraint:
        return checkAndSave();

      case Repair.inProcessLock:
        return _locks.run(room.number, checkAndSave,
            (waitedMs) => _trace('in-process lock on ${room.number} taken after $waitedMs ms'));

      case Repair.forUpdate:
        return _pool.runTx((tx) async {
          _tx = tx;
          try {
            _trace('BEGIN');
            final watch = Stopwatch()..start();
            await tx.execute(
                Sql.named('SELECT version FROM room_booking_guard WHERE room = @room FOR UPDATE'),
                parameters: {'room': room.number});
            _trace('SELECT ... FOR UPDATE on ${room.number} returned after '
                '${watch.elapsedMilliseconds} ms');
            final result = await checkAndSave();
            _trace('COMMIT, which releases the lock');
            return result;
          } finally {
            _tx = null;
          }
        });

      case Repair.optimistic:
        for (var attempt = 1;; attempt++) {
          try {
            return await _pool.runTx((tx) async {
              _tx = tx;
              try {
                _trace('BEGIN (attempt $attempt)');
                final rows = await tx.execute(
                    Sql.named('SELECT version FROM room_booking_guard WHERE room = @room'),
                    parameters: {'room': room.number});
                _readVersion = rows.first.first as int;
                _trace('reads version = $_readVersion (a plain SELECT: no lock, no wait)');
                final result = await checkAndSave();
                _trace('COMMIT');
                return result;
              } finally {
                _tx = null;
                _readVersion = null;
              }
            });
          } on _VersionMoved {
            _trace('ROLLBACK: the version moved on, so somebody else booked first');
            if (attempt == maxAttempts) {
              throw StateError('Gave up after $maxAttempts optimistic attempts.');
            }
          }
        }

      case Repair.serializable:
        for (var attempt = 1;; attempt++) {
          try {
            return await _pool.runTx((tx) async {
              _tx = tx;
              try {
                _trace('BEGIN ISOLATION LEVEL SERIALIZABLE (attempt $attempt)');
                final result = await checkAndSave();
                _trace('COMMIT');
                return result;
              } finally {
                _tx = null;
              }
            }, settings: TransactionSettings(isolationLevel: IsolationLevel.serializable));
          } on ServerException catch (error) {
            if (error.code != serializationFailure && error.code != deadlockDetected) rethrow;
            _trace('ROLLBACK: ${error.code} ${error.message}');
            if (attempt == maxAttempts) rethrow;
          }
        }
    }
  }

  @override
  Future<int> get count => _number('SELECT count(*) FROM reservations', {});

  @override
  Future<bool> hasOverlap(Room room, DateRange stay) async {
    final count = await _number('SELECT count(*) $confirmedOverlaps', _overlapValues(room, stay));
    _trace('Is ${room.number} already taken? SELECT count(*) -> $count');
    return count > 0;
  }

  // nextval never hands the same number to two callers, and it does not wait for, or roll back
  // with, the transaction that asked for it. That is exactly what an id needs.
  @override
  Future<String> nextReservationId() async {
    final rows = await _db.execute("SELECT nextval('reservation_ids')");
    _trace("SELECT nextval('reservation_ids') -> ${rows.first.first}");
    return 'R${rows.first.first}';
  }

  // INSERT now: the constraint answers here, not at the end of the request.
  @override
  Future<void> save(Reservation reservation) async {
    if (repair == Repair.optimistic) {
      // Claim the version we read. If somebody else already moved it on, this matches no row.
      final claim = await _db.execute(
          Sql.named('UPDATE room_booking_guard SET version = version + 1 '
              'WHERE room = @room AND version = @version'),
          parameters: {'room': reservation.room.number, 'version': _readVersion});
      _trace('UPDATE ... WHERE version = $_readVersion matched ${claim.affectedRows} row(s)');
      if (claim.affectedRows == 0) throw _VersionMoved();
    }
    try {
      await _db.execute(
          Sql.named('INSERT INTO reservations '
              'VALUES (@id, @name, @email, @room, @checkIn:date, @checkOut:date, @status)'),
          parameters: {
            'id': reservation.id,
            'name': reservation.guest.name,
            'email': reservation.guest.email,
            'room': reservation.room.number,
            'checkIn': reservation.stay.checkIn,
            'checkOut': reservation.stay.checkOut,
            'status': statusName(reservation.status),
          });
      _trace('INSERT ${reservation.id}${_tx == null ? ' (autocommit: visible to everyone now)' : ''}');
    } on ServerException catch (error) {
      if (error.code == exclusionViolation && error.constraintName == noOverlapConstraint) {
        _trace('INSERT ${reservation.id} refused: $exclusionViolation on $noOverlapConstraint');
        throw OverlapRejected(
            '${reservation.room.number} already has a confirmed reservation for these nights.');
      }
      rethrow; // a duplicate id, or anything else: a real fault, not a double booking
    }
  }

  // Returns null when no reservation has that id.
  @override
  Future<Reservation?> find(String id) async {
    final rows = await _db.execute(
        Sql.named('SELECT guest_name, guest_email, room, check_in, check_out, status '
            'FROM reservations WHERE id = @id'),
        parameters: {'id': id});
    if (rows.isEmpty) return null;
    final [guestName, guestEmail, roomNumber, checkIn, checkOut, status] = rows.first;
    final room = _rooms.firstWhere((room) => room.number == roomNumber);
    final reservation = Reservation(id, Guest(guestName as String, guestEmail as String), room,
        DateRange(checkIn as DateTime, checkOut as DateTime));
    if (status == 'Cancelled') reservation.cancel();
    _loaded[reservation] = reservation.status;
    return reservation;
  }

  @override
  Future<int> countConfirmed(Room room, DateRange stay) =>
      _number('SELECT count(*) $confirmedOverlaps', _overlapValues(room, stay));

  // The end of the request: write the status of every loaded reservation that changed.
  Future<void> saveChanges() async {
    for (final MapEntry(key: reservation, value: statusInDatabase) in _loaded.entries) {
      if (reservation.status != statusInDatabase) {
        await _db.execute(Sql.named('UPDATE reservations SET status = @status WHERE id = @id'),
            parameters: {'status': statusName(reservation.status), 'id': reservation.id});
      }
    }
  }

  Map<String, Object> _overlapValues(Room room, DateRange stay) =>
      {'room': room.number, 'checkIn': stay.checkIn, 'checkOut': stay.checkOut};

  Future<int> _number(String sql, Map<String, Object> values) async =>
      (await _db.execute(Sql.named(sql), parameters: values)).first.first as int;
}

// The status as the reservations table writes it: Confirmed or Cancelled.
String statusName(ReservationStatus status) =>
    status == ReservationStatus.confirmed ? 'Confirmed' : 'Cancelled';
