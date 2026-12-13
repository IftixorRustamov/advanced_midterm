// bin/main.dart
// P09 · Hotel booking: the P08 API, with the booking rule protected under concurrency.
// dart run bin/main.dart          -> the API on http://localhost:8009 (first: docker compose up -d)
// dart run bin/main.dart --demo   -> the P06 demo, with the data in lists
// dart run bin/main.dart --race   -> two guests book the same room at the same moment
//
// This folder's ports (the slides use 5432, 6379 and 5080): PostgreSQL 5439, Redis 6390, the API 8009.
// HOTEL_DB_PORT, HOTEL_REDIS_PORT and HOTEL_PORT override them.
//
// P09 repairs: HOTEL_REPAIR=none|in-process-lock|for-update|optimistic|serializable|constraint picks
// which repair guards the booking (default: constraint, the one P09 keeps). HOTEL_TRACE=1 prints
// every booking statement with its time. tool/compare_repairs.dart uses both.
import 'dart:async';
import 'dart:io';

import 'package:hotel_booking/api.dart';
import 'package:hotel_booking/api_cache.dart';
import 'package:hotel_booking/notifications/src/email.dart';
import 'package:hotel_booking/reservations/reservations.dart';
import 'package:hotel_booking/reservations/src/postgres_store.dart';
import 'package:hotel_booking/reservations/src/store.dart';
import 'package:hotel_booking/rooms/rooms.dart';
import 'package:hotel_booking/rooms/src/catalog.dart';
import 'package:hotel_booking/rooms/src/postgres_catalog.dart';
import 'package:postgres/postgres.dart' show Endpoint, Pool, PoolSettings, SslMode;
import 'package:redis/redis.dart' show RedisConnection;
import 'package:shelf/shelf_io.dart';

final r7 = Room('R7', 'Standard');
final r8 = Room('R8', 'Deluxe');
final maya = Guest('Maya', 'maya@example.com');
final omar = Guest('Omar', 'omar@example.com');
final nora = Guest('Nora', 'nora@example.com');

// The wiring: the only app code that imports the src/ files of the modules.
final catalog = InMemoryRoomCatalog([r7, r8]);

DateRange nov(int checkIn, int checkOut) =>
    DateRange(DateTime.utc(2026, 11, checkIn), DateTime.utc(2026, 11, checkOut));

String names(List<Room> rooms) => rooms.map((room) => room.number).join(', ');

// Dart prints booleans as true/false; the course output says True, so the demo spells it out.
String boolText(bool value) => value ? 'True' : 'False';

Future<void> main(List<String> args) async {
  if (args.contains('--race')) {
    await runRace();
  } else if (args.contains('--demo')) {
    await runDemo();
  } else {
    await runApi();
  }
}

Future<void> runApi() async {
  // The wiring for the web app: PostgreSQL and Redis from docker-compose.yml
  // (HOTEL_DB_PORT and HOTEL_REDIS_PORT only if 5439 or 6390 is taken).
  final port = int.parse(Platform.environment['HOTEL_DB_PORT'] ?? '5439');
  // P09 repairs: ten connections instead of the package's default of one. With one, a repair that
  // holds a transaction open (for-update, optimistic, serializable) would make the second request
  // wait for a free connection instead of at the lock being measured.
  final pool = Pool.withEndpoints([
    Endpoint(host: 'localhost', port: port, database: 'hotel', username: 'hotel', password: 'hotel')
  ], settings: PoolSettings(sslMode: SslMode.disable, maxConnectionCount: 10));
  final rooms = await PostgresRoomCatalog(pool).all();
  final repair = Repair.parse(Platform.environment['HOTEL_REPAIR']);
  await checkSchemaFor(repair, pool);
  // One set of in-process locks for this whole process (used only by in-process-lock).
  final locks = RoomLocks();
  final email = EmailNotificationSender();
  final stats = Stats();
  final redisPort = int.parse(Platform.environment['HOTEL_REDIS_PORT'] ?? '6390');
  // One connection for the whole app; connecting stops here if Redis is not running.
  final redis = await RedisConnection().connect('localhost', redisPort);
  final cache = AvailabilityCache(RedisKeyValueStore(redis));
  // Step 1 widens the gap between the check and the save, so the race happens on every run.
  final slowStep =
      Duration(milliseconds: (double.parse(Platform.environment['HOTEL_SLOW_STEP'] ?? '0') * 1000).round());

  // One request: a fresh store, counted for GET /stats; save what changed at the end.
  Future<T> unitOfWork<T>(FutureOr<T> Function(BookingService service) work) async {
    final store = PostgresReservationStore(pool, rooms, repair: repair, locks: locks);
    final result = await work(
        BookingService(rooms, CountingReservationStore(store, stats), email, slowStep: slowStep));
    await store.saveChanges();
    return result;
  }

  // Step 4 starts a second instance with HOTEL_PORT=8010, against the same database.
  final apiPort = int.parse(Platform.environment['HOTEL_PORT'] ?? '8009');
  await serve(createApi(rooms, unitOfWork, stats, cache), 'localhost', apiPort);
  print('Listening on http://localhost:$apiPort  (repair: ${repair.label})');
}

