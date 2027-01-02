/// Upstream publication lifecycle state.
enum PublishingStatus {
  releasing('Releasing'),
  finished('Finished'),
  hiatus('Hiatus'),
  upcoming('Upcoming'),
  unknown('Unknown');

  const PublishingStatus(this.label);

  final String label;

  static PublishingStatus fromKey(String? key) {
    switch (key?.toUpperCase()) {
      case 'RELEASING':
        return PublishingStatus.releasing;
      case 'FINISHED':
      case 'CANCELLED':
      case 'DISCONTINUED':
        return PublishingStatus.finished;
      case 'HIATUS':
        return PublishingStatus.hiatus;
      case 'NOT_YET_RELEASED':
      case 'UPCOMING':
        return PublishingStatus.upcoming;
      default:
        return PublishingStatus.values.firstWhere(
          (value) => value.name == key,
          orElse: () => PublishingStatus.unknown,
        );
    }
  }
}
