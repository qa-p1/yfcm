/// Names of the months.
const monthNames = [
  'January', 'February', 'March', 'April', 'May', 'June', 'July', //
  'August', 'September', 'October', 'November', 'December',
];

String two(int n) => '$n'.padLeft(2, '0');

/// `Today`, `Yesterday`, `3 May`, `3 May 2024`.
String dayWords(DateTime t, {DateTime? now}) {
  final n = now ?? DateTime.now();
  // Whole days of the calendar. Hours would count a day of 23 as none.
  final days = DateTime.utc(n.year, n.month, n.day).difference(DateTime.utc(t.year, t.month, t.day)).inDays;
  if (days == 0) return 'Today';
  if (days == 1) return 'Yesterday';
  return '${t.day} ${monthNames[t.month - 1]}${t.year == n.year ? '' : ' ${t.year}'}';
}

/// `3 May 2024`, always with its year.
String dateWords(DateTime t) => '${t.day} ${monthNames[t.month - 1]} ${t.year}';

/// `3 May`, `3 to 5 May`, `30 April to 2 May 2024`.
String spanWords(DateTime a, DateTime b, {DateTime? now}) {
  final (from, to) = a.isBefore(b) ? (a, b) : (b, a);
  final last = dayWords(to, now: now);
  if (from.year == to.year && from.month == to.month && from.day == to.day) return last;
  final year = to.year == (now ?? DateTime.now()).year ? '' : ' ${to.year}';
  final end = '${to.day} ${monthNames[to.month - 1]}$year';
  if (from.year == to.year && from.month == to.month) return '${from.day} to $end';
  final other = from.year == to.year ? '' : ' ${from.year}';
  return '${from.day} ${monthNames[from.month - 1]}$other to $end';
}

/// `3:07`, `21:00`.
String timeWords(DateTime t) => '${t.hour}:${two(t.minute)}';

/// `1 photo`, `12 photos`.
String counted(int n, String one, [String? many]) => '$n ${n == 1 ? one : many ?? '${one}s'}';

/// `640 KB`, `12.4 MB`, `3.1 GB`.
String sizeWords(int bytes) {
  if (bytes >= 1 << 30) return '${(bytes / (1 << 30)).toStringAsFixed(1)} GB';
  if (bytes >= 1 << 20) return '${(bytes / (1 << 20)).toStringAsFixed(bytes < 100 << 20 ? 1 : 0)} MB';
  return '${(bytes / 1024).ceil()} KB';
}
