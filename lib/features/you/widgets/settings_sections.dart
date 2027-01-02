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
                        return MangrinSelectChip(
                          label: layout.label,
                          selected: selected,
                          dense: true,
                          onTap: () => widget.prefs.setPreferredLayout(layout),
                        );
                      }).toList(),
                    ),
                    AnimatedSize(
                      duration: MangrinSpecs.normalAnim,
                      curve: MangrinCurves.expressive,
                      alignment: Alignment.topCenter,
                      child: AnimatedSwitcher(
                        duration: MangrinSpecs.fastAnim,
                        switchInCurve: MangrinCurves.expressive,
                        switchOutCurve: MangrinCurves.exit,
                        child: !widget.prefs.preferredLayout.isGrid
                            ? const SizedBox.shrink(
                                key: ValueKey('grid_size_hidden'),
                              )
                            : Padding(
                                key: const ValueKey('grid_size_visible'),
                                padding: const EdgeInsets.only(top: 14),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Grid size',
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w800,
                                        color: colors.mutedInk,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Row(
                                      children: [2, 3, 4].map((cols) {
                                        final isLast = cols == 4;
                                        return Expanded(
                                          child: Padding(
                                            padding: EdgeInsets.only(
                                              right: isLast ? 0 : 8,
                                            ),
                                            child: _SegmentChip(
                                              label: '$cols cols',
                                              selected:
                                                  widget.prefs.gridColumns ==
                                                      cols,
                                              onTap: () => widget.prefs
                                                  .setGridColumns(cols),
                                            ),
                                          ),
                                        );
                                      }).toList(),
                                    ),
                                  ],
                                ),
                              ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            (
              category: 'Appearance',
              title: 'Trailers Beta',
              card: _SettingCard(
                colors: colors,
                child: Row(
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Flexible(
                            child: Text(
                              'Show trailers',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                                color: colors.onBackground,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          const MangrinBadge(
                            label: 'BETA',
                            tone: MangrinTone.secondary,
                          ),
                        ],
                      ),
                    ),
                    Switch(
                      value: widget.prefs.showTrailers,
                      onChanged: widget.prefs.setShowTrailers,
                    ),
                  ],
                ),
              ),
            ),
            ..._buildReadingSettingsItems(colors: colors),
            (
              category: 'Feed',
              title: 'Personalization',
              card: _SettingCard(
                colors: colors,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Personalization',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: colors.onBackground,
                            ),
                          ),
                        ),
                        Switch(
                          value: widget.prefs.personalizationEnabled,
                          onChanged: widget.prefs.setPersonalizationEnabled,
                        ),
                      ],
                    ),
                    if (library != null)
                      ListenableBuilder(
                        listenable: Listenable.merge([
                          library,
                          PersonalizationService.shared,
                        ]),
                        builder: (context, _) {
                          final traits = PersonalizationService.shared
                              .buildProfile(library: library)
                              .topTraits;
                          if (traits.isEmpty) return const SizedBox.shrink();
                          return Padding(
                            padding: const EdgeInsets.only(top: 10, bottom: 2),
                            child: Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                for (final trait in traits)
                                  MangrinBadge(
                                    label: trait,
                                    tone: MangrinTone.secondary,
                                  ),
                              ],
                            ),
                          );
                        },
                      ),
                    const SizedBox(height: 12),
                    _ExplorationSliderControl(
                      colors: colors,
                      value: _personalizationEngine.explorationScale,
                      enabled: widget.prefs.personalizationEnabled,
                      onChanged: (value) => unawaited(
                        _personalizationEngine.setExplorationScale(
                          value,
                          library: library,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    _MutedTagsControl(
                      colors: colors,
                      controller: _mutedTagController,
                      mutedTags: _personalizationEngine.mutedTags,
                      onAdd: () => unawaited(_addMutedTag(library)),
                      onRemove: (tag) => unawaited(
                        _personalizationEngine.removeMutedTag(
                          tag,
                          library: library,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        key: const ValueKey('reset_taste_profile_btn'),
                        onPressed: () => unawaited(
                          _resetPersonalization(library),
                        ),
                        icon: const Icon(Icons.restart_alt_rounded, size: 18),
                        label: const Text('Reset Taste Profile'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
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
                    const ServiceBrandIcon(brand: ServiceBrand.mal, size: 22),
                    const SizedBox(width: 10),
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
                        return MangrinSelectChip(
                          label: status.label,
                          selected: selected,
                          dense: true,
                          onTap: () => widget.prefs
                              .toggleChapterNotificationStatus(status),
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
                              maxLines: 4,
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
