import 'dart:async';
import 'dart:io';

/// TEMPORARY CI diagnostic: kill a stuck run instead of waiting for the
/// 6-hour job limit. Removed before merge.
///
/// Note: [testMain] only *registers* the tests and returns immediately, so the
/// watchdog must NOT be cancelled after it returns (that is why the previous
/// attempt never fired).
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  Timer(const Duration(minutes: 4), () {
    stderr.writeln('YACM-CI watchdog: stuck for 4 minutes, exiting');
    exit(1);
  });
  Timer.periodic(const Duration(seconds: 20), (Timer _) {
    stderr.writeln('YACM-CI beat: ${DateTime.now().toUtc().toIso8601String()}');
  });
  // Backstop for a synchronous block inside the isolate (a Timer cannot fire
  // there): a detached child kills this process no matter what.
  try {
    final helper = await Process.start(
      'sh',
      <String>[
        '-c',
        r'sleep 250; kill -9 "$1" 2>/dev/null || true',
        'yacm-watchdog',
        '$pid',
      ],
      mode: ProcessStartMode.detached,
    );
    helper.exitCode.ignore();
  } catch (e) {
    stderr.writeln('YACM-CI watchdog: cannot start helper ($e)');
  }
  await testMain();
}
