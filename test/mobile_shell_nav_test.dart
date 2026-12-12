import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('mobile bottom navigation is black on drama recommendation feed', () {
    final source = File('lib/mobile/pages/mobile_shell.dart')
        .readAsStringSync();
    final navStart = source.indexOf('final isDark =');
    final navEnd = source.indexOf('void _onItemTapped', navStart);
    expect(navStart, isNonNegative);
    expect(navEnd, greaterThan(navStart));
    final nav = source.substring(navStart, navEnd);

    expect(
      nav,
      contains("final isDramaFeed = _selectedTab == '短剧' && _isDramaFeedMode;"),
    );
    expect(nav, contains("isDramaFeed ? Colors.black : Colors.transparent"));
    expect(nav, contains('color: navBg'));
    expect(nav, contains('backgroundColor: navBg'));
    expect(nav, contains('boxShadow: const []'));
  });
}
