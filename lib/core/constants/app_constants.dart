/// Application-wide constants for Mangrin `0.0.1-alpha`.
class AppConstants {
  const AppConstants._();

  static const String appName = 'Mangrin';
  static const String appVersion = '0.0.2-alpha';
  static const String userAgent = 'Mangrin/0.0.1-alpha (Android; Flutter)';

  static const String anilistGraphqlUrl = 'https://graphql.anilist.co';
  static const String malNewsRssUrl = 'https://myanimelist.net/rss/news.xml';
  static const String malFeaturedRssUrl =
      'https://myanimelist.net/rss/featured.xml';

  static const String libraryStorageKey = 'mangrin_library_v1';
  static const String customCategoriesKey = 'mangrin_custom_categories_v1';
  static const String themeStorageKey = 'mangrin_theme_mode_v1';
  static const String profileStorageKey = 'mangrin_profile_v1';
  static const String settingsStorageKey = 'mangrin_settings_v1';
  static const String homeCacheStorageKey = 'mangrin_home_cache_v1';
  static const String newsCacheStorageKey = 'mangrin_news_cache_v1';
}
