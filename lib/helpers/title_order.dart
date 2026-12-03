/// One fixed order for chapters and materials, used by BOTH data
/// sources (Firestore and SQLite).
///
/// Without it, Firestore returns documents by their random document
/// ID and SQLite by insertion order, so the list order could differ
/// between configurations. The automated test taps fixed screen
/// positions, so a different order would open a different chapter or
/// video.
///
/// "Natural" order: numbers inside titles are compared as numbers,
/// so "Chapter 2" comes before "Chapter 10".
int compareTitles(Object? a, Object? b) {
  final x = (a ?? '').toString().toLowerCase();
  final y = (b ?? '').toString().toLowerCase();

  final re = RegExp(r'(\d+)|(\D+)');
  final px = re.allMatches(x).map((m) => m.group(0)!).toList();
  final py = re.allMatches(y).map((m) => m.group(0)!).toList();

  for (var i = 0; i < px.length && i < py.length; i++) {
    final nx = int.tryParse(px[i]);
    final ny = int.tryParse(py[i]);
    final c = (nx != null && ny != null)
        ? nx.compareTo(ny)
        : px[i].compareTo(py[i]);
    if (c != 0) return c;
  }
  return px.length.compareTo(py.length);
}

/// Returns a sorted copy (query results may be read-only).
List<T> sortedByTitle<T>(Iterable<T> items, Object? Function(T) title) {
  final list = List<T>.of(items);
  list.sort((a, b) => compareTitles(title(a), title(b)));
  return list;
}
