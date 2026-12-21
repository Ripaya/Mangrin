/// Declarative custom banner fetched from the Mahomi repo (`banners.json`).
///
/// Uses a safe allowlisted action schema (`open_content`, `open_screen`,
/// `open_tool`, `open_search`, `open_url`, `chain`) so banners can route users
/// directly to screens, features, or titles without executing arbitrary code.
class PromoBanner {
  const PromoBanner({
    required this.id,
    required this.title,
    required this.imageUrl,
    this.subtitle,
    this.badge,
    this.action,
  });

  final String id;
  final String title;
  final String imageUrl;
  final String? subtitle;
  final String? badge;
  final BannerAction? action;

  factory PromoBanner.fromJson(Map<String, dynamic> json) {
    final rawAction = json['action'];
    return PromoBanner(
      id: (json['id'] ?? json['title'] ?? '').toString().trim(),
      title: (json['title'] ?? '').toString().trim(),
      imageUrl: (json['image_url'] ?? json['imageUrl'] ?? '').toString().trim(),
      subtitle: json['subtitle']?.toString().trim(),
      badge: json['badge']?.toString().trim(),
      action: rawAction is Map
          ? BannerAction.fromJson(Map<String, dynamic>.from(rawAction))
          : null,
    );
  }

  bool get isValid =>
      id.isNotEmpty &&
      title.isNotEmpty &&
      (imageUrl.startsWith('https://') || imageUrl.startsWith('http://'));

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'image_url': imageUrl,
        if (subtitle != null) 'subtitle': subtitle,
        if (badge != null) 'badge': badge,
        if (action != null) 'action': action!.toJson(),
      };
}

enum BannerActionType {
  openContent,
  openScreen,
  openTool,
  openSearch,
  openUrl,
  chain,
  unknown;

  static BannerActionType fromKey(String? raw) {
    return switch (raw?.trim().toLowerCase()) {
      'open_content' || 'content' => BannerActionType.openContent,
      'open_screen' || 'screen' => BannerActionType.openScreen,
      'open_tool' || 'tool' => BannerActionType.openTool,
      'open_search' || 'search' => BannerActionType.openSearch,
      'open_url' || 'url' => BannerActionType.openUrl,
      'chain' => BannerActionType.chain,
      _ => BannerActionType.unknown,
    };
  }
}

class BannerAction {
  const BannerAction({
    required this.type,
    this.target,
    this.params = const {},
    this.steps = const [],
  });

  final BannerActionType type;
  final String? target;
  final Map<String, dynamic> params;
  final List<BannerAction> steps;

  static const Set<String> allowedScreens = {
    'home',
    'stack',
    'you',
    'settings',
    'mahomi',
    'accounts',
    'data_security',
    'about',
    'rankings',
  };

  static const Set<String> allowedTools = {
    'downloads',
    'incognito_toggle',
    'downloaded_only_toggle',
  };

  bool get isAllowed {
    return switch (type) {
      BannerActionType.openContent =>
        target != null && target!.trim().isNotEmpty,
      BannerActionType.openScreen =>
        target != null && allowedScreens.contains(target!.trim().toLowerCase()),
      BannerActionType.openTool =>
        target != null && allowedTools.contains(target!.trim().toLowerCase()),
      BannerActionType.openSearch => true,
      BannerActionType.openUrl => target != null &&
          (target!.startsWith('https://') || target!.startsWith('http://')),
      BannerActionType.chain =>
        steps.isNotEmpty && steps.every((s) => s.isAllowed),
      BannerActionType.unknown => false,
    };
  }

  factory BannerAction.fromJson(Map<String, dynamic> json) {
    final type = BannerActionType.fromKey(json['type']?.toString());
    final rawSteps = json['steps'];
    final steps = rawSteps is List
        ? rawSteps
            .whereType<Map>()
            .map((m) => BannerAction.fromJson(Map<String, dynamic>.from(m)))
            .toList()
        : const <BannerAction>[];
    final rawParams = json['params'];
    return BannerAction(
      type: type,
      target: (json['target'] ?? json['id'] ?? json['route'] ?? json['url'])
          ?.toString()
          .trim(),
      params: rawParams is Map
          ? Map<String, dynamic>.from(rawParams)
          : const <String, dynamic>{},
      steps: steps,
    );
  }

  Map<String, dynamic> toJson() => {
        'type': switch (type) {
          BannerActionType.openContent => 'open_content',
          BannerActionType.openScreen => 'open_screen',
          BannerActionType.openTool => 'open_tool',
          BannerActionType.openSearch => 'open_search',
          BannerActionType.openUrl => 'open_url',
          BannerActionType.chain => 'chain',
          BannerActionType.unknown => 'unknown',
        },
        if (target != null) 'target': target,
        if (params.isNotEmpty) 'params': params,
        if (steps.isNotEmpty) 'steps': steps.map((s) => s.toJson()).toList(),
      };
}
