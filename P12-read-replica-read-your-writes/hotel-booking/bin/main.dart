// bin/main.dart
// P12 · Hotel booking: the P11 app, with a read replica and read-your-writes.
// dart run bin/main.dart          -> the API on http://localhost:8012 (first: docker compose up -d)
// dart run bin/main.dart --demo   -> the P06 demo, with the data in lists
// dart run bin/main.dart --race   -> two guests book the same room at the same moment
//
// Midterm folder: the defaults are this folder's ports (primary 5442, replica 5443, Redis 6393,
// HTTP 8012) instead of the slides' 5432, 5433, 6379 and 5080, so it runs next to the other
// practice folders.
import 'dart:async';
import 'dart:io';

import 'package:hotel_booking/api.dart';
import 'package:hotel_booking/api_cache.dart';
import 'package:hotel_booking/api_reads.dart';
import 'package:hotel_booking/notifications/src/email.dart';
import 'package:hotel_booking/notifications/src/queued.dart';
import 'package:hotel_booking/reservations/reservations.dart';
import 'package:hotel_booking/reservations/src/postgres_idempotency_store.dart';
import 'package:hotel_booking/reservations/src/postgres_store.dart';
import 'package:hotel_booking/reservations/src/store.dart';
import 'package:hotel_booking/rooms/rooms.dart';
import 'package:hotel_booking/rooms/src/catalog.dart';
import 'package:hotel_booking/rooms/src/postgres_catalog.dart';
import 'package:postgres/postgres.dart'
    show Endpoint, PgException, Pool, PoolSettings, Session, SslMode;
