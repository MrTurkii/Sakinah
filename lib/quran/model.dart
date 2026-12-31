typedef Json = Map<String, dynamic>;

int bounded(dynamic raw, int min, int max, [int? fallback]) =>
    (int.tryParse('$raw') ?? fallback ?? min).clamp(min, max);

String iso(DateTime date) => date.toIso8601String().substring(0, 10);

/// Count positions independently of page numbers so an arbitrary juz may start
/// a complete 604-page cycle, including the pages before that juz.
class Wird {
  final int read;
  late final int origin, days, day, first, through, sessions, base, value;
  late final bool byPages;
  late final String start;
  Wird(Json data, DateTime civilDate) : read = bounded(data['khatma'], 0, 604) {
    final cfg = data['plan'] is Map ? data['plan'] as Map : const {};
    final today = DateTime.utc(civilDate.year, civilDate.month, civilDate.day);
    origin = bounded(cfg['origin'], 1, 604);
    base = bounded(cfg['base'], 0, read, cfg.isEmpty ? read : 0);
    byPages = cfg['mode'] == 'pages';
    value = bounded(cfg['value'] ?? data['khatmaDays'], 1, 604, 30);
    final left = 604 - base;
    days = byPages
        ? (left / value).ceil().clamp(1, 604)
        : value.clamp(1, left == 0 ? 1 : left);
    final from = DateTime.tryParse('${cfg['start']}T00:00:00Z') ?? today;
    start = iso(from);
    day = (today.difference(from).inDays + 1).clamp(1, days);
    int total(int d) =>
        (base + (byPages ? d * value : (left * d / days).ceil())).clamp(0, 604);
    through = total(day);
    first = (total(day - 1) + 1).clamp(1, 604);
    sessions = bounded(cfg['sessions'], 1, (through - first + 1).clamp(1, 5));
  }
  int page(int pos) => (origin + pos - 2) % 604 + 1;
  int position(int page) => (page - origin) % 604 + 1;
  int get next => page((read + 1).clamp(1, 604));
  bool get done => read >= through;
  int boundary(int i) =>
      first - 1 + ((through - first + 1) * i / sessions).ceil();
  String range(int begin, int end) {
    final a = page(begin), b = page(end);
    return a == b
        ? 'صفحة $a'
        : a < b
        ? 'من صفحة $a إلى $b'
        : 'من صفحة $a إلى 604 ثم من 1 إلى $b';
  }

  String get title => read == 604
      ? 'أتممت الختمة'
      : done
      ? 'أتممت ورد اليوم'
      : 'ورد اليوم';
  String get label => done ? 'تقبّل الله منك' : range(read + 1, through);
}

Json wirdSnapshot(Json data, DateTime civilDate) {
  final w = Wird(data, civilDate);
  return {
    'title': w.title,
    'label': data['plan'] == null && w.read == 0 ? 'حدّد خطة ختمتك' : w.label,
    'progress': w.read / 604,
  };
}

String normalize(String s) => s
    .replaceAll(RegExp('[\\u064b-\\u065f\\u0670\\u06d6-\\u06edـ]'), '')
    .replaceAll(RegExp('[آأإٱ]'), 'ا')
    .replaceAll('ى', 'ي')
    .replaceAll('ة', 'ه');
String digits(int n) =>
    '$n'.split('').map((c) => '٠١٢٣٤٥٦٧٨٩'[int.parse(c)]).join();

typedef PageWord = ({int n, int a, int z});

class Hafs {
  final Json raw;
  Hafs(this.raw);
  late final pages = List<int>.from(raw['pages']);
  late final parts = List<int>.from(raw['juz']);
  late final surahs = List<Json>.from(raw['surahs']);
  late final verses = List<String>.from(raw['verses']);
  late final searchable = verses.map(normalize).toList();
  late final chapterOf = [
    -1,
    for (int s = 0; s < 114; s++) ...List<int>.filled(surahs[s]['count'], s),
  ];
  int page(int n) => pages.indexWhere((p) => p > n) - 1;
  int part(int n) => parts.indexWhere((p) => p > n) - 1;
  int number(int n) => n + 1 - (surahs[chapterOf[n]]['first'] as int);
  String name(int n) => surahs[chapterOf[n]]['name'];
  String label(int n) => '${name(n)} • ${number(n)}';
  String key(int n) => 'q:${chapterOf[n] + 1}:${number(n)}';
  String verse(int n) => verses[n - 1];
  String? audio(int n) => raw['audio']['$n'];
  List<int> colors(int n) => List<int>.from(raw['colors'][n - 1]);
  List<int> onPage(int p) => [for (int i = pages[p]; i < pages[p + 1]; i++) i];
  int offset(int n) => onPage(page(n))
      .takeWhile((i) => i < n)
      .fold<int>(0, (x, i) => x + verse(i).split(' ').length);

  // Use exactly the same delimiter as offset(). U+2009 occurs inside a word
  // in 2:72, where splitting on all whitespace would change the source text.
  static final _word = RegExp(r'[^ ]+');
  List<PageWord> pageWords(int p) => [
    for (final n in onPage(p))
      for (final m in _word.allMatches(verse(n)))
        (n: n, a: m.start, z: m.end),
  ];

  // A printed page can contain multiple surahs. Keep the page number and
  // absolute word offsets, but never fit two surahs into one reader screen.
  Iterable<(int, int)> sections(
    List<PageWord> words,
    bool Function(int start, int end) fits,
  ) sync* {
    var start = 0;
    while (start < words.length) {
      final chapter = chapterOf[words[start].n];
      var limit = start + 1;
      while (limit < words.length && chapterOf[words[limit].n] == chapter) {
        limit++;
      }
      while (start < limit) {
        var lo = start + 1, hi = limit, end = start + 1;
        while (lo <= hi) {
          final mid = (lo + hi) ~/ 2;
          if (fits(start, mid)) {
            end = mid;
            lo = mid + 1;
          } else {
            hi = mid - 1;
          }
        }
        yield (start, end);
        start = end;
      }
    }
  }

  List<int> chapterVerses(int n) {
    final s = surahs[chapterOf[n]];
    return List.generate(s['count'], (i) => (s['first'] as int) + i);
  }
}
