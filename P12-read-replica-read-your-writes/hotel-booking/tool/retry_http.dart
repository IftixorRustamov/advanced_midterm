// tool/retry_http.dart
// P11: a client that loses the reply to its booking, and retries - the guest in the tunnel.
//
//   dart run tool/retry_http.dart                       lose the REPLY of the first attempt
//   dart run tool/retry_http.dart --lose request        lose the REQUEST of the first attempt
//   dart run tool/retry_http.dart --body docs/requests/omar-r8.json --key k-1234
//
// Start the app with HOTEL_SLOW_STEP=1 first, so the first booking takes longer than the client is
// willing to wait (500 ms): its reply is "lost" exactly as on a phone that went into a tunnel - the
// server carries on and books, and the client hears nothing.
//
// With --lose request, the first attempt goes to a black hole this tool opens itself (it accepts the
// connection and never answers, so the request never reaches the app). To the client the two cases
// look identical: no answer after 500 ms. Only one of them left a booking behind.
//
// Every attempt carries the same Idempotency-Key, made once when the guest "taps Book". Retries go
// through withBackoff (lib/api_retry.dart): 100 ms ceiling doubling to 3200 ms, full jitter, and a
// 10 s deadline. Only a timeout, a refused connection or a 503 is retried; any other answer is final.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:hotel_booking/api_retry.dart';

final base = 'http://localhost:${Platform.environment['HOTEL_PORT'] ?? '8012'}';
const firstTimeoutMs = 500; // the tunnel: the client gives up on the first answer after 500 ms
const laterTimeoutMs = 5000; // later attempts are given a normal timeout
const deadlineMs = 10000; // the guest stops looking at the spinner after 10 s

String option(List<String> args, String name, String fallback) {
  final at = args.indexOf(name);
  return at >= 0 && at + 1 < args.length ? args[at + 1] : fallback;
}

String newKey() {
  final random = Random.secure();
  return 'k-${List.generate(8, (_) => random.nextInt(16).toRadixString(16)).join()}';
}

Future<void> main(List<String> args) async {
  final body = File(option(args, '--body', 'docs/requests/maya-r7.json')).readAsStringSync().trim();
  final key = option(args, '--key', newKey());
  final loseRequest = option(args, '--lose', 'reply') == 'request';

  // The black hole for --lose request: takes the connection, reads nothing, answers nothing.
  final blackHole = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final held = <Socket>[];
  blackHole.listen(held.add);

  final client = HttpClient();
  final clock = Stopwatch()..start();
  var attempt = 0;
  String at() => '${clock.elapsedMilliseconds.toString().padLeft(5)} ms';

  print('POST /reservations  Idempotency-Key: $key');
  print(body);
  print('');

  Future<(int, String)> once() async {
    attempt++;
    final timeoutMs = attempt == 1 ? firstTimeoutMs : laterTimeoutMs;
    final target = attempt == 1 && loseRequest ? 'http://localhost:${blackHole.port}' : base;
    HttpClientRequest? request;
    try {
      return await () async {
        request = await client.postUrl(Uri.parse('$target/reservations'));
        request!.headers.contentType = ContentType.json;
        request!.headers.set('Idempotency-Key', key);
        request!.write(body);
        final response = await request!.close();
        final text = await response.transform(utf8.decoder).join();
        if (response.statusCode == 503) throw RetryableStatus(response.statusCode, text);
        return (response.statusCode, text);
      }()
          .timeout(Duration(milliseconds: timeoutMs));
    } on TimeoutException {
      request?.abort(); // the client hangs up; whatever the server is doing, it carries on
      print('${at()}  attempt $attempt: no answer after $timeoutMs ms');
      rethrow;
    } on SocketException catch (error) {
      print('${at()}  attempt $attempt: connection failed (${error.message})');
      rethrow;
    } on RetryableStatus catch (error) {
      print('${at()}  attempt $attempt: ${error.statusCode} (overloaded)');
      rethrow;
    }
  }

  try {
    final (status, text) = await withBackoff(once, deadlineMs,
        onRetry: (failure, pause) => print('${at()}  retrying in $pause ms (full jitter)'));
    print('${at()}  attempt $attempt: $status $text');
    print('');
    if (status == 201) {
      print('The guest is told: booked, ${jsonDecode(text)['id']}.');
    } else if (status == 409) {
      print('The guest is told: this room is not available.');
    } else {
      print('The guest is told: $status.');
    }
  } catch (failure) {
    print('');
    print('Gave up at the deadline: $failure');
  } finally {
    client.close(force: true);
    for (final socket in held) {
      socket.destroy();
    }
    await blackHole.close();
  }
}
