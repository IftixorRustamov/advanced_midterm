// tool/replica_lag.dart
// P12 Step 2, timed: how long after a COMMIT on the primary does the replica have the change?
//
//   dart run tool/replica_lag.dart          (primary HOTEL_DB_PORT, default 5442;
//                                            replica HOTEL_REPLICA_PORT, default 5443)
//
// For each write it reads the primary's WAL position right after COMMIT, then asks the replica
// "have you replayed that far?" in a tight loop and stops the clock when it says yes. That is the
// "time until the replica had the last row" of the slides, measured rather than read off
// pg_stat_replication. The lag_test table is created and dropped again; reservations are untouched.
import 'dart:io';

import 'package:postgres/postgres.dart';

Future<Connection> open(int port) => Connection.open(
    Endpoint(
        host: 'localhost', port: port, database: 'hotel', username: 'hotel', password: 'hotel'),
    settings: const ConnectionSettings(sslMode: SslMode.disable));

// Milliseconds from now until the replica has replayed the primary's current WAL position.
Future<double> untilReplayed(Connection primary, Connection replica) async {
  final lsn = (await primary.execute('SELECT pg_current_wal_lsn()::text')).first.first as String;
  final clock = Stopwatch()..start();
  while (true) {
    final done = await replica.execute(Sql.named('SELECT pg_last_wal_replay_lsn() >= @lsn::pg_lsn'),
        parameters: {'lsn': lsn});
    if (done.first.first == true) return clock.elapsedMicroseconds / 1000;
  }
}

String ms(double value) => '${value.toStringAsFixed(1)} ms';

Future<void> main() async {
  final primary = await open(int.parse(Platform.environment['HOTEL_DB_PORT'] ?? '5442'));
  final replica = await open(int.parse(Platform.environment['HOTEL_REPLICA_PORT'] ?? '5443'));
  await primary.execute('DROP TABLE IF EXISTS lag_test');
  await primary.execute('CREATE TABLE lag_test (id int, note text)');
  await untilReplayed(primary, replica); // the CREATE TABLE has arrived before anything is timed

  print('Single-row writes (one INSERT, autocommit), 20 of them:');
  final singles = <double>[];
  for (var i = 0; i < 20; i++) {
    await primary
        .execute(Sql.named("INSERT INTO lag_test VALUES (@i, 'one')"), parameters: {'i': i});
    singles.add(await untilReplayed(primary, replica));
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
  singles.sort();
  print('  fastest ${ms(singles.first)}, median ${ms(singles[singles.length ~/ 2])}, '
      'slowest ${ms(singles.last)}');

  print('Bursts of 200 000 rows in one statement:');
  for (var run = 1; run <= 3; run++) {
    await primary.execute(
        "INSERT INTO lag_test SELECT g, repeat('x', 100) FROM generate_series(1, 200000) g");
    print('  run $run: the replica had the last row ${ms(await untilReplayed(primary, replica))} '
        'after COMMIT');
    await Future<void>.delayed(const Duration(seconds: 2));
  }

  await primary.execute('DROP TABLE lag_test');
  await primary.close();
  await replica.close();
}
