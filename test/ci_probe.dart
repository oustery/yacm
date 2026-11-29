import 'dart:io';

/// TEMPORARY CI diagnostic helper (removed before merge).
void probeSuite(String name) {
  stderr.writeln('YACM-CI start: $name');
}

void probeDone(String name) {
  stderr.writeln('YACM-CI done: $name');
}
