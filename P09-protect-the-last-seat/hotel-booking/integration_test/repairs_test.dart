// integration_test/repairs_test.dart
// P09 repairs: every repair, tested against the real PostgreSQL with two bookings at the same moment.
// Not part of the 19 checks (they need no database); run it on its own with the database up:
//
//   docker compose up -d
//   dart test integration_test
//
// Each test builds two "instances" of the app's booking path - two BookingServices, each with its
// own PostgreSQL store and its own in-process locks, sharing one database - and sends Maya to one
// and Omar to the other while Maya is still in the gap. It EMPTIES the reservations table, and puts
// the database back the way P09 leaves it (constraint on, no guard table) at the end.
import 'package:hotel_booking/notifications/src/email.dart';
import 'package:hotel_booking/reservations/reservations.dart';
import 'package:hotel_booking/reservations/src/postgres_store.dart';
import 'package:hotel_booking/rooms/rooms.dart';
import 'package:postgres/postgres.dart' hide DateRange;
import 'package:test/test.dart';

const constraintSql = 'ALTER TABLE reservations ADD CONSTRAINT reservations_no_overlap '
    "EXCLUDE USING gist (room WITH =, daterange(check_in, check_out, '[)') WITH &&) "
    "WHERE (status = 'Confirmed')";

final rooms = [Room('R7', 'Standard'), Room('R8', 'Deluxe')];
final stay = DateRange(DateTime.utc(2026, 11, 12), DateTime.utc(2026, 11, 14));

late Pool<void> pool;

Future<void> prepare(Repair repair) async {
  await pool.execute('CREATE TABLE IF NOT EXISTS room_booking_guard '
      '(room text PRIMARY KEY, version integer NOT NULL DEFAULT 0)');
  await pool.execute("INSERT INTO room_booking_guard (room) VALUES ('R7'), ('R8') "
      'ON CONFLICT (room) DO NOTHING');
  await pool.execute('UPDATE room_booking_guard SET version = 0');
  await pool.execute('TRUNCATE reservations');
  await pool.execute('ALTER TABLE reservations DROP CONSTRAINT IF EXISTS reservations_no_overlap');
  if (repair == Repair.constraint) await pool.execute(constraintSql);
}

// Two instances race for R7 12-14 Nov; returns both answers and the Confirmed rows left behind.
Future<({List<String> answers, int confirmed})> race(Repair repair, {required bool twoInstances}) async {
  final locksA = RoomLocks();
  final locksB = twoInstances ? RoomLocks() : locksA;
  BookingService service(RoomLocks locks) => BookingService(
      rooms, PostgresReservationStore(pool, rooms, repair: repair, locks: locks), EmailNotificationSender(),
      slowStep: const Duration(milliseconds: 300));

  final answers = await Future.wait([
    service(locksA).reserve(Guest('Maya', 'maya@example.com'), rooms[0], stay),
    Future<void>.delayed(const Duration(milliseconds: 100)).then(
        (_) => service(locksB).reserve(Guest('Omar', 'omar@example.com'), rooms[0], stay)),
  ]);
  final confirmed = await PostgresReservationStore(pool, rooms).countConfirmed(rooms[0], stay);
  return (answers: [for (final answer in answers) answer.outcome], confirmed: confirmed);
}

void main() {
  setUpAll(() {
    pool = Pool.withEndpoints([
      Endpoint(host: 'localhost', port: 5439, database: 'hotel', username: 'hotel', password: 'hotel')
    ], settings: PoolSettings(sslMode: SslMode.disable, maxConnectionCount: 10));
  });

  tearDownAll(() async {
    await pool.execute('TRUNCATE reservations');
    await pool.execute('ALTER TABLE reservations DROP CONSTRAINT IF EXISTS reservations_no_overlap');
    await pool.execute(constraintSql);
    await pool.execute('DROP TABLE IF EXISTS room_booking_guard');
    await pool.close();
  });

  test('without a repair the room is double-booked (the bug, reproduced)', () async {
    await prepare(Repair.none);
    final result = await race(Repair.none, twoInstances: true);
    expect(result.answers, ['Accepted', 'Accepted']);
    expect(result.confirmed, 2);
  });

  test('in-process lock: one booking inside one instance', () async {
    await prepare(Repair.inProcessLock);
    final result = await race(Repair.inProcessLock, twoInstances: false);
    expect(result.answers, ['Accepted', 'Unavailable']);
    expect(result.confirmed, 1);
  });

  test('in-process lock: two instances double-book again (Step 4)', () async {
    await prepare(Repair.inProcessLock);
    final result = await race(Repair.inProcessLock, twoInstances: true);
    expect(result.confirmed, 2, reason: 'each process has its own lock');
  });

  for (final repair in [Repair.forUpdate, Repair.optimistic, Repair.serializable, Repair.constraint]) {
    test('${repair.label}: exactly one booking across two instances', () async {
      await prepare(repair);
      final result = await race(repair, twoInstances: true);
      expect(result.answers, ['Accepted', 'Unavailable']);
      expect(result.confirmed, 1);
    });
  }

  test('constraint: a direct INSERT that bypasses every pre-check is refused with 23P01', () async {
    await prepare(Repair.constraint);
    await race(Repair.constraint, twoInstances: true);
    await expectLater(
        pool.execute("INSERT INTO reservations VALUES ('R999', 'Direct Insert', 'direct@example.com', "
            "'R7', '2026-11-13', '2026-11-15', 'Confirmed')"),
        throwsA(isA<ServerException>()
            .having((error) => error.code, 'code', '23P01')
            .having((error) => error.constraintName, 'constraint', 'reservations_no_overlap')));
  });
}
