import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'no raw numeric BorderRadius.circular calls outside lib/ui/core/theme/',
    () {
      final libDir = Directory('lib');
      expect(libDir.existsSync(), isTrue);

      final rawRadiusPattern = RegExp(r'BorderRadius\.circular\(\s*\d');
      final violations = <String>[];

      for (final entity in libDir.listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final normalizedPath = entity.path.replaceAll('\\', '/');
        if (normalizedPath.startsWith('lib/ui/core/theme/')) continue;

        final lines = entity.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          if (rawRadiusPattern.hasMatch(lines[i])) {
            violations.add('$normalizedPath:${i + 1}: ${lines[i].trim()}');
          }
        }
      }

      expect(
        violations,
        isEmpty,
        reason:
            'Use AppRadius tokens instead of raw numeric BorderRadius.circular(...) calls:\n${violations.join('\n')}',
      );
    },
  );
}
