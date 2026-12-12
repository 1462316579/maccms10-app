import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'short drama recommendation is an entire player without banner carousel',
    () {
      final source = File('lib/mobile/pages/drama_page.dart')
          .readAsStringSync();

      expect(source, contains('bool get _isFeedMode'));
      expect(source, contains('_selectedCategory == 0 && _keyword.isEmpty'));
      expect(source, contains('_buildFeed(context)'));
      expect(source, contains('_buildCategoryGrid(context)'));
      expect(source, contains('dramaGradient'));
      expect(source, contains('DecoratedBox('));

      final feedStart = source.indexOf(
        'Widget _buildFeed(BuildContext context)',
      );
      final feedEnd = source.indexOf(
        'Widget _buildCategoryGrid(BuildContext context)',
        feedStart,
      );
      expect(feedStart, isNonNegative);
      expect(feedEnd, greaterThan(feedStart));
      final feed = source.substring(feedStart, feedEnd);

      expect(feed, contains('_DramaFeedCard'));
      expect(feed, contains('PageView.builder'));
      expect(feed, contains('scrollDirection: Axis.vertical'));
      expect(feed, isNot(contains('BannerWidget')));
      expect(feed, isNot(contains('_buildCategoryGrid')));
      // 推荐(feed)模式顶部需要分类/推荐切换入口（悬浮覆盖，不替换全屏播放器），并保留搜索入口
      expect(feed, contains('_buildCategoryTabs'));
      expect(feed, contains('_buildTopBar'));

      expect(source, isNot(contains('BannerWidget')));
      expect(source, isNot(contains('BannerModel')));
      expect(source, isNot(contains('AdsManager.instance.bannerAdWidget')));
      expect(source, isNot(contains('_loadBanners')));
      expect(source, isNot(contains('_banners')));
      expect(source, isNot(contains('_loadingBanners')));
      expect(source, isNot(contains("_api.fetchBanners")));

      // This is short drama (mid=13/dramaMid), not the separate 剧集 VideoDetailPage
      // or novel/comic ModuleContentList recommendation page.
      expect(source, contains('AppConfig.dramaMid'));
      expect(source, contains('fetchDramaList'));
      expect(source, isNot(contains('VideoDetailPage')));
      expect(source, isNot(contains('ModuleContentList')));
    },
  );

  test('drama feed card fills the player viewport', () {
    final source = File('lib/mobile/pages/drama_page.dart').readAsStringSync();
    final cardStart = source.indexOf(
      'class _DramaFeedCard extends StatefulWidget',
    );
    expect(cardStart, isNonNegative);
    final buildStart = source.indexOf(
      'Widget build(BuildContext context)',
      cardStart,
    );
    expect(buildStart, isNonNegative);
    final cardBody = source.substring(buildStart);

    expect(cardBody, contains('StackFit.expand'));
    expect(cardBody, contains('SizedBox.expand'));
    expect(cardBody, contains('VideoPlayer'));
  });
}
