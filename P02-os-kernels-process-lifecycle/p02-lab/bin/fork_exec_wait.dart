// P02 explicit POSIX fork / exec / wait — Dart port of fork_exec_wait.py.
//
// Linux/macOS only (Windows has no fork; see Worksheet.md, CreateProcess).
// dart:io does not expose fork/exec/waitpid, so this calls libc through
// dart:ffi, the same way Python's os.fork/os.execv/os.waitpid wrap libc.
//
//   parent: fork() -> returns the child's PID
//   child : fork() -> returns 0; then execv("/bin/sh", ...) replaces the
//           program inside the SAME process (the shell prints $$ = same PID)
//   parent: waitpid() blocks until the child exits, then reads its status
//
// CAVEAT (the slides warn about this for multithreaded runtimes): the Dart VM
// is multithreaded and fork() copies only the calling thread. To stay as
// safe as possible the child does nothing but write() a pre-built message
// and execv() pre-built arguments (or _exit(127)). Everything is allocated
// BEFORE fork. Treat this as a teaching demo, not a pattern for real code —
// real Dart code should use Process.start (bin/parent.dart).
//
// Run:  dart run bin/fork_exec_wait.dart

import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

/// Exit code the exec'd program returns (same demonstration value as child).
const int demoExitCode = 7;

final _libc = DynamicLibrary.process();
final _fork = _libc.lookupFunction<Int32 Function(), int Function()>('fork');
final _execv = _libc
    .lookupFunction<
      Int32 Function(Pointer<Uint8>, Pointer<Pointer<Uint8>>),
      int Function(Pointer<Uint8>, Pointer<Pointer<Uint8>>)
    >('execv');
final _waitpid = _libc
    .lookupFunction<
      Int32 Function(Int32, Pointer<Int32>, Int32),
      int Function(int, Pointer<Int32>, int)
    >('waitpid');
final _write = _libc
    .lookupFunction<
      IntPtr Function(Int32, Pointer<Uint8>, IntPtr),
      int Function(int, Pointer<Uint8>, int)
    >('write');
final _exitNow = _libc.lookupFunction<Void Function(Int32), void Function(int)>(
  '_exit',
);
final _malloc = _libc
    .lookupFunction<
      Pointer<Void> Function(IntPtr),
      Pointer<Void> Function(int)
    >('malloc');

Future<void> main() async {
  if (Platform.isWindows) {
    stderr.writeln(
      'fork/exec/wait is POSIX-only. On Windows compare the '
      'supplied trace (Captured-output.md) and label it supplied.',
    );
    exit(2);
  }

  // --- everything the child needs is prepared before fork -----------------
  const shell = '/bin/sh';
  const script =
      r'echo "[child  after exec] now running /bin/sh: pid=$$ ppid=$PPID"; '
      'exit $demoExitCode';
  final argv = _argv([shell, '-c', script]);
  final path = _cString(shell);
  final (preExecMsg, preExecLen) = _bytes(
    '[child  before exec] fork() returned 0 -> I am the child; calling execv($shell)\n',
  );
  final (failMsg, failLen) = _bytes('[child] execv failed -> _exit(127)\n');
  final status = _malloc(4).cast<Int32>();

  print('[parent $pid] calling fork()');
  await stdout.flush(); // nothing buffered may be pending at fork time

  final forkResult = _fork();
  if (forkResult == 0) {
    // ---- child: only write() + execv() (+ _exit on failure) ----
    _write(1, preExecMsg, preExecLen);
    _execv(path, argv); // returns only on failure
    _write(2, failMsg, failLen);
    _exitNow(127);
  }
  if (forkResult < 0) {
    print('[parent $pid] fork() failed');
    exit(1);
  }

  print('[parent $pid] fork() returned $forkResult -> that is the child PID');
  print(
    '[parent $pid] calling waitpid($forkResult) -> parent blocks until the child exits',
  );
  await stdout.flush();

  final reaped = _waitpid(forkResult, status, 0); // blocking system call
  final raw = status.value;
  final exited = (raw & 0x7f) == 0; // WIFEXITED
  final code = (raw >> 8) & 0xff; // WEXITSTATUS
  print(
    '[parent $pid] waitpid returned pid=$reaped, exited normally=$exited, '
    'exit status=$code (child reaped, no zombie left)',
  );
}

Pointer<Uint8> _cString(String s) => _bytes(s).$1;

(Pointer<Uint8>, int) _bytes(String s) {
  final units = utf8.encode(s);
  final p = _malloc(units.length + 1).cast<Uint8>();
  final view = p.asTypedList(units.length + 1);
  view.setAll(0, units);
  view[units.length] = 0;
  return (p, units.length);
}

Pointer<Pointer<Uint8>> _argv(List<String> args) {
  final p = _malloc(
    sizeOf<Pointer<Uint8>>() * (args.length + 1),
  ).cast<Pointer<Uint8>>();
  for (var i = 0; i < args.length; i++) {
    p[i] = _cString(args[i]);
  }
  p[args.length] = nullptr;
  return p;
}
