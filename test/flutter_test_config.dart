import 'dart:async';
import 'dart:io';

/// TEMPORARY CI diagnostic: fails fast instead of hanging the job for hours.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  final watchdog = Timer(const Duration(minutes: 6), () {
    stderr.writeln('YACM-CI watchdog: test process stuck for 6 minutes');
    exit(1);
  });
  try {
    await testMain();
  } finally {
    watchdog.cancel();
  }
}
