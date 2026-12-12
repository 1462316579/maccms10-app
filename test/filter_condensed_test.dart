import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'module content filter uses inline plain-text rows (no sheet trigger)',
    () {
      final source = File('lib/mobile/pages/module_content_list.dart')
          .readAsStringSync();

      // Inline rows on light background, no filter sheet/button.
      expect(source, contains('Widget _buildExtendSelector()'));
      expect(source, isNot(contains("Text('筛选')")));
      expect(source, isNot(contains('openFilterSheet')));
      expect(source, isNot(contains("'全部筛选'")));

      // Selected: light blue rounded rect bg + blue text; unselected: dark gray, no bg.
      expect(source, contains('const selectedColor = Color(0xFF2F7BFF);'));
      expect(source, contains('const selectedBg = Color(0xFFEAF2FF);'));
      expect(source, contains('const unselectedColor = Color(0xFF333333);'));
      expect(
        source,
        contains("color: selected ? selectedBg : Colors.transparent,"),
      );

      // Pure text tags, no capsule border; left-aligned rows with spacing.
      expect(source, contains('BorderRadius.circular(6)'));
      expect(source, contains('padding: const EdgeInsets.only(right: 14)'));
      expect(source, contains('padding: const EdgeInsets.only(bottom: 10)'));

      // Overflow clipped at screen edge (no wrap/scroll hint).
      expect(source, contains('ClipRect('));
      expect(source, contains('NeverScrollableScrollPhysics()'));
      expect(source, contains('scrollDirection: Axis.horizontal,'));

      // Still supports filtering/sort.
      expect(source, contains("final isComic = widget.mid == 12;"));
      expect(source, contains("'new': '最新'"));
      expect(source, contains("'hot': '最热'"));
      expect(source, contains('_selectedSort = e.key;'));
      expect(source, contains("_load(refresh: true);"));
    },
  );

  test('classify filter uses inline plain-text rows with same style', () {
    final source = File('lib/mobile/reference/page/models/classify.dart')
        .readAsStringSync();

    expect(source, contains('const selectedColor = Color(0xFF2F7BFF);'));
    expect(source, contains('const selectedBg = Color(0xFFEAF2FF);'));
    expect(source, contains('const unselectedColor = Color(0xFF333333);'));
    expect(source, contains('ClipRect('));
    expect(source, contains('NeverScrollableScrollPhysics()'));
  });
}
