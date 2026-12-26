part of '../settings_screen.dart';

/// Builds the searchable/filterable list of Settings cards for
/// [_SettingsScreenState].
extension _SettingsSectionsX on _SettingsScreenState {
  List<({String category, String title, Widget card})> _buildSettingsItems({
    required BuildContext context,
    required MangrinColors colors,
    required LibraryRepository? library,
    required ({String text, Color color})? checkStatus,
    required bool canManualCheck,
  }) {
          return <({String category, String title, Widget card})>[
            (
              category: 'Appearance',
              title: 'Theme',
              card: _SettingCard(
                colors: colors,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Theme',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: colors.onBackground,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: _SegmentChip(
                            label: 'System',
                            selected: widget.prefs.themeMode == ThemeMode.system,
                            onTap: () =>
                                widget.prefs.setThemeMode(ThemeMode.system),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _SegmentChip(
                            label: 'Dark',
                            selected: widget.prefs.themeMode == ThemeMode.dark,
                            onTap: () =>
                                widget.prefs.setThemeMode(ThemeMode.dark),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _SegmentChip(
                            label: 'Light',
                            selected: widget.prefs.themeMode == ThemeMode.light,
                            onTap: () =>
                                widget.prefs.setThemeMode(ThemeMode.light),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            (
              category: 'Appearance',
              title: 'Preferred format',
              card: _SettingCard(
                colors: colors,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Preferred format',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: colors.onBackground,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: ContentViewLayout.values.map((layout) {
                        final selected = widget.prefs.preferredLayout == layout;
                        return InkWell(
                          onTap: () => widget.prefs.setPreferredLayout(layout),
                          borderRadius: BorderRadius.circular(999),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 13,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: selected
                                  ? colors.primary
                                  : colors.background,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              layout.label,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                                color: selected
                                    ? Colors.white
                                    : colors.onBackground,
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    if (widget.prefs.preferredLayout.isGrid) ...[
                      const SizedBox(height: 14),
                      Text(
                        'Grid size',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          color: colors.tertiary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [2, 3, 4].map((cols) {
                          final isLast = cols == 4;
                          return Expanded(
                            child: Padding(
                              padding: EdgeInsets.only(right: isLast ? 0 : 8),
                              child: _SegmentChip(
                                label: '$cols cols',
                                selected: widget.prefs.gridColumns == cols,
                                onTap: () => widget.prefs.setGridColumns(cols),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ],
                    const SizedBox(height: 14),
                    Text(
                      'App background',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: colors.mutedInk,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: AppBackgroundMode.values.map((mode) {
                        final isLast = mode == AppBackgroundMode.values.last;
                        return Expanded(
                          child: Padding(
                            padding: EdgeInsets.only(right: isLast ? 0 : 8),
                            child: _SegmentChip(
                              label: mode == AppBackgroundMode.staticColor
                                  ? 'Solid'
                                  : (mode == AppBackgroundMode.vibrantGlow
                                      ? 'Glow'
                                      : 'Banner'),
                              selected: widget.prefs.backgroundMode == mode,
                              onTap: () => widget.prefs.setBackgroundMode(mode),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    if (widget.prefs.backgroundMode !=
                        AppBackgroundMode.banner) ...[
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 10,
                        runSpacing: 8,
                        children: const [
                          '#98938B',
                          '#E00001',
                          '#2D3A3A',
                          '#28385E',
                          '#5E3040',
                          '#4D5D38',
                        ].map((hex) {
                          final swatch =
                              tryParseHexColor(hex) ?? colors.tertiary;
                          final active =
                              widget.prefs.backgroundHexColor.toUpperCase() ==
                                  hex;
                          return _BackgroundSwatchButton(
                            color: swatch,
                            active: active,
                            onTap: () =>
                                widget.prefs.setBackgroundHexColor(hex),
                          );
                        }).toList(),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            (
              category: 'Appearance',
              title: 'Trailers',
              card: _SettingCard(
                colors: colors,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Show trailers',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: colors.onBackground,
                        ),
                      ),
                    ),
                    Switch(
                      value: widget.prefs.showTrailers,
                      activeThumbColor: colors.primary,
                      onChanged: widget.prefs.setShowTrailers,
                    ),
                  ],
                ),
              ),
            ),
            ..._buildReadingSettingsItems(colors: colors),
            (
              category: 'Feed',
              title: 'Auto-expire updates',
              card: _SettingCard(
                colors: colors,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Auto-expire updates',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: colors.onBackground,
                        ),
                      ),
                    ),
                    Switch(
                      value: widget.prefs.autoExpireUpdates,
                      activeThumbColor: colors.primary,
                      onChanged: widget.prefs.setAutoExpireUpdates,
                    ),
                  ],
                ),
              ),
            ),
            (
              category: 'Feed',
              title: 'MAL RSS news',
              card: _SettingCard(
                colors: colors,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'MAL RSS news',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: colors.onBackground,
                        ),
                      ),
                    ),
                    Switch(
                      value: widget.prefs.enableMalNews,
                      activeThumbColor: colors.primary,
                      onChanged: widget.prefs.setEnableMalNews,
                    ),
                  ],
                ),
              ),
            ),
            (
              category: 'Notifications',
              title: 'Chapter notifications',
              card: _SettingCard(
                colors: colors,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Chapter notifications',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: colors.onBackground,
                            ),
                          ),
                        ),
                        Switch(
                          value: widget.prefs.chapterNotificationsEnabled,
                          activeThumbColor: colors.primary,
                          onChanged: (value) =>
                              _toggleChapterNotifications(value, library),
                        ),
                      ],
                    ),
                    if (widget.prefs.chapterNotificationsEnabled &&
                        !_permissions.isGranted(
                          MangrinPermissionType.notifications,
                        )) ...[
                      const SizedBox(height: 6),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: () => _permissions.request(
                            MangrinPermissionType.notifications,
                          ),
                          icon: const Icon(
                            Icons.notifications_active_outlined,
                            size: 18,
                          ),
                          label: const Text('Allow notifications'),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            (
              category: 'Notifications',
              title: 'Notify for',
              card: _SettingCard(
                colors: colors,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Notify for',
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
                      children: const [
                        ReadingStatus.reading,
                        ReadingStatus.planToRead,
                        ReadingStatus.onHold,
                      ].map((status) {
                        final selected = widget
                            .prefs
                            .chapterNotificationStatuses
                            .contains(status);
                        return InkWell(
                          borderRadius: BorderRadius.circular(999),
                          onTap: () => widget.prefs
                              .toggleChapterNotificationStatus(status),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 13,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: selected
                                  ? colors.primary
                                  : colors.background,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              status.label,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                                color: selected
                                    ? Colors.white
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
              category: 'Notifications',
              title: 'Check frequency',
              card: _SettingCard(
                colors: colors,
                child: _SettingDropdownRow<ChapterCheckFrequency>(
                  colors: colors,
                  label: 'Check frequency',
                  value: widget.prefs.chapterCheckFrequency,
                  options: ChapterCheckFrequency.values,
                  labelOf: (frequency) => frequency.label,
                  onChanged: (value) {
                    if (value != null) {
                      widget.prefs.setChapterCheckFrequency(value);
                    }
                  },
                ),
              ),
            ),
            (
              category: 'Notifications',
              title: 'Check on Wi-Fi only',
              card: _SettingCard(
                colors: colors,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Check on Wi-Fi only',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: colors.onBackground,
                        ),
                      ),
                    ),
                    Switch(
                      value: widget.prefs.chapterCheckWifiOnly,
                      activeThumbColor: colors.primary,
                      onChanged: widget.prefs.setChapterCheckWifiOnly,
                    ),
                  ],
                ),
              ),
            ),
            (
              category: 'Notifications',
              title: 'Release check',
              card: _SettingCard(
                colors: colors,
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Release check',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: colors.onBackground,
                            ),
                          ),
                          if (checkStatus != null) ...[
                            const SizedBox(height: 4),
                            Text(
                              checkStatus.text,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: checkStatus.color,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    TextButton.icon(
                      onPressed: canManualCheck
                          ? () => _runManualChapterCheck(library)
                          : null,
                      icon: _releaseService.isChecking
                          ? SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: colors.primary,
                              ),
                            )
                          : const Icon(Icons.refresh_rounded, size: 18),
                      label: Text(
                        _releaseService.isChecking ? 'Checking' : 'Check now',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ];
  }
}
