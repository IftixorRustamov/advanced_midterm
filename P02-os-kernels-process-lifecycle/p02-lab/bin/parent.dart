// P02 lab parent — Dart port of the course's parent.py.
//
// Python original (core idea from the slides):
//     child = subprocess.Popen([sys.executable, "-u", child_path])
//     exit_code = child.wait()
//     print("Child exit code:", exit_code)
//
// Dart equivalent:
//     Process.start(Platform.resolvedExecutable, [childPath],
//                   mode: ProcessStartMode.inheritStdio)   ~ Popen, same runtime
//     await child.exitCode                                ~ child.wait()
//
// inheritStdio = the child shares this terminal's stdin/stdout/stderr, like
// Popen with no redirection, so you type Enter straight into the child.
//
// Run from the p02-lab folder:   dart run bin/parent.dart
// Options forwarded to the child: --busy-seconds N  (keep the child running
// its calculation for N seconds so `ps` can sample state R)

import 'dart:ffi';
import 'dart:io';

Future<void> main(List<String> args) async {
  final childPath = File.fromUri(
    Platform.script.resolve('child.dart'),
  ).absolute.path;
  final runtime = Platform.resolvedExecutable; // same Dart runtime as us

  _say(
    'started: pid=$pid ppid=${parentPid() ?? 'unavailable'} '
    'platform=${Platform.operatingSystem}',
  );
  _say('starting child: $runtime $childPath ${args.join(' ')}'.trimRight());

  final Process child;
  try {
    child = await Process.start(
      runtime,
      [childPath, ...args], // a list of arguments: no shell parsing
      mode: ProcessStartMode.inheritStdio,
    );
  } on ProcessException catch (e) {
    _say('could not start child: ${e.message} (errno ${e.errorCode})');
    exit(1);
  }

  _say(
    'child started: child pid=${child.pid}. '
    'Parent now waits for the child to exit (blocked, not using CPU).',
  );

  // Blocking wait for completion: the parent continues only after the child
  // has terminated and its exit status is available (on POSIX the runtime
  // also reaps it, so no zombie is left behind).
  final exitCode = await child.exitCode;

  _say('wait finished: child ${child.pid} has terminated');
  print('Child exit code: $exitCode');
}

/// dart:io has no PPID API; ask libc getppid() via FFI on POSIX.
int? parentPid() {
  if (Platform.isWindows) return null;
  try {
    return DynamicLibrary.process()
        .lookupFunction<Int32 Function(), int Function()>('getppid')();
  } catch (_) {
    return null;
  }
}

void _say(String message) {
  final t = DateTime.now().toIso8601String().substring(11, 23);
  stdout.writeln('[parent $pid $t] $message');
}