// P09 repairs: say plainly when the database does not match the chosen repair, instead of
// measuring something else by accident.
Future<void> checkSchemaFor(Repair repair, Pool<void> pool) async {
  final guard = (await pool.execute("SELECT to_regclass('room_booking_guard') IS NOT NULL")).first.first;
  final constraint = (await pool.execute(
          "SELECT count(*) FROM pg_constraint WHERE conname = 'reservations_no_overlap'"))
      .first
      .first as int;
  if (repair.needsGuardRow && guard != true) {
    stderr.writeln('HOTEL_REPAIR=${repair.label} needs the guard table: run db/repairs.sql first.');
    exit(1);
  }
  if (repair != Repair.constraint && constraint > 0) {
    print('Note: reservations_no_overlap is still on, so the constraint protects this run too.');
  }
  if (repair == Repair.constraint && constraint == 0) {
    print('Warning: HOTEL_REPAIR=constraint, but reservations_no_overlap is not in the database.');
  }
}

Future<void> runDemo() async {
  final store = InMemoryReservationStore();
  final email = EmailNotificationSender();
  final service = BookingService(catalog.all(), store, email);

  print('Free rooms 12-14 Nov: ${names(await service.findFreeRooms(nov(12, 14)))}');
  print('Maya books R7 12-14 Nov: ${await service.reserve(maya, r7, nov(12, 14))}');
  print('Omar books R7 13-15 Nov: ${await service.reserve(omar, r7, nov(13, 15))}');
  print('Nora books R7 14-16 Nov: ${await service.reserve(nora, r7, nov(14, 16))}');
  print('Omar books R8 15-15 Nov: ${await service.reserve(omar, r8, nov(15, 15))}');
  print('Free rooms 12-14 Nov: ${names(await service.findFreeRooms(nov(12, 14)))}');
  print('Maya cancels R101: ${boolText(await service.cancel('R101'))}');
  print('Free rooms 12-14 Nov: ${names(await service.findFreeRooms(nov(12, 14)))}');
  print('Confirmation emails sent: ${email.sent}');
}

Future<void> runRace() async {
  final store = InMemoryReservationStore();
  // Each request now spends half a second between checking and saving.
  final service = BookingService(
    catalog.all(),
    store,
    EmailNotificationSender(),
    slowStep: const Duration(milliseconds: 500),
  );
  final stay = nov(12, 14);

  print('Maya and Omar both book R7 for 12-14 Nov at the same moment...');
  final mayaRequest = service.reserve(maya, r7, stay);
  // Omar clicks a moment after Maya
  await Future<void>.delayed(const Duration(milliseconds: 100));
  final omarRequest = service.reserve(omar, r7, stay);
  final results = await Future.wait([mayaRequest, omarRequest]);

  print('Maya: ${results[0]}');
  print('Omar: ${results[1]}');
  final confirmed = store.countConfirmed(r7, stay);
  print('Confirmed reservations for R7 on 12-14 Nov: $confirmed');
  print(
    confirmed > 1
        ? 'Double booking! Both requests checked before either one saved.'
        : 'Only one guest has R7.',
  );
}
