/// Application-wide constants for Mangrin `0.4.1-beta` (build 25).
class AppConstants {
  const AppConstants._();

  static const String appName = 'Mangrin';
  static const String appId = 'manga.grin';
  static const String appVersion = '0.4.1-beta';
  static const int buildNumber = 25;
  static const String userAgent = 'Mangrin/0.4.1-beta (Android; Flutter)';

  static const String anilistGraphqlUrl = 'https://graphql.anilist.co';
  static const String anilistAuthUrl =
      'https://anilist.co/api/v2/oauth/authorize';
  static const String anilistRedirectScheme = 'mangrin';
  static const String anilistRedirectUri = 'mangrin://auth/anilist';
  static const String anilistDefaultClientId = '60588';

  static const String malNewsRssUrl = 'https://myanimelist.net/rss/news.xml';
  static const String malFeaturedRssUrl =
      'https://myanimelist.net/rss/featured.xml';
  static const String malTopMangaUrl = 'https://myanimelist.net/topmanga.php';
  static const String malSearchPrefixUrl =
      'https://myanimelist.net/search/prefix.json';

  // Google Drive single-file Mahomi bundle (public Viewer share link).
  static const String mahomiBundleDriveFileId =
      '1zRJ99nWT2T4hpbkJnJwyw9gSMPzJkWB8';
  static const String mahomiBundleResourceKey = '';
  static const Duration mahomiBundleCheckInterval = Duration(minutes: 2);

  // Google Drive single-file Mangrin APK (public Viewer share link).
  static const String appUpdateDriveFileId =
      '1ZWaNjR9k8SwiNJpFU_r8zzcijtARnv_u';
  static const String appUpdateDriveUrl =
      'https://drive.google.com/file/d/1ZWaNjR9k8SwiNJpFU_r8zzcijtARnv_u/view?usp=drivesdk';
  static const Duration appUpdateCheckInterval = Duration(hours: 6);

  static const String libraryStorageKey = 'mangrin_library_v1';
  static const String libraryRecoveryKey = 'mangrin_library_recovery_v1';
  static const String customCategoriesKey = 'mangrin_custom_categories_v1';
  static const String themeStorageKey = 'mangrin_theme_mode_v1';
  static const String profileStorageKey = 'mangrin_profile_v1';
  static const String settingsStorageKey = 'mangrin_settings_v1';
  static const String homeCacheStorageKey = 'mangrin_home_cache_v1';
  static const String newsCacheStorageKey = 'mangrin_news_cache_v1';
  static const String newsCacheUpdatedAtKey =
      'mangrin_news_cache_updated_at_v1';
  static const String anilistAuthStorageKey = 'mangrin_anilist_auth_v1';
  static const String seenStoriesStorageKey = 'mangrin_seen_stories_v1';
  static const String genresCacheStorageKey = 'mangrin_genres_tags_v1';
  static const String extensionSettingsKey = 'mangrin_ext_settings_v1';
  static const String updateEventsStorageKey = 'mangrin_update_events_v1';
  static const String historyStorageKey = 'mangrin_history_v1';
  static const String personalizationStorageKey = 'mangrin_personalization_v1';
  static const String persEventsStorageKey = 'mangrin_pers_interaction_events_v1';
  static const String persCandidatesStorageKey = 'mangrin_pers_candidate_pool_v1';
  static const String persModelStateStorageKey = 'mangrin_pers_user_model_state_v1';
  static const String persRankedCacheStorageKey = 'mangrin_pers_ranked_feed_cache_v1';
  static const String persMetaStorageKey = 'mangrin_pers_meta_v1';
  static const String forYouFeedCacheKey = 'mangrin_for_you_feed_cache_v1';
  static const String trailerCacheStorageKey = 'mangrin_trailer_cache_v2';
  static const String chapterReleaseStateStorageKey =
      'mangrin_chapter_release_state_v1';

  // Decentralized Nostr voting (NIP-73 / custom kind 31700 with kind 17 fallback).
  static const List<String> defaultNostrRelays = [
    'wss://relay.damus.io',
    'wss://nos.lol',
    'wss://relay.snort.social',
  ];
  static const String nostrPrivateKeyStorageKey = 'mangrin_nostr_privkey_v1';
  static const String nostrVoteCacheStorageKey = 'mangrin_nostr_vote_cache_v1';
  static const String nostrLocalVotesStorageKey = 'mangrin_nostr_local_votes_v1';
  static const String nostrRelaysStorageKey = 'mangrin_nostr_relays_v1';
  static const int nostrVoteKind = 31700;
  static const int nostrVoteFallbackKind = 17;
  static const int nostrVoteDeleteKind = 5;
  static const String nostrVoteTag = 'mangrin-vote';
  static const int nostrVotePowBits = 8;
}
