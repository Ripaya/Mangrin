import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/constants/app_constants.dart';
import '../models/media_format.dart';
import '../models/media_item.dart';
import '../models/publishing_status.dart';
import '../models/reading_status.dart';
import '../models/tracked_entry.dart';
import '../services/chapter_download_service.dart';
import '../services/stack_content_cache.dart';

/// Local-first reading tracker repository persisted via SharedPreferences.
class LibraryRepository extends ChangeNotifier {
  LibraryRepository({
    this._prefs,
    this._onRemoveDownloads,
  });

  SharedPreferences? _prefs;
  final Future<void> Function(String mediaId)? _onRemoveDownloads;
  Future<void>? _persistInFlight;
  bool _persistDirty = false;
  static const String _defaultPileRemovedKey = 'mangrin_default_pile_removed_v1';

  List<TrackedEntry> _entries = [];
  List<String> _customCategories = [];
  bool _defaultPileRemoved = false;
  ThemeMode _themeMode = ThemeMode.system;
  bool _isLoaded = false;

  /// All titles saved to the user's Stack (`inStack == true`).
  List<TrackedEntry> get entries =>
      List.unmodifiable(_entries.where((e) => e.inStack));

  /// Every stored record including non-Stack control states (source overrides,
  /// language, scanlator, downloads, read history, notes, etc.).
  List<TrackedEntry> get allRecords => List.unmodifiable(_entries);

  List<String> get customCategories => List.unmodifiable(_customCategories);
  ThemeMode get themeMode => _themeMode;
  bool get isLoaded => _isLoaded;

  List<TrackedEntry> get releasingEntries => entries
      .where(
        (e) =>
            e.media.publishingStatus == PublishingStatus.releasing &&
            e.status != ReadingStatus.dropped &&
            e.status != ReadingStatus.completed,
      )
      .toList();

  List<String> get allCustomTags {
    final seen = <String>{};
    final list = <String>[];
    void add(String tag) {
      final trimmed = tag.trim();
      if (trimmed.isNotEmpty && seen.add(trimmed)) {
        list.add(trimmed);
      }
    }

    if (!_defaultPileRemoved && !_customCategories.contains('Pile')) {
      add('Pile');
    }
    for (final cat in _customCategories) {
      add(cat);
    }
    for (final entry in entries) {
      for (final tag in entry.customTags) {
        add(tag);
      }
    }
    return list;
  }

