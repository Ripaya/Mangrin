/// User reading status for tracked items in the local library.
enum ReadingStatus {
  reading('Reading', 'Reading'),
  planToRead('Plan to Read', 'Plan'),
  completed('Completed', 'Done'),
  onHold('On Hold', 'Hold'),
  dropped('Dropped', 'Dropped');

  const ReadingStatus(this.label, this.shortLabel);

  final String label;
  final String shortLabel;

  static ReadingStatus fromKey(String? key) {
    return ReadingStatus.values.firstWhere(
      (status) => status.name == key,
      orElse: () => ReadingStatus.reading,
    );
  }
}