import 'package:redis/redis.dart' show RedisConnection;
import 'package:shelf/shelf.dart' show Response;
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
  // (HOTEL_DB_PORT, HOTEL_REPLICA_PORT and HOTEL_REDIS_PORT only if 5442, 5443 or 6393 is taken).
  final port = int.parse(Platform.environment['HOTEL_DB_PORT'] ?? '5442');
  final pool = Pool.withEndpoints([
    Endpoint(host: 'localhost', port: port, database: 'hotel', username: 'hotel', password: 'hotel')
  ], settings: PoolSettings(sslMode: SslMode.disable));
  final rooms = await PostgresRoomCatalog(pool).all();
  // P10: the mail server is slow, and the booking no longer waits for it. HOTEL_EMAIL_SECONDS
  // makes the sender as slow as a real one; the queue is what keeps that out of the request.
  final email = EmailNotificationSender(
      sendSeconds: double.parse(Platform.environment['HOTEL_EMAIL_SECONDS'] ?? '0'));
  final notifications = QueuedNotificationSender(
    email,
    capacity: int.parse(Platform.environment['HOTEL_QUEUE_CAPACITY'] ?? '10'),
    workers: int.parse(Platform.environment['HOTEL_WORKERS'] ?? '1'),
  );
  final stats = Stats();
  final redisPort = int.parse(Platform.environment['HOTEL_REDIS_PORT'] ?? '6393');
  // One connection for the whole app; connecting stops here if Redis is not running.
  final redis = await RedisConnection().connect('localhost', redisPort);
  final cache = AvailabilityCache(RedisKeyValueStore(redis));
  // P09 Step 1 widens the gap between the check and the save, so the race happens on every run.
  final slowStep = Duration(
      milliseconds: (double.parse(Platform.environment['HOTEL_SLOW_STEP'] ?? '0') * 1000).round());

  // One request: a fresh store, counted for GET /stats; save what changed at the end. P11 wraps it
  // in one transaction on one pooled connection, shared by the reservations and the idempotency
  // keys, and commits only when the answer is 2xx - so a refused booking leaves no key behind, and
  // a crash midway leaves neither the key nor the booking. runTx rolls back by itself when the work
  // throws.
  //
  // The pool has one connection, and a transaction keeps it until the end, so requests to this
  // instance take turns: a second request waits for the first one's COMMIT or ROLLBACK. A second
  // attempt with the same key therefore meets the first one's committed key, never a half-made one.
  Future<Response> unitOfWork(
          FutureOr<Response> Function(BookingService service, IdempotencyStore keys) work) =>
      pool.runTx((transaction) async {
        final store = PostgresReservationStore(transaction, rooms);
        final keys = PostgresIdempotencyStore(transaction);
        final answer = await work(
            BookingService(rooms, CountingReservationStore(store, stats), notifications,
                slowStep: slowStep),
            keys);
        await store.saveChanges();
        if (answer.statusCode < 200 || answer.statusCode >= 300) await transaction.rollback();
        return answer;
      });

  // P12: the same tables on the replica, through a second pool: one pool is one database. It
  // connects on the first read, not now, so the app starts even while the replica is down.
  final replicaPort = int.parse(Platform.environment['HOTEL_REPLICA_PORT'] ?? '5443');
  final replica = Pool.withEndpoints([
    Endpoint(
        host: 'localhost',
        port: replicaPort,
        database: 'hotel',
        username: 'hotel',
        password: 'hotel')
  ], settings: PoolSettings(sslMode: SslMode.disable, connectTimeout: const Duration(seconds: 1)));
  // P12: how long a guest's own reads stay on the primary after she writes. It must be far longer
  // than the lag you measured in Step 2; HOTEL_READ_YOUR_WRITES_SECONDS changes it.
  final ownWrites = ReadYourWrites(DateTime.now,
      Duration(seconds: int.parse(Platform.environment['HOTEL_READ_YOUR_WRITES_SECONDS'] ?? '5')));

  // P12: one read, on the database the API asked for. No transaction and nothing to save: a read
  // changes nothing, so the store is given the pool itself, and each query borrows a connection and
  // hands it straight back.
  Future<Response> readOn(
          Session database, FutureOr<Response> Function(BookingService service) work) async =>
      work(BookingService(
          rooms,
          CountingReservationStore(PostgresReservationStore(database, rooms), stats),
          notifications));

  // If the replica fails to answer - stopped, restarting, refusing connections - the read is asked
  // again on the primary, which always has the answer, and Hotel-Read-From says so.
  Future<ReadAnswer> reads(
      ReadFrom wanted, FutureOr<Response> Function(BookingService service) work) async {
    if (wanted == ReadFrom.replica) {
      try {
        return ReadAnswer(await readOn(replica, work), ReadFrom.replica);
      } catch (error) {
        if (!cameFromPostgres(error)) rethrow;
        final reason = error is PgException ? error.message : '$error';
        print('The replica did not answer ($reason); reading from the primary.');
      }
    }
    return ReadAnswer(await readOn(pool, work), ReadFrom.primary);
  }

  // P11: keys are kept 24 hours - far longer than any client keeps retrying - and then deleted, so
  // the table does not grow for ever. Deleting them sooner would turn a late retry into a new
  // booking. Checked once at start and then every hour.
  Future<void> forgetOldKeys() async {
    final deleted = await pool
        .execute("DELETE FROM idempotency_keys WHERE created_at < now() - interval '24 hours'");
    if (deleted.affectedRows > 0) {
      print('Deleted ${deleted.affectedRows} idempotency keys older than 24 h.');
    }
  }

  await forgetOldKeys();
  Timer.periodic(const Duration(hours: 1), (_) => forgetOldKeys());

  // P09 Step 4 starts a second instance with HOTEL_PORT=8022, against the same database.
  final apiPort = int.parse(Platform.environment['HOTEL_PORT'] ?? '8012');
  // P10 Step 6: drain the queue before the worker stops, so a polite shutdown owes nobody an
  // email. Nothing here helps with a killed process: see docs/queue-trace.md.
  ProcessSignal.sigint.watch().listen((_) async {
    print('Draining the notification queue...');
    await notifications.close(drain: true);
    final left = notifications.counts();
    print('Notification worker stopped. '
        'accepted=${left.accepted} completed=${left.completed} queued=${left.queued}');
    exit(0);
  });

  await serve(
      createApi(rooms, unitOfWork, reads, ownWrites, stats, cache,
          notificationCounts: notifications.counts),
      'localhost',
      apiPort);
  print('Listening on http://localhost:$apiPort');
}

// P12: an error that means "that database did not answer" - it is stopped, restarting or refusing
// connections - rather than a bug in the read. Only these send a read on to the primary.
bool cameFromPostgres(Object error) =>
    error is PgException || error is SocketException || error is TimeoutException;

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
