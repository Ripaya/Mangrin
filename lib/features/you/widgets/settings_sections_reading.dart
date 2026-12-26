part of '../settings_screen.dart';

/// Builds the Reading category Settings cards for [_SettingsScreenState].
extension _SettingsReadingSectionsX on _SettingsScreenState {
  List<({String category, String title, Widget card})> _buildReadingSettingsItems({
    required MangrinColors colors,
  }) {
    return <({String category, String title, Widget card})>[
            (
              category: 'Reading',
              title: 'Default category',
              card: _SettingCard(
                colors: colors,
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () async {
                    final controller = TextEditingController(
                      text: widget.prefs.defaultCategory,
                    );
                    final next = await showDialog<String>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        backgroundColor: colors.background,
                        title: Text(
                          'Default category',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: colors.onBackground,
                          ),
                        ),
                        content: TextField(
                          controller: controller,
                          autofocus: true,
                          onSubmitted: (v) => Navigator.of(ctx).pop(v),
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.of(ctx).pop(),
                            child: const Text('Cancel'),
                          ),
                          FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: colors.primary,
                            ),
                            onPressed: () =>
                                Navigator.of(ctx).pop(controller.text),
                            child: const Text('Save'),
                          ),
                        ],
                      ),
                    );
                    controller.dispose();
                    if (next != null && next.trim().isNotEmpty) {
                      await widget.prefs.setDefaultCategory(next.trim());
                    }
                  },
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Default category',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: colors.onBackground,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Flexible(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 150),
                          child: Text(
                            widget.prefs.defaultCategory,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.end,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              color: colors.primary,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 20,
                        color: colors.tertiary,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            (
              category: 'Reading',
              title: 'Auto-complete on finish',
              card: _SettingCard(
                colors: colors,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Auto-complete on finish',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: colors.onBackground,
                        ),
                      ),
                    ),
                    Switch(
                      value: widget.prefs.autoCompleteOnFinish,
                      activeThumbColor: colors.primary,
                      onChanged: widget.prefs.setAutoCompleteOnFinish,
                    ),
                  ],
                ),
              ),
            ),
            (
              category: 'Reading',
              title: 'Default format',
              card: _SettingCard(
                colors: colors,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Default format',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: colors.onBackground,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: MediaFormat.values.map((f) {
                        final selected = widget.prefs.defaultFormat == f;
                        return InkWell(
                          onTap: () => widget.prefs.setDefaultFormat(f),
                          borderRadius: BorderRadius.circular(999),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 13,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: selected
                                  ? colors.secondary
                                  : colors.background,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              f.label,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                                color: selected
                                    ? colors.onSecondary
                                    : colors.onBackground,
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ],
                ),
              ),
            ),
            (
              category: 'Reading',
              title: 'Reader mode',
              card: _SettingCard(
                colors: colors,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Reader mode',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: colors.onBackground,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: const [
                        ('webtoonVertical', 'Webtoon'),
                        ('pagedLeftToRight', 'LTR'),
                        ('pagedRightToLeft', 'RTL'),
                      ].map((mode) {
                        final isLast = mode.$1 == 'pagedRightToLeft';
                        return Expanded(
                          child: Padding(
                            padding: EdgeInsets.only(right: isLast ? 0 : 8),
                            child: _SegmentChip(
                              label: mode.$2,
                              selected:
                                  widget.prefs.readerDefaultMode == mode.$1,
                              onTap: () =>
                                  widget.prefs.setReaderDefaultMode(mode.$1),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ],
                ),
              ),
            ),
            (
              category: 'Reading',
              title: 'Keep screen on',
              card: _SettingCard(
                colors: colors,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Keep screen on',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: colors.onBackground,
                        ),
                      ),
                    ),
                    Switch(
                      value: widget.prefs.readerKeepScreenOn,
                      activeThumbColor: colors.primary,
                      onChanged: widget.prefs.setReaderKeepScreenOn,
                    ),
                  ],
                ),
              ),
            ),
            (
              category: 'Reading',
              title: 'Chapter swipe left',
              card: _SettingCard(
                colors: colors,
                child: _SettingDropdownRow<ChapterSwipeAction>(
                  colors: colors,
                  label: 'Chapter swipe left',
                  value: widget.prefs.chapterSwipeLeftAction,
                  options: ChapterSwipeAction.values,
                  labelOf: (a) => a.label,
                  onChanged: (v) {
                    if (v != null) widget.prefs.setChapterSwipeLeftAction(v);
                  },
                ),
              ),
            ),
            (
              category: 'Reading',
              title: 'Chapter swipe right',
              card: _SettingCard(
                colors: colors,
                child: _SettingDropdownRow<ChapterSwipeAction>(
                  colors: colors,
                  label: 'Chapter swipe right',
                  value: widget.prefs.chapterSwipeRightAction,
                  options: ChapterSwipeAction.values,
                  labelOf: (a) => a.label,
                  onChanged: (v) {
                    if (v != null) {
                      widget.prefs.setChapterSwipeRightAction(v);
                    }
                  },
                ),
              ),
            ),
            (
              category: 'Reading',
              title: 'Auto-mark duplicate chapters read',
              card: _SettingCard(
                colors: colors,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Auto-mark duplicate chapters read',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: colors.onBackground,
                        ),
                      ),
                    ),
                    Switch(
                      value: widget.prefs.autoMarkDuplicateChapters,
                      activeThumbColor: colors.primary,
                      onChanged: widget.prefs.setAutoMarkDuplicateChapters,
                    ),
                  ],
                ),
              ),
            ),
            (
              category: 'Reading',
              title: 'Hide missing chapter gaps',
              card: _SettingCard(
                colors: colors,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Hide missing chapter gaps',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: colors.onBackground,
                        ),
                      ),
                    ),
                    Switch(
                      value: widget.prefs.hideMissingChapterGaps,
                      activeThumbColor: colors.primary,
                      onChanged: widget.prefs.setHideMissingChapterGaps,
                    ),
                  ],
                ),
              ),
            ),
            (
              category: 'Reading',
              title: 'Save downloads as CBZ',
              card: _SettingCard(
                colors: colors,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Save downloads as CBZ',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: colors.onBackground,
                        ),
                      ),
                    ),
                    Switch(
                      value: widget.prefs.saveAsCbz,
                      activeThumbColor: colors.primary,
                      onChanged: widget.prefs.setSaveAsCbz,
                    ),
                  ],
                ),
              ),
            ),
            (
              category: 'Reading',
              title: 'Download on Wi-Fi only',
              card: _SettingCard(
                colors: colors,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Download on Wi-Fi only',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: colors.onBackground,
                        ),
                      ),
                    ),
                    Switch(
                      value: widget.prefs.downloadWifiOnly,
                      activeThumbColor: colors.primary,
                      onChanged: widget.prefs.setDownloadWifiOnly,
                    ),
                  ],
                ),
              ),
            ),
            (
              category: 'Reading',
              title: 'Download ahead',
              card: _SettingCard(
                colors: colors,
                child: _SettingDropdownRow<int>(
                  colors: colors,
                  label: 'Download ahead',
                  value: widget.prefs.downloadAheadCount,
                  options: const [0, 1, 2, 3, 5],
                  labelOf: (c) => c == 0 ? 'Off' : 'Next $c ch',
                  onChanged: (v) {
                    if (v != null) widget.prefs.setDownloadAheadCount(v);
                  },
                ),
              ),
            ),
            (
              category: 'Reading',
              title: 'Auto-delete read downloads',
              card: _SettingCard(
                colors: colors,
                child: _SettingDropdownRow<AutoDeleteReadMode>(
                  colors: colors,
                  label: 'Auto-delete read downloads',
                  value: widget.prefs.autoDeleteReadMode,
                  options: AutoDeleteReadMode.values,
                  labelOf: (m) => m.label,
                  onChanged: (v) {
                    if (v != null) widget.prefs.setAutoDeleteReadMode(v);
                  },
                ),
              ),
            ),
            (
              category: 'Reading',
              title: 'Incognito mode',
              card: _SettingCard(
                colors: colors,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Incognito mode',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: colors.onBackground,
                        ),
                      ),
                    ),
                    Switch(
                      value: widget.prefs.incognitoMode,
                      activeThumbColor: colors.primary,
                      onChanged: widget.prefs.setIncognitoMode,
                    ),
                  ],
                ),
              ),
            ),
    ];
  }
}