  Future<void> load() async {
    _prefs ??= await SharedPreferences.getInstance();
    final rawLibrary = _prefs!.getString(AppConstants.libraryStorageKey);
    if (rawLibrary != null && rawLibrary.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawLibrary);
        if (decoded is List) {
          final parsed = <TrackedEntry>[];
          var dropped = 0;
          for (final rawEntry in decoded) {
            try {
              if (rawEntry is Map) {
                parsed.add(
                  TrackedEntry.fromJson(Map<String, dynamic>.from(rawEntry)),
                );
              } else {
                dropped++;
              }
            } catch (_) {
              dropped++;
            }
          }
          if (dropped > 0) {
            // Keep the raw payload whenever any entry failed to parse so
            // corrupt/skipped data is never silently lost on the next save.
            await _backupCorruptLibrary(rawLibrary);
          }
          _entries = parsed
            ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
        } else {
          await _backupCorruptLibrary(rawLibrary);
          _entries = [];
        }
      } catch (_) {
        await _backupCorruptLibrary(rawLibrary);
        _entries = [];
      }
    }

    final rawCategories =
        _prefs!.getStringList(AppConstants.customCategoriesKey);
    if (rawCategories != null) {
      _customCategories = rawCategories;
    }
    _defaultPileRemoved = _prefs!.getBool(_defaultPileRemovedKey) ?? false;

    final rawTheme = _prefs!.getString(AppConstants.themeStorageKey);
    _themeMode = switch (rawTheme) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };

    _isLoaded = true;
    notifyListeners();
  }

  /// Returns the Stack entry for [mediaId], or `null` if it is not in Stack.
  TrackedEntry? entryFor(String mediaId) {
    for (final entry in _entries) {
      if (entry.id == mediaId && entry.inStack) return entry;
    }
    return null;
  }

  /// Returns the persisted record (Stack entry OR non-Stack control state) for
  /// [mediaId], so source/language/scanlator/downloads/read tracking work for
  /// every title without forcing it into Stack.
  TrackedEntry? stateFor(String mediaId) {
    for (final entry in _entries) {
      if (entry.id == mediaId) return entry;
    }
    return null;
  }

  bool isTracked(String mediaId) => entryFor(mediaId) != null;

  int countForStatus(ReadingStatus? status) {
    final stack = entries;
    if (status == null) return stack.length;
    return stack.where((e) => e.status == status).length;
  }

  Future<void> addCustomCategory(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty || _customCategories.contains(trimmed)) return;
    _customCategories = [..._customCategories, trimmed];
    notifyListeners();
    _prefs ??= await SharedPreferences.getInstance();
    await _prefs!.setStringList(
      AppConstants.customCategoriesKey,
      _customCategories,
    );
  }

  /// Persists the exact custom display order for shelves without re-sorting
  /// alphabetically.
  Future<void> reorderCustomCategories(List<String> orderedCategories) async {
    final seen = <String>{};
    final next = <String>[];
    for (final cat in orderedCategories) {
      final trimmed = cat.trim();
      if (trimmed.isNotEmpty && seen.add(trimmed)) {
        next.add(trimmed);
      }
    }
    for (final cat in _customCategories) {
      if (seen.add(cat)) next.add(cat);
    }
    if (next.contains('Pile')) {
      _defaultPileRemoved = false;
    }
    _customCategories = next;
    notifyListeners();
    _prefs ??= await SharedPreferences.getInstance();
    await _prefs!.setStringList(
      AppConstants.customCategoriesKey,
      _customCategories,
    );
    await _prefs!.setBool(_defaultPileRemovedKey, _defaultPileRemoved);
  }

  Future<void> toggleCustomCategoryForEntry(
    String mediaId,
    String category,
  ) async {
    final existing = entryFor(mediaId);
    if (existing == null) return;
    await addCustomCategory(category);
    final tags = [...existing.customTags];
    if (tags.contains(category)) {
      tags.remove(category);
    } else {
      tags.add(category);
    }
    await upsertEntry(existing.copyWith(customTags: tags));
  }

  int countForCustomTag(String tag) =>
      entries.where((e) => e.customTags.contains(tag)).length;

  Future<void> cycleThemeMode(Brightness platformBrightness) async {
    final isCurrentlyDark = _themeMode == ThemeMode.dark ||
        (_themeMode == ThemeMode.system &&
            platformBrightness == Brightness.dark);
    _themeMode = isCurrentlyDark ? ThemeMode.light : ThemeMode.dark;
    notifyListeners();
    await _persistTheme();
  }

  /// Ensures a record exists for [media] without adding it to Stack unless
  /// [inStack] is `true`. Existing records keep their current `inStack` flag.
  Future<TrackedEntry> ensureState(
    MediaItem media, {
    ReadingStatus status = ReadingStatus.planToRead,
    num chaptersRead = 0,
  }) async {
    final existing = stateFor(media.id);
    if (existing != null) return existing;
    final record = TrackedEntry(
      media: media,
      status: status,
      chaptersRead: chaptersRead.toDouble(),
      updatedAt: DateTime.now(),
      inStack: false,
      chapterReadWatermark: 0,
    );
    _entries = [record, ..._entries];
    notifyListeners();
    await _persistLibrary();
    return record;
  }

  static DateTime _todayDate() {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  Future<TrackedEntry> trackMedia(
    MediaItem media, {
    ReadingStatus? status,
    num chaptersRead = 0,
    List<String> customTags = const [],
  }) async {
    final today = _todayDate();
    final existing = stateFor(media.id);
    if (existing != null) {
      if (existing.inStack) return existing;
      final nextChapters = chaptersRead > existing.chaptersRead
          ? chaptersRead.toDouble()
          : existing.chaptersRead;
      final alreadyStarted =
          nextChapters > 0 ||
          existing.readChapterKeys.isNotEmpty ||
          (existing.lastPageIndex ?? 0) > 0;
      final resolvedStatus =
          status ??
          (alreadyStarted ? ReadingStatus.reading : ReadingStatus.planToRead);
      final autoStart =
          existing.startDate ??
          ((resolvedStatus == ReadingStatus.reading || nextChapters > 0)
              ? today
              : null);
      final autoEnd =
          existing.endDate ??
          (resolvedStatus == ReadingStatus.completed ? today : null);
      final mergedMedia =
          (media.totalChapters == null && existing.media.totalChapters != null)
          ? media.copyWith(
              totalChapters: existing.media.totalChapters,
              totalChaptersFromSource: existing.media.totalChaptersFromSource,
            )
          : media;
      final promoted = existing.copyWith(
        media: mergedMedia,
        inStack: true,
        status: resolvedStatus,
        chaptersRead: nextChapters,
        startDate: autoStart,
        endDate: autoEnd,
        customTags: customTags.isNotEmpty ? customTags : existing.customTags,
        addedAt: existing.addedAt ?? DateTime.now(),
        updatedAt: DateTime.now(),
      );
      await upsertEntry(promoted);
      return promoted;
    }

    final resolvedStatus =
        status ??
        (chaptersRead > 0 ? ReadingStatus.reading : ReadingStatus.planToRead);
    final entry = TrackedEntry(
      media: media,
      status: resolvedStatus,
      chaptersRead: chaptersRead.toDouble(),
      chapterReadWatermark: chaptersRead.toDouble(),
      startDate:
          (resolvedStatus == ReadingStatus.reading || chaptersRead > 0)
          ? today
          : null,
      endDate: resolvedStatus == ReadingStatus.completed ? today : null,
      updatedAt: DateTime.now(),
      addedAt: DateTime.now(),
      inStack: true,
      customTags: customTags,
    );
    _entries = [entry, ..._entries];
    notifyListeners();
    await _persistLibrary();
    return entry;
  }

  /// Persists the source/match/scanlator binding returned by a successful
  /// chapter load. Creates a non-Stack control record when needed so bindings
  /// survive restarts for titles the user has not added to their Stack.
  Future<void> saveChapterBinding({
    required MediaItem media,
    required String sourceExtensionId,
    bool? sourcePinned,
    String? preferredLanguage,
    String? preferredScanlator,
    bool stickToScanlator = false,
    String? matchedSourceId,
    String? matchedTitle,
    String? matchedUrl,
    String? matchedSlug,
    int? confirmedChapterCount,
    bool chapterCountFromSource = false,
    bool confirmedByAniList = false,
    bool anilistConfirmedNoCount = false,
    double? latestChapterNumber,
  }) async {
    final existing = stateFor(media.id) ?? await ensureState(media);
    final hasAuthoritativeTotal =
        existing.media.totalChapters != null &&
        existing.media.totalChapters! > 0 &&
        !existing.media.totalChaptersFromSource;
    MediaItem nextMedia = existing.media;
    if (confirmedChapterCount != null && confirmedChapterCount > 0) {
      if (confirmedByAniList) {
        nextMedia = existing.media.copyWith(
          totalChapters: confirmedChapterCount,
          totalChaptersFromSource: false,
        );
      } else if (!chapterCountFromSource && !hasAuthoritativeTotal) {
        nextMedia = existing.media.copyWith(
          totalChapters: confirmedChapterCount,
          totalChaptersFromSource: false,
        );
      } else if (chapterCountFromSource &&
          (!hasAuthoritativeTotal || anilistConfirmedNoCount)) {
        nextMedia = existing.media.copyWith(
          totalChapters: confirmedChapterCount,
          totalChaptersFromSource: true,
        );
      }
    }
    final hasMatchId =
        matchedSourceId != null && matchedSourceId.trim().isNotEmpty;
    final hasTitle = matchedTitle != null && matchedTitle.trim().isNotEmpty;
    final hasUrl = matchedUrl != null && matchedUrl.trim().isNotEmpty;
    final hasSlug = matchedSlug != null && matchedSlug.trim().isNotEmpty;
    final nextPinned = sourcePinned ?? existing.sourcePinned;
    final nextMatchedId = hasMatchId ? matchedSourceId : null;
    final bindingChanged =
        existing.sourceExtensionId != sourceExtensionId ||
        existing.matchedSourceId != nextMatchedId ||
        existing.preferredLanguage != preferredLanguage ||
        existing.preferredScanlator != preferredScanlator;
    final updated = existing.copyWith(
      media: nextMedia,
      sourceExtensionId: sourceExtensionId,
      sourcePinned: nextPinned,
      preferredLanguage: preferredLanguage,
      clearPreferredLanguage: preferredLanguage == null,
      preferredScanlator: preferredScanlator,
      clearPreferredScanlator: preferredScanlator == null,
      stickToScanlator: stickToScanlator,
      matchedSourceId: nextMatchedId,
      matchedTitle: hasTitle ? matchedTitle : null,
      matchedUrl: hasUrl ? matchedUrl : null,
      matchedSlug: hasSlug ? matchedSlug : null,
      clearMatchedSource: !hasMatchId,
      clearMatchedTitle: !hasTitle,
      clearMatchedUrl: !hasUrl,
      clearMatchedSlug: !hasSlug,
      latestChapterNumber: latestChapterNumber ?? existing.latestChapterNumber,
      clearLastPageProgress: bindingChanged,
    );
    await upsertControlState(updated);
  }

  /// Persists the user's exact last-read page position for seamless resume.
  /// Stored separately from `chaptersRead` so switching sources/languages/
  /// scanlators can safely reset page offsets while preserving chapter progress.
  Future<void> saveReadingPageProgress({
    required String mediaId,
    required String chapterKey,
    double? chapterNumber,
    required int pageIndex,
    required int totalPages,
    String? sourceId,
    String? language,
    String? scanlator,
  }) async {
    final existing = stateFor(mediaId);
    if (existing == null || totalPages <= 0) return;
    final clamped = pageIndex.clamp(0, totalPages - 1);
    final updated = existing.copyWith(
      lastPageChapterKey: chapterKey,
      lastPageChapterNumber: chapterNumber,
      lastPageIndex: clamped,
      lastPageTotal: totalPages,
      lastPageSourceId: sourceId,
      lastPageLanguage: language,
      lastPageScanlator: scanlator,
      lastReadAt: DateTime.now(),
    );
    await upsertControlState(updated);
  }

  /// Persists control state (source, language, scanlator, downloads, read keys,
  /// notes, etc.) while preserving the record's existing `inStack` status.
  Future<void> upsertControlState(TrackedEntry entry) async {
    final existing = stateFor(entry.id);
    final updated = entry.copyWith(
      inStack: existing?.inStack ?? entry.inStack,
      updatedAt: DateTime.now(),
    );
    final index = _entries.indexWhere((e) => e.id == updated.id);
    if (index >= 0) {
      final copy = [..._entries];
      copy[index] = updated;
      _entries = copy;
    } else {
      _entries = [updated, ..._entries];
    }
    _entries.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    notifyListeners();
    await _persistLibrary();
  }

  Future<void> upsertEntry(TrackedEntry entry) async {
    final updated = entry.copyWith(updatedAt: DateTime.now());
    final index = _entries.indexWhere((e) => e.id == updated.id);
    if (index >= 0) {
      final copy = [..._entries];
      copy[index] = updated;
      _entries = copy;
    } else {
      _entries = [updated, ..._entries];
    }
    _entries.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    notifyListeners();
    await _persistLibrary();
  }

  Future<TrackedEntry?> incrementChapter(
    String mediaId, {
    num delta = 1,
    bool autoComplete = true,
  }) async {
    final existing = entryFor(mediaId);
    if (existing == null) return null;

    var nextChapter =
        (existing.chaptersRead + delta).clamp(0.0, 99999.0).toDouble();
    final total = existing.media.totalChapters;
    if (total != null && total > 0 && nextChapter > total) {
      nextChapter = total.toDouble();
    }

    var nextStatus = existing.status;
    if (nextStatus == ReadingStatus.planToRead && nextChapter > 0) {
      nextStatus = ReadingStatus.reading;
    }
    if (autoComplete &&
        total != null &&
        total > 0 &&
        nextChapter >= total &&
        existing.media.publishingStatus == PublishingStatus.finished) {
      nextStatus = ReadingStatus.completed;
    }

    final today = _todayDate();
    final autoStart =
        existing.startDate ??
        (nextChapter > 0 &&
                (existing.chaptersRead <= 0 ||
                    existing.status == ReadingStatus.planToRead ||
                    nextStatus == ReadingStatus.reading)
            ? today
            : null);
    final autoEnd =
        existing.endDate ??
        (nextStatus == ReadingStatus.completed &&
                existing.status != ReadingStatus.completed
            ? today
            : null);

    final updated = existing.copyWith(
      chaptersRead: nextChapter,
      chapterReadWatermark: nextChapter,
      status: nextStatus,
      startDate: autoStart,
      endDate: autoEnd,
      updatedAt: DateTime.now(),
    );
    await upsertEntry(updated);
    return updated;
  }

  /// Inserts or replaces multiple entries in a single notification and disk
  /// write, avoiding write amplification during bulk imports.
  Future<void> upsertBatch(List<TrackedEntry> entries) async {
    if (entries.isEmpty) return;
    final now = DateTime.now();
    final byId = <String, TrackedEntry>{
      for (final e in _entries) e.id: e,
    };
    for (final entry in entries) {
      byId[entry.id] = entry.copyWith(updatedAt: now);
    }
    _entries = byId.values.toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    notifyListeners();
    await _persistLibrary();
  }

  Future<void> removeEntry(String mediaId) async {
    _entries = _entries.where((e) => e.id != mediaId).toList();
    notifyListeners();
    await _persistLibrary();
    await StackContentCache.shared.remove(mediaId);
    final cleanup =
        _onRemoveDownloads ?? ChapterDownloadService.shared.deleteDownloadsForMedia;
    await cleanup(mediaId);
  }

  /// Removes [mediaId] from the Stack while optionally preserving its local
  /// source/language/scanlator/read/download state (`inStack: false`).
  Future<void> removeFromStack(
    String mediaId, {
    bool keepControlState = true,
  }) async {
    final existing = stateFor(mediaId);
    if (existing == null) return;
    if (!keepControlState) {
      await removeEntry(mediaId);
      return;
    }
    final hasState = existing.chaptersRead > 0 ||
        (existing.chapterReadWatermark ?? 0) > 0 ||
        existing.readChapterKeys.isNotEmpty ||
        existing.unreadChapterKeys.isNotEmpty ||
        existing.downloadedChapterKeys.isNotEmpty ||
        existing.bookmarkedChapterKeys.isNotEmpty ||
        existing.preferredLanguage != null ||
        existing.preferredScanlator != null ||
        existing.stickToScanlator ||
        existing.sourcePinned ||
        existing.matchedSourceId != null ||
        existing.perSeriesReaderSettings != null ||
        existing.trackerStates.isNotEmpty ||
        existing.rating != null ||
        existing.notes.trim().isNotEmpty ||
        existing.rereads > 0;
    if (!hasState) {
      await removeEntry(mediaId);
      return;
    }
    final copy = [..._entries];
    final idx = copy.indexWhere((e) => e.id == mediaId);
    if (idx >= 0) {
      copy[idx] = existing.copyWith(inStack: false, updatedAt: DateTime.now());
      _entries = copy;
      notifyListeners();
      await _persistLibrary();
    }
  }

  Future<void> renameCustomCategory(String oldName, String newName) async {
    final trimmed = newName.trim();
    if (trimmed.isEmpty || oldName == trimmed) return;
    if (oldName == 'Pile') {
      _defaultPileRemoved = true;
    }
    if (_customCategories.contains(oldName)) {
      _customCategories = _customCategories
          .map((c) => c == oldName ? trimmed : c)
          .toSet()
          .toList();
    } else if (oldName == 'Pile') {
      _customCategories = {trimmed, ..._customCategories}.toList();
    }
    _entries = _entries.map((entry) {
      if (!entry.customTags.contains(oldName)) return entry;
      final next = entry.customTags
          .map((t) => t == oldName ? trimmed : t)
          .toSet()
          .toList();
      return entry.copyWith(customTags: next);
    }).toList();
    notifyListeners();
    _prefs ??= await SharedPreferences.getInstance();
    await _prefs!.setStringList(
      AppConstants.customCategoriesKey,
      _customCategories,
    );
    await _prefs!.setBool(_defaultPileRemovedKey, _defaultPileRemoved);
    await _persistLibrary();
  }

  Future<void> deleteCustomCategory(String name) async {
    if (name == 'Pile') {
      _defaultPileRemoved = true;
    }
    _customCategories = _customCategories.where((c) => c != name).toList();
    _entries = _entries.map((entry) {
      if (!entry.customTags.contains(name)) return entry;
      return entry.copyWith(
        customTags: entry.customTags.where((t) => t != name).toList(),
      );
    }).toList();
    notifyListeners();
    _prefs ??= await SharedPreferences.getInstance();
    await _prefs!.setStringList(
      AppConstants.customCategoriesKey,
      _customCategories,
    );
    await _prefs!.setBool(_defaultPileRemovedKey, _defaultPileRemoved);
    await _persistLibrary();
  }

  /// Silently refreshes stored metadata for [latest] without bumping
  /// `updatedAt` so Stack sort order does not churn while stale AniList diff
  /// alerts never repeat every 36 hours.
  Future<void> updateMediaMetadata(MediaItem latest) async {
    final idx = _entries.indexWhere((e) => e.id == latest.id);
    if (idx < 0) return;
    final current = _entries[idx];
    final prev = current.media;
    final merged = prev.copyWith(
      title: latest.title.trim().isNotEmpty ? latest.title : prev.title,
      subtitle: latest.subtitle ?? prev.subtitle,
      idMal: latest.idMal ?? prev.idMal,
      synonyms: latest.synonyms.isNotEmpty ? latest.synonyms : prev.synonyms,
      format: latest.format,
      publishingStatus: latest.publishingStatus,
      totalChapters: (latest.totalChapters != null && latest.totalChapters! > 0)
          ? latest.totalChapters
          : prev.totalChapters,
      totalChaptersFromSource:
          (latest.totalChapters != null && latest.totalChapters! > 0)
          ? latest.totalChaptersFromSource
          : prev.totalChaptersFromSource,
      coverUrl: latest.coverUrl ?? prev.coverUrl,
      bannerUrl: latest.bannerUrl ?? prev.bannerUrl,
      coverColorHex: latest.coverColorHex ?? prev.coverColorHex,
      genres: latest.genres.isNotEmpty ? latest.genres : prev.genres,
      tags: latest.tags.isNotEmpty ? latest.tags : prev.tags,
      staff: latest.staff.isNotEmpty ? latest.staff : prev.staff,
      externalLinks: latest.externalLinks.isNotEmpty
          ? latest.externalLinks
          : prev.externalLinks,
      averageScore: latest.averageScore ?? prev.averageScore,
      synopsis: latest.synopsis ?? prev.synopsis,
      siteUrl: latest.siteUrl ?? prev.siteUrl,
    );
    final changed =
        prev.title != merged.title ||
        prev.subtitle != merged.subtitle ||
        prev.publishingStatus != merged.publishingStatus ||
        prev.totalChapters != merged.totalChapters ||
        prev.totalChaptersFromSource != merged.totalChaptersFromSource ||
        prev.format != merged.format ||
        prev.averageScore != merged.averageScore ||
        prev.coverUrl != merged.coverUrl ||
        prev.bannerUrl != merged.bannerUrl ||
        prev.coverColorHex != merged.coverColorHex ||
        prev.synopsis != merged.synopsis ||
        prev.siteUrl != merged.siteUrl ||
        !_sameStringList(prev.genres, merged.genres) ||
        !_sameStringList(prev.tags, merged.tags) ||
        !_sameStaffList(prev.staff, merged.staff) ||
        !_sameExternalLinks(prev.externalLinks, merged.externalLinks);
    if (!changed) return;
    final copy = [..._entries];
    copy[idx] = current.copyWith(media: merged);
    _entries = copy;
    notifyListeners();
    await _persistLibrary();
  }

  Future<void> bulkChangeCategory(Set<String> mediaIds, String category) async {
    if (mediaIds.isEmpty) return;
    await addCustomCategory(category);
    final now = DateTime.now();
    _entries = _entries.map((entry) {
      if (!entry.inStack || !mediaIds.contains(entry.id)) return entry;
      final next = entry.customTags.contains(category)
          ? entry.customTags
          : [...entry.customTags, category];
      return entry.copyWith(customTags: next, updatedAt: now);
    }).toList();
    notifyListeners();
    await _persistLibrary();
  }

  Future<void> bulkChangeStatus(
    Set<String> mediaIds,
    ReadingStatus status,
  ) async {
    if (mediaIds.isEmpty) return;
    final now = DateTime.now();
    _entries = _entries.map((entry) {
      if (!entry.inStack || !mediaIds.contains(entry.id)) return entry;
      return entry.copyWith(status: status, updatedAt: now);
    }).toList();
    notifyListeners();
    await _persistLibrary();
  }

  Future<void> bulkRemove(Set<String> mediaIds) async {
    if (mediaIds.isEmpty) return;
    final removedCacheIds = <String>[];
    _entries = _entries.where((e) {
      if (!e.inStack || !mediaIds.contains(e.id)) return true;
      removedCacheIds.add(e.id);
      return false;
    }).toList();
    notifyListeners();
    await _persistLibrary();
    final cleanup =
        _onRemoveDownloads ?? ChapterDownloadService.shared.deleteDownloadsForMedia;
    for (final id in removedCacheIds) {
      await StackContentCache.shared.remove(id);
      await cleanup(id);
    }
  }

  Future<void> replaceAllData({
    required List<TrackedEntry> entries,
    required List<String> customCategories,
  }) async {
    _entries = [...entries]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    _customCategories = customCategories.toSet().toList();
    notifyListeners();
    await _persistLibrary();
    _prefs ??= await SharedPreferences.getInstance();
    await _prefs!.setStringList(
      AppConstants.customCategoriesKey,
      _customCategories,
    );
  }

  /// Adds a curated multi-format starter set (Manga, Manhwa, Webtoon, Comic)
  /// when the user wants to preview the tracker immediately.
  Future<void> seedStarterSamples() async {
    final now = DateTime.now();
    final samples = <TrackedEntry>[
      TrackedEntry(
        media: const MediaItem(
          id: 'anilist:30013',
          source: 'anilist',
          title: 'One Piece',
          subtitle: 'ONE PIECE',
          format: MediaFormat.manga,
          publishingStatus: PublishingStatus.releasing,
          genres: ['Action', 'Adventure', 'Fantasy'],
          averageScore: 9.1,
          siteUrl: 'https://anilist.co/manga/30013',
        ),
        status: ReadingStatus.reading,
        chaptersRead: 1132,
        chapterReadWatermark: 1132,
        rating: 9.5,
        customTags: const ['Weekly'],
        addedAt: now.subtract(const Duration(hours: 2)),
        updatedAt: now.subtract(const Duration(hours: 2)),
      ),
      TrackedEntry(
        media: const MediaItem(
          id: 'anilist:105398',
          source: 'anilist',
          title: 'Solo Leveling',
          subtitle: 'Na Honjaman Level Up',
          format: MediaFormat.manhwa,
          publishingStatus: PublishingStatus.finished,
          totalChapters: 200,
          genres: ['Action', 'Adventure', 'Fantasy'],
          averageScore: 8.6,
          siteUrl: 'https://anilist.co/manga/105398',
        ),
        status: ReadingStatus.completed,
        chaptersRead: 200,
        chapterReadWatermark: 200,
        rating: 8.5,
        customTags: const ['Action'],
        addedAt: now.subtract(const Duration(days: 1)),
        updatedAt: now.subtract(const Duration(days: 1)),
      ),
      TrackedEntry(
        media: const MediaItem(
          id: 'manual:sample-lore-olympus',
          source: 'manual',
          title: 'Lore Olympus',
          subtitle: 'Rachel Smythe',
          format: MediaFormat.webtoon,
          publishingStatus: PublishingStatus.finished,
          totalChapters: 280,
          genres: ['Romance', 'Drama'],
        ),
        status: ReadingStatus.onHold,
        chaptersRead: 145,
        chapterReadWatermark: 145,
        notes: 'Webtoon Originals edition',
        customTags: const ['Sunday'],
        addedAt: now.subtract(const Duration(days: 2)),
        updatedAt: now.subtract(const Duration(days: 2)),
      ),
      TrackedEntry(
        media: const MediaItem(
          id: 'manual:sample-invincible',
          source: 'manual',
          title: 'Invincible',
          subtitle: 'Image Comics',
          format: MediaFormat.comic,
          publishingStatus: PublishingStatus.finished,
          totalChapters: 144,
          genres: ['Superhero', 'Sci-Fi'],
        ),
        status: ReadingStatus.planToRead,
        chaptersRead: 0,
        chapterReadWatermark: 0,
        customTags: const ['Backlog'],
        addedAt: now.subtract(const Duration(days: 3)),
        updatedAt: now.subtract(const Duration(days: 3)),
      ),
    ];

    for (final sample in samples.reversed) {
      if (!isTracked(sample.id)) {
        _entries = [sample, ..._entries];
      }
    }
    _entries.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    notifyListeners();
    await _persistLibrary();
  }

  Future<void> _backupCorruptLibrary(String raw) async {
    try {
      await _prefs!.setString(AppConstants.libraryRecoveryKey, raw);
    } catch (_) {}
  }

  Future<void> _persistLibrary() async {
    if (_persistInFlight != null) {
      _persistDirty = true;
      await _persistInFlight;
      return;
    }
    Future<void> drain() async {
      _prefs ??= await SharedPreferences.getInstance();
      do {
        _persistDirty = false;
        final encoded = jsonEncode(_entries.map((e) => e.toJson()).toList());
        await _prefs!.setString(AppConstants.libraryStorageKey, encoded);
      } while (_persistDirty);
    }

    final future = drain();
    _persistInFlight = future;
    try {
      await future;
    } finally {
      _persistInFlight = null;
    }
  }

  Future<void> _persistTheme() async {
    _prefs ??= await SharedPreferences.getInstance();
    final key = switch (_themeMode) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
    };
    await _prefs!.setString(AppConstants.themeStorageKey, key);
  }

  static bool _sameStringList(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  static bool _sameStaffList(List<MediaStaffMember> a, List<MediaStaffMember> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].name != b[i].name || a[i].role != b[i].role) return false;
    }
    return true;
  }

  static bool _sameExternalLinks(
    List<MediaExternalLink> a,
    List<MediaExternalLink> b,
  ) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].site != b[i].site || a[i].url != b[i].url) return false;
    }
    return true;
  }
}
