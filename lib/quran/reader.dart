part of 'quran.dart';

const _dayRules = [
  Color(0xff804100),
  Color(0xff6336a4),
  Color(0xff006a40),
  Color(0xff00627a),
  Color(0xff9e145d),
  Color(0xffa91616),
  Color(0xff244bb6),
];
const _nightRules = [
  Color(0xffffc17d), Color(0xffd9b3ff), Color(0xff87efb2),
  Color(0xff86e6fc), Color(0xffffa9cf), Color(0xffff9999), Color(0xffa1bcff),
];
typedef _Leaf = ({int start, int end, TextSpan span});

/// EveryAyah verse-by-verse folders. Local audio belongs to Alafasy alone.
enum QuranReciter {
  alafasy('مشاري راشد العفاسي', 'Alafasy_128kbps'),
  maher('ماهر المعيقلي', 'MaherAlMuaiqly128kbps'),
  dosari('ياسر الدوسري', 'Yasser_Ad-Dussary_128kbps'),
  sudais('عبد الرحمن السديس', 'Abdurrahmaan_As-Sudais_192kbps'),
  shuraim('سعود الشريم', 'Saood_ash-Shuraym_128kbps'),
  husary('محمود خليل الحصري', 'Husary_128kbps'),
  minshawy('محمد صديق المنشاوي', 'Minshawy_Murattal_128kbps'),
  abdulbasit('عبد الباسط عبد الصمد', 'Abdul_Basit_Murattal_192kbps'),
  huthaify('علي الحذيفي', 'Hudhaify_128kbps'),
  shatri('أبو بكر الشاطري', 'Abu_Bakr_Ash-Shaatree_128kbps'),
  rifai('هاني الرفاعي', 'Hani_Rifai_192kbps'),
  qatami('ناصر القطامي', 'Nasser_Alqatami_128kbps'),
  juhany('عبد الله عواد الجهني', 'Abdullaah_3awwaad_Al-Juhaynee_128kbps'),
  basfar('عبد الله بصفر', 'Abdullah_Basfar_192kbps'),
  matroud('عبد الله المطرود', 'Abdullah_Matroud_128kbps'),
  ajamy('أحمد العجمي', 'ahmed_ibn_ali_al_ajamy_128kbps'),
  jaber('علي جابر', 'Ali_Jaber_64kbps'),
  ghamdi('سعد الغامدي', 'Ghamadi_40kbps'),
  akhdar('إبراهيم الأخضر', 'Ibrahim_Akhdar_32kbps'),
  qahtani('خالد القحطاني', 'Khaalid_Abdullaah_al-Qahtaanee_192kbps'),
  ayyoub('محمد أيوب', 'Muhammad_Ayyoub_128kbps'),
  qasim('عبد المحسن القاسم', 'Muhsin_Al_Qasim_192kbps'),
  yassin('سهل ياسين', 'Sahl_Yassin_128kbps'),
  budair('صلاح البدير', 'Salah_Al_Budair_128kbps');

  const QuranReciter(this.label, this.folder);
  final String label, folder;

  static QuranReciter from(Object? key) => values.firstWhere(
    (r) => r.name == key, orElse: () => alafasy,
  );

  bool isLocal(Hafs b, int n) => this == alafasy && b.audio(n) != null;

  List<Source> sources(Hafs b, int n) {
    final surah = (b.chapterOf[n] + 1).toString().padLeft(3, '0');
    final verse = b.number(n).toString().padLeft(3, '0');
    return [
      if (isLocal(b, n)) AssetSource('audio/${b.audio(n)}.mp3'),
      UrlSource('https://everyayah.com/data/$folder/$surah$verse.mp3'),
      if (this == alafasy)
        UrlSource('https://cdn.islamic.network/quran/audio/64/ar.alafasy/$n.mp3'),
    ];
  }
}

Iterable<int> recitationOrder(List<int> verses, int times, bool each) sync* {
  final repetitions = times.clamp(1, 10);
  for (int pass = 0; pass < (each ? 1 : repetitions); pass++) {
    for (final n in verses) {
      for (int i = 0; i < (each ? repetitions : 1); i++) {
        yield n;
      }
    }
  }
}

/// One transport per attempt. A delayed completion from the previous source
/// must never advance a different ayah or revive a stopped recitation.
abstract interface class VerseAudio {
  Stream<void> get completed;
  Future<void> prepare(Source source);
  Future<void> pause();
  Future<void> resume();
  Future<void> dispose();
}

class DeviceVerseAudio implements VerseAudio {
  final _audio = AudioPlayer();
  @override
  Stream<void> get completed => _audio.onPlayerComplete;
  @override
  Future<void> prepare(Source source) => _audio.setSource(source);
  @override
  Future<void> pause() => _audio.pause();
  @override
  Future<void> resume() => _audio.resume();
  @override
  Future<void> dispose() => _audio.dispose();
}

class _Reader extends StatefulWidget {
  final SakinahStore store;
  final Hafs b;
  final VoidCallback openPlan;
  final int page, word;
  final VerseAudio Function() createAudio;
  final Future<Directory?> Function() audioDirectory;
  const _Reader({
    required this.store,
    required this.b,
    required this.openPlan,
    required this.page,
    required this.word,
    required this.createAudio,
    required this.audioDirectory,
  });
  @override
  State<_Reader> createState() => _Reading();
}

class _Reading extends State<_Reader> {
  bool get _night => store.data['nightPaper'] == true;
  Color get _ink => _night ? const Color(0xfff7f1e4) : const Color(0xff15160f);
  Color get _border => _night ? const Color(0xffeaca92) : const Color(0xff31552b);
  List<Color> get _rules => _night ? _nightRules : _dayRules;

  Hafs get b => widget.b;
  SakinahStore get store => widget.store;
  late int p = widget.page, anchor = widget.word;
  late double size = bounded(store.data['quranSize'], 17, 38, 24).toDouble();
  late bool tajwid = store.data['tajwid'] == true;
  List<PageWord> words = [];
  List<_Leaf> leaves = [];
  Object? measured;
  VerseAudio? player;
  Future<void> _released = Future.value();
  Completer<bool>? _waiting;
  Timer? _deadline;
  bool _paused = false, _canPause = false;
  bool _lastSection = false;
  int? reading;
  int token = 0;
  bool hidden = false;
  double swipe = 0;
  @override
  void dispose() {
    _cancel();
    super.dispose();
  }

  Future<void> _studyVerses(BuildContext ctx, List<int> refs) async {
    final before = store.data['verseNotes'];
    await showQuranMeanings(ctx, store, refs);
    if (mounted && before != store.data['verseNotes']) setState(() {});
  }

  TextSpan _span(int start, int end, double fs) {
    final children = <InlineSpan>[];
    for (int i = start; i < end; i++) {
      final w = words[i], n = w.n, v = b.number(n), text = b.verse(n);
      if (w.a == 0 && v == 1) {
        if (i > start) children.add(const TextSpan(text: '\n'));
        children.add(
          TextSpan(
            text: 'سورة ${b.name(n)}\n',
            style: TextStyle(
              color: _night ? const Color(0xff98e4ca) : const Color(0xff171811),
              fontSize: fs * 1.05,
              fontWeight: FontWeight.bold,
            ),
          ),
        );
        if (b.chapterOf[n] != 0 && b.chapterOf[n] != 8)
          children.add(
            TextSpan(
              text: '${b.verse(1)}\n',
              style: TextStyle(color: _ink, fontSize: fs * .93),
            ),
          );
      }
      final background = _verseHighlight(store, n, _night);
      final tint = background == null ? null : TextStyle(backgroundColor: background);
      int cursor = w.a;
      if (tajwid) {
        final spans = b.colors(n);
        for (int j = 0; j < spans.length; j += 3) {
          final a = spans[j].clamp(w.a, w.z), z = spans[j + 1].clamp(w.a, w.z);
          if (a >= z) continue;
          if (a > cursor)
            children.add(TextSpan(text: text.substring(cursor, a), style: tint));
          children.add(
            TextSpan(
              text: text.substring(a, z),
              style: TextStyle(color: _rules[spans[j + 2]], backgroundColor: background),
            ),
          );
          cursor = z;
        }
      }
      if (cursor < w.z)
        children.add(TextSpan(text: text.substring(cursor, w.z), style: tint));
      if (w.z == text.length)
        children.add(
          TextSpan(
            text: '\u00a0﴿${digits(v)}﴾',
            style: TextStyle(color: _border, fontSize: fs * .8),
          ),
        );
      if (n == 1 && w.z == text.length && i < end - 1) {
        // Al-Fatiha's basmala is verse 1. Keep its original tajwid and number.
        children.add(const TextSpan(text: '\n'));
      } else if (i < end - 1) {
        children.add(TextSpan(text: ' ', style: words[i + 1].n == n ? tint : null));
      }
    }
    return TextSpan(
      style: TextStyle(
        inherit: false,
        color: _ink,
        fontFamily: 'Amiri',
        fontSize: fs,
        height: 1.8,
      ),
      children: children,
    );
  }

  // Keep headings and the basmala centered, independent of verse alignment.
  Widget _render(TextSpan block) {
    final rows = <Widget>[];
    final line = <InlineSpan>[];
    void flush({bool center = false}) {
      if (line.isEmpty) return;
      final text = TextSpan(style: block.style, children: [...line]);
      final row = RichText(
        text: text,
        textAlign: center ? TextAlign.center : TextAlign.justify,
        textDirection: TextDirection.rtl,
      );
      rows.add(center && text.toPlainText().startsWith('سورة ')
          ? CustomPaint(painter: _SurahBand(text, _night), child: row)
          : row);
      line.clear();
    }

    for (final span in block.children!.cast<TextSpan>()) {
      final text = span.text!;
      if (!text.endsWith('\n')) {
        line.add(span);
        continue;
      }
      flush(center: text == '\n' && p == 1);
      if (text.length > 1) {
        line.add(TextSpan(text: text.trimRight(), style: span.style));
        flush(center: true);
      }
    }
    flush(center: p == 1 && line.isNotEmpty &&
        (line.last as TextSpan).text == '\u00a0﴿${digits(1)}﴾');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: rows,
    );
  }

  void measure(Size box, double scale) {
    final key = (box, p, size, tajwid, scale, _night, store.data['verseNotes']);
    if (key != measured) {
      _paginate(box, scale);
      measured = key;
    }
    anchor = anchor.clamp(0, words.length - 1);
    final n = words[anchor].n;
    final last = anchor >= leaves.last.start;
    if (last == _lastSection && store.data['readAt'] == p &&
        store.data['readWord'] == anchor && store.data['last'] == b.chapterOf[n] + 1) {
      return;
    }
    final snapshot = (p, anchor);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || snapshot != (p, anchor)) return;
      if (last != _lastSection) setState(() => _lastSection = last);
      if (store.data['readAt'] != p || store.data['readWord'] != anchor ||
          store.data['last'] != b.chapterOf[n] + 1) {
        store.patch({
          'readAt': p,
          'readWord': anchor,
          'last': b.chapterOf[n] + 1,
        });
      }
    });
  }

  void _paginate(Size box, double scale) {
    words = b.pageWords(p);
    final painter = TextPainter(
      textDirection: TextDirection.rtl,
      textAlign: TextAlign.justify,
    );
    bool fits(int start, int end) {
      painter.text = _span(start, end, size * scale);
      painter.layout(maxWidth: box.width - 1);
      return painter.height <= box.height - 1;
    }
    try {
      leaves = [
        for (final (start, end) in b.sections(words, fits))
          (start: start, end: end, span: _span(start, end, size * scale)),
      ];
    } finally {
      painter.dispose();
    }
  }

  void move(int direction) {
    if (leaves.isEmpty) return;
    stop();
    final i = leaves.indexWhere((l) => l.end > anchor) + direction;
    if (i < 0 && p == 1 || i == leaves.length && p == 604) return;
    setState(() {
      hidden = false;
      if (i < 0) {
        p--;
        anchor = 9999;
      } else if (i == leaves.length) {
        p++;
        anchor = 0;
      } else {
        anchor = leaves[i].start;
      }
    });
  }

  void _release() {
    _deadline?.cancel();
    final wait = _waiting;
    if (wait != null && !wait.isCompleted) wait.complete(false);
    _waiting = null;
    _canPause = _paused = false;
    final previous = player;
    player = null;
    if (previous != null) {
      _released = previous.dispose().catchError((Object _) {});
    }
  }

  void _cancel() {
    token++;
    _release();
  }

  void stop() {
    _cancel();
    if (reading != null) setState(() => reading = null);
  }

  void _watch(Completer<bool> wait) {
    _deadline?.cancel();
    _deadline = Timer(const Duration(minutes: 6), () {
      if (!wait.isCompleted) wait.complete(false);
    });
  }

  Future<void> _pauseOrResume() async {
    final audio = player, wait = _waiting;
    if (!_canPause || audio == null || wait == null || wait.isCompleted) return;
    setState(() => _canPause = false);
    try {
      await (_paused ? audio.resume() : audio.pause())
          .timeout(const Duration(seconds: 12));
      if (!mounted || _waiting != wait || wait.isCompleted) return;
      setState(() {
        _canPause = true;
        _paused = !_paused;
        if (_paused) {
          _deadline?.cancel();
        } else {
          _watch(wait);
        }
      });
    } catch (_) {
      if (!wait.isCompleted) wait.complete(false);
    }
  }

  RecitationFiles? recitationFiles;
  late final Future<void> _indexed = _indexAudio();

  @override
  void initState() {
    super.initState();
    unawaited(_indexed);
  }

  Future<void> _indexAudio() async {
    try {
      final base = await widget.audioDirectory();
      if (!mounted || base == null) return;
      final files = RecitationFiles(Directory('${base.path}/sakinah/recitations'));
      await files.index();
      if (mounted) setState(() => recitationFiles = files);
    } catch (_) {
      // Playback from assets and the network remains available.
    }
  }

  bool localAudio(int n) => reciter.isLocal(b, n) || recitationFiles?.lookup(reciter,n) != null;

  QuranReciter get reciter => QuranReciter.from(store.data['quranReciter']);
  int get repeats => bounded(store.data['quranRepeats'], 1, 10);
  bool get repeatEach => store.data['quranRepeatEach'] == true;

  Future<void> configureRecitation() async {
    final chapter = currentChapter;
    final count = chapter.length;
    var selected = reciter, times = repeats, each = repeatEach;
    var start = b.number(visibleNumber), end = count;
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) {
          Widget number(String title, int value, int first, int last,
              ValueChanged<int> onChanged) {
            return DropdownButtonFormField<int>(
              key: ValueKey((title, value, first, last)),
              initialValue: value,
              isExpanded: true,
              menuMaxHeight: 280,
              decoration: InputDecoration(labelText: title),
              items: [
                for (int i = first; i <= last; i++)
                  DropdownMenuItem(value: i, child: Text(digits(i))),
              ],
              onChanged: (i) {
                if (i != null) update(() => onChanged(i));
              },
            );
          }

          return AlertDialog(
            title: const Text('القارئ والتكرار'),
            content: SizedBox(
              width: 400,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DropdownButtonFormField<QuranReciter>(
                      key: const ValueKey('reciter-choice'),
                      initialValue: selected,
                      isExpanded: true,
                      menuMaxHeight: 320,
                      decoration: const InputDecoration(labelText: 'القارئ'),
                      items: [
                        for (final r in QuranReciter.values)
                          DropdownMenuItem(
                            value: r,
                            child: Text(r.label, overflow: TextOverflow.ellipsis),
                          ),
                      ],
                      onChanged: (r) {
                        if (r != null) update(() => selected = r);
                      },
                    ),
                    const SizedBox(height: 16),
                    number('عدد مرات التشغيل', times, 1, 10, (v) => times = v),
                    if (times > 1)
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(each ? 'تكرار كل آية' : 'تكرار المقطع كاملًا'),
                        value: each,
                        onChanged: (v) => update(() => each = v),
                      ),
                    const Divider(height: 28),
                    Text('نطاق التشغيل الآن • سورة ${b.name(chapter.first)}'),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(child: number('من آية', start, 1, count, (v) {
                          start = v;
                          if (end < v) end = v;
                        })),
                        const SizedBox(width: 12),
                        Expanded(child: number('إلى آية', end, start, count, (v) => end = v)),
                      ],
                    ),
                    Wrap(children: [
                      TextButton(
                        onPressed: () => update(() => end = start),
                        child: const Text('آية واحدة'),
                      ),
                      TextButton(
                        onPressed: () => update(() {start = 1; end = count;}),
                        child: const Text('السورة كاملة'),
                      ),
                    ]),
                    FutureBuilder<void>(
                      future: _indexed,
                      builder: (_, state) {
                        if (state.connectionState != ConnectionState.done) {
                          return const Text('جارٍ فحص التنزيلات…');
                        }
                        if (recitationFiles == null) {
                          return const Text('تعذّر فتح مجلد التنزيلات.');
                        }
                        return _DownloadPanel(recitationFiles!, selected, b, chapter, stop,
                            key: ValueKey(selected));
                      },
                    ),
                    const Text('مصدر التلاوات • EveryAyah'),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('حفظ')),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('تشغيل')),
            ],
          );
        },
      ),
    );
    if (!mounted) return;
    setState(() {});
    if (result == null) return;
    stop();
    await store.patch({
      'quranReciter': selected.name,
      'quranRepeats': times,
      'quranRepeatEach': each,
    });
    if (!mounted) return;
    setState(() {});
    if (result) await play(chapter.sublist(start - 1, end));
  }

  Future<void> play(List<int> refs) async {
    if (reading != null) {
      stop();
      return;
    }
    if (refs.isEmpty) return;
    final run = ++token;
    try {
      if (!reciter.isLocal(b, refs.first)) await _indexed;
      if (!mounted || run != token) return;
      final voice = reciter;
      for (final n in recitationOrder(refs, repeats, repeatEach)) {
        if (!mounted || run != token) return;
        setState(() {
          reading = n;
          p = b.page(n);
          anchor = b.offset(n);
        });
        final cached = recitationFiles?.lookup(voice,n);
        final sources = <Source>[
          if (cached != null) DeviceFileSource(cached.path),
          ...voice.sources(b, n),
        ];
        for (final src in sources) {
          await _released;
          if (!mounted || run != token) return;
          final audio = player = widget.createAudio();
          final finish = _waiting = Completer<bool>();
          void complete(bool ok) {
            if (!finish.isCompleted) finish.complete(ok);
          }
          final sub = audio.completed.listen((_) => complete(true),
              onError: (Object _) => complete(false));
          var started = false;
          try {
            await audio.prepare(src).timeout(const Duration(seconds: 12));
            if (!mounted || run != token) return;
            await audio.resume().timeout(const Duration(seconds: 12));
            if (!mounted || run != token) return;
            started = true;
            setState(() => _canPause = true);
            _watch(finish);
            final ok = await finish.future;
            if (!mounted || run != token) return;
            if (!ok) throw StateError('Recitation interrupted');
            break;
          } catch (_) {
            // Never replay a partially heard verse on timeout.
            if (started || src == sources.last) rethrow;
          } finally {
            // Detach before closing the audio event stream. A closed stream's
            // cancellation future is not a signal that the player has stopped.
            // The player disposal below is the actual playback barrier.
            unawaited(sub.cancel().catchError((Object _) {}));
            if (_waiting == finish) _release();
            await _released;
          }
        }
      }
    } catch (error, trace) {
      assert(() {
        debugPrint('Recitation failed: ${error.runtimeType}');
        debugPrintStack(stackTrace: trace, maxFrames: 6);
        return true;
      }());
      if (mounted && run == token)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'تعذّر تشغيل التلاوة. بعض الآيات تحتاج إلى الإنترنت.',
            ),
          ),
        );
    } finally {
      if (mounted && run == token) stop();
    }
  }

  int get visibleNumber => reading ??
      (words.isEmpty ? b.pages[p] : words[anchor.clamp(0, words.length - 1)].n);
  List<int> get currentChapter => b.chapterVerses(visibleNumber);

  void _skip(int delta, {bool chapter = false}) {
    final current = reading;
    if (current == null) return;
    final target = chapter
        ? b.surahs[b.chapterOf[current] + delta]['first'] as int
        : current + delta;
    stop();
    unawaited(play(b.chapterVerses(target).sublist(b.number(target) - 1)));
  }

  Future<void> studyChapter() async {
    final verses = currentChapter;
    final study = await (_glosses ??= _load('meanings'));
    if (!mounted) return;
    String query = '';
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) {
          final results = verses
              .where(
                (n) =>
                    query.isEmpty ||
                    query == '${b.number(n)}' ||
                    query == digits(b.number(n)) ||
                    b.searchable[n - 1].contains(query) ||
                    normalize(study['seraj']['text'][n - 1]).contains(query),
              )
              .toList();
          return Padding(
            padding: EdgeInsets.only(
              left: 16,
              right: 16,
              bottom: MediaQuery.viewInsetsOf(ctx).bottom,
            ),
            child: FractionallySizedBox(
              heightFactor: .85,
              child: Column(
                children: [
                  Text(
                    'معاني سورة ${b.name(verses.first)}',
                    style: Theme.of(ctx).textTheme.titleLarge,
                  ),
                  TextField(
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText: 'كلمة أو رقم آية',
                    ),
                    onChanged: (q) => update(() => query = normalize(q.trim())),
                  ),
                  if (results.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(12),
                      child: Text('لا توجد نتائج'),
                    ),
                  Expanded(
                    child: ListView.builder(
                      itemCount: results.length,
                      itemBuilder: (_, i) {
                        final n = results[i];
                        final gloss = study['seraj']['text'][n - 1] as String;
                        return ListTile(
                          title: Text('الآية ${b.number(n)}'),
                          subtitle: Text(
                            gloss.trim().isEmpty ? b.verse(n) : gloss,
                            style: const TextStyle(fontSize: 17, height: 1.65),
                          ),
                          onTap: () => _studyVerses(ctx, [n]),
                          trailing: IconButton(
                            icon: const Icon(Icons.menu_book),
                            tooltip: 'انتقال إلى الآية',
                            onPressed: () {
                              Navigator.pop(ctx);
                              stop();
                              setState(() {
                                p = b.page(n);
                                anchor = b.offset(n);
                                hidden = false;
                                measured = null;
                              });
                            },
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> legend() => showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('دليل ألوان التجويد'),
      content: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (i, name) in [
              'التفخيم والترقيق',
              'علاقات الحروف',
              'النون والتنوين',
              'الميم الساكنة',
              'المشددتان',
              'المد',
              'القلقلة',
            ].indexed)
              ListTile(
                leading: CircleAvatar(radius: 9, backgroundColor: _rules[i]),
                title: Text(name),
              ),
            const Text(
              'تلوين آلي تقريبي لرواية حفص اعتمادًا على قواعد Quranpedia. يُرجع في الأداء إلى معلّم متقن.',
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('إغلاق'),
        ),
      ],
    ),
  );
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: _night ? const Color(0xff0e1916) : const Color(0xffefece1),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 800),
          child: Column(
            children: [
              Row(
                children: [
                  BackButton(color: _ink),
                  Expanded(
                    child: Text(
                      'المصحف  •  الجزء ${b.part(b.pages[p])}',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: _ink),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    color: _ink,
                    key: const ValueKey('recitation-settings'),
                    tooltip: 'القارئ والتكرار • ${reciter.label}',
                    onPressed: configureRecitation,
                    icon: const Icon(Icons.headphones_outlined),
                  ),
                  PopupMenuButton<String>(
                    iconColor: _ink,
                    onSelected: (s) {
                      if (s == 'study') {
                        studyChapter();
                        return;
                      }
                      if (s == 'listen') {
                        play(currentChapter);
                        return;
                      }
                      if (s == 'legend') {
                        legend();
                        return;
                      }
                      if (s == 'plan') {
                        Navigator.pop(context);
                        widget.openPlan();
                        return;
                      }
                      setState(() {
                        if (s == 'paper') store.patch({'nightPaper': !_night});
                        if (s == 'color') {
                          tajwid = !tajwid;
                          store.patch({'tajwid': tajwid});
                        }
                        if (s == 'practice') hidden = !hidden;
                        if (s == '+' || s == '-') {
                          size = (size + (s == '+' ? 2 : -2)).clamp(17, 38);
                          store.patch({'quranSize': size.toInt()});
                        }
                      });
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: 'paper',
                        child: Text(_night ? 'ورق المصحف' : 'القراءة الليلية'),
                      ),
                      const PopupMenuItem(
                        value: 'study',
                        child: Text('بحث في معاني السورة'),
                      ),
                      PopupMenuItem(
                        value: 'listen',
                        child: Text(
                          reading != null
                              ? 'إيقاف التلاوة'
                              : currentChapter.any((n) => !localAudio(n))
                              ? 'استماع للسورة عبر الإنترنت'
                              : 'استماع للسورة بلا إنترنت',
                        ),
                      ),
                      if (tajwid)
                        const PopupMenuItem(
                          value: 'legend',
                          child: Text('دليل ألوان التجويد'),
                        ),
                      const PopupMenuItem(
                        value: '+',
                        child: Text('تكبير الخط'),
                      ),
                      const PopupMenuItem(
                        value: '-',
                        child: Text('تصغير الخط'),
                      ),
                      PopupMenuItem(
                        value: 'color',
                        child: Text(
                          tajwid
                              ? 'إخفاء ألوان التجويد'
                              : 'ألوان التجويد التقريبية',
                        ),
                      ),
                      PopupMenuItem(
                        value: 'practice',
                        child: Text(hidden ? 'كشف النص' : 'إخفاء النص للتسميع'),
                      ),
                      const PopupMenuItem(
                        value: 'plan',
                        child: Text('خطة الختمة'),
                      ),
                    ],
                  ),
                ],
              ),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, layout) {
                    final height = layout.maxHeight - 112;
                    if (height <= 80 || layout.maxWidth < 160)
                      return Center(
                        child: Text(
                          'وسّع النافذة لعرض المصحف',
                          style: TextStyle(color: _ink),
                        ),
                      );
                    if (store.data['quranSize'] == null) {
                      size = layout.maxWidth >= 640 && height >= 420 ? 32 : 24;
                    }
                    final fs = MediaQuery.textScalerOf(context).scale(size);
                    measure(Size(layout.maxWidth - 48, height), fs / size);
                    final index = leaves.indexWhere((l) => l.end > anchor);
                    final leaf = leaves[index];
                    final playing = reading;
                    final refs = playing == null
                        ? words.sublist(leaf.start, leaf.end)
                            .map((w) => w.n).toSet().toList()
                        : [playing];
                    final n = visibleNumber;
                    // A long verse can span several screens. While listening
                    // show the complete exact verse, even on a narrow phone.
                    final block = playing == null ? leaf.span
                        : _span(anchor, words.lastIndexWhere((w) => w.n == playing) + 1, fs);
                    final mark = b.key(n);
                    return Column(
                      children: [
                        SizedBox(
                          height: 48,
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                if (playing != null) ...[
                                  IconButton(
                                    color: _ink,
                                    tooltip: 'إيقاف التلاوة',
                                    onPressed: stop,
                                    icon: const Icon(Icons.stop_circle_outlined),
                                  ),
                                  IconButton(
                                    color: _ink,
                                    tooltip: _paused ? 'استئناف التلاوة' : 'إيقاف مؤقت',
                                    onPressed: _canPause ? _pauseOrResume : null,
                                    icon: Icon(_paused ? Icons.play_arrow : Icons.pause),
                                  ),
                                  for (final d in [-1, 1])
                                    IconButton(
                                      color: _ink,
                                      tooltip: d < 0 ? 'الآية السابقة' : 'الآية التالية',
                                      onPressed: playing + d < 1 || playing + d > b.verses.length
                                          ? null : () => _skip(d),
                                      icon: Icon(d < 0 ? Icons.skip_previous : Icons.skip_next),
                                    ),
                                  for (final d in [-1, 1])
                                    IconButton(
                                      color: _ink,
                                      tooltip: d < 0 ? 'السورة السابقة' : 'السورة التالية',
                                      onPressed: b.chapterOf[playing] + d < 0 ||
                                              b.chapterOf[playing] + d >= b.surahs.length
                                          ? null : () => _skip(d, chapter: true),
                                      icon: Icon(d < 0 ? Icons.fast_rewind : Icons.fast_forward),
                                    ),
                                ],
                                TextButton.icon(
                                  style: TextButton.styleFrom(
                                    foregroundColor: _ink,
                                  ),
                                  onPressed: () =>
                                      _studyVerses(context, refs),
                                  icon: const Icon(Icons.auto_stories_outlined),
                                  label: const Text('معاني الكلمات'),
                                ),
                                if (playing == null) IconButton(
                                  color: _ink,
                                  onPressed: () => play(refs),
                                  tooltip: refs.any((a) => !localAudio(a))
                                      ? 'تلاوة ${reciter.label} عبر الإنترنت'
                                      : 'تلاوة ${reciter.label} بلا إنترنت',
                                  icon: const Icon(Icons.volume_up_outlined),
                                ),
                                IconButton(
                                  color: _ink,
                                  onPressed: () => _share(
                                    context,
                                    refs
                                        .map(
                                          (a) =>
                                              '﴿${b.verse(a)}﴾\n${b.label(a)}',
                                        )
                                        .join('\n\n'),
                                  ),
                                  icon: const Icon(Icons.share_outlined),
                                  tooltip: 'مشاركة آيات الشاشة',
                                ),
                                ListenableBuilder(
                                  listenable: store,
                                  builder: (_, __) => IconButton(
                                    color: _ink,
                                    onPressed: () =>
                                        _toggle(store, 'marks', mark),
                                    icon: Icon(
                                      _ids(store, 'marks').contains(mark)
                                          ? Icons.bookmark
                                          : Icons.bookmark_border,
                                    ),
                                    tooltip: 'علامة عند ${b.label(n)}',
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        Expanded(
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onHorizontalDragStart: (_) => swipe = 0,
                            onHorizontalDragUpdate: (d) => swipe += d.delta.dx,
                            onHorizontalDragEnd: (d) {
                              if (swipe.abs() > 32 ||
                                  d.velocity.pixelsPerSecond.dx.abs() > 350)
                                move(swipe >= 0 ? 1 : -1);
                            },
                            child: Container(
                              margin: const EdgeInsets.symmetric(horizontal: 8),
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: p.isOdd ? Alignment.centerLeft : Alignment.centerRight,
                                  end: p.isOdd ? Alignment.centerRight : Alignment.centerLeft,
                                  stops: const [0, .055, .74, 1],
                                  colors: _night
                                      ? const [Color(0xff11201c), Color(0xff192925), Color(0xff192925), Color(0xff13231e)]
                                      : const [Color(0xfff8f6e9), Color(0xfffffef7), Color(0xfffffef9), Color(0xffebe9de)],
                                ),
                                boxShadow: const [BoxShadow(color: Color(0x22000000), blurRadius: 5)],
                              ),
                              child: Center(
                                child: hidden
                                    ? FilledButton(
                                        onPressed: () =>
                                            setState(() => hidden = false),
                                        child: const Text('كشف الآيات'),
                                      )
                                    : SizedBox(
                                        width: layout.maxWidth - 48,
                                        child: SingleChildScrollView(
                                          key: ValueKey((p, index, playing)),
                                          child: _render(block),
                                        ),
                                      ),
                              ),
                            ),
                          ),
                        ),
                        SizedBox(
                          height: 34,
                          child: Row(
                            children: [
                              IconButton(
                                padding: EdgeInsets.zero,
                                color: _ink,
                                onPressed: () => move(-1),
                                icon: const Icon(Icons.chevron_left),
                                tooltip: 'السابق',
                              ),
                              Expanded(
                                child: Text(
                                  '${reading != null ? b.label(reading!) : b.name(n)}  •  ص $p${leaves.length > 1 ? '  (${index + 1}/${leaves.length})' : ''}',
                                  maxLines: 1,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: _ink),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              IconButton(
                                padding: EdgeInsets.zero,
                                color: _ink,
                                onPressed: () => move(1),
                                icon: const Icon(Icons.chevron_right),
                                tooltip: 'التالي',
                              ),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
              ListenableBuilder(
                listenable: store,
                builder: (context, _) {
                  final w = Wird(store.data, PrayerEngine(PrayerSettings.fromJson(store.data)).local(DateTime.now()));
                  if (store.data['plan'] == null ||
                      p != w.next ||
                      w.read == 604)
                    return const SizedBox.shrink();
                  return TextButton.icon(
                    style: TextButton.styleFrom(foregroundColor: _ink),
                    onPressed: () {
                      if (!_lastSection ||
                          leaves.isEmpty ||
                          anchor < leaves.last.start) {
                        move(1);
                        return;
                      }
                      stop();
                      store.patch({'khatma': w.read + 1});
                      if (w.read < 603)
                        setState(() {
                          p = p % 604 + 1;
                          anchor = 0;
                        });
                    },
                    icon: Icon(_lastSection ? Icons.done : Icons.arrow_forward),
                    label: Text(
                      _lastSection ? 'أتممت الصفحة $p' : 'متابعة الصفحة $p',
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

// Keep the ornament outside the measured title, including at large text sizes.
class _SurahBand extends CustomPainter {
  const _SurahBand(this.title, this.night);
  final TextSpan title;
  final bool night;

  @override
  void paint(Canvas canvas, Size size) {
    final measure = TextPainter(text: title, textDirection: TextDirection.rtl)
      ..layout();
    final w = (size.width - measure.width) / 2 - 10;
    measure.dispose();
    final h = size.height - 4;
    if (w < 8 || h < 8) return;
    final rule = Paint()
      ..style = PaintingStyle.stroke
      ..color = night ? const Color(0xffb6cd99) : const Color(0xff475c35);
    canvas.save();
    canvas.translate(0, 2);
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, h), rule);
    canvas.drawRect(Rect.fromLTWH(2, 2, size.width - 4, h - 4), rule..strokeWidth = .5);
    for (int side = 0; side < 2; side++) {
      canvas.save();
      if (side == 1) {
        canvas.translate(size.width, 0);
        canvas.scale(-1, 1);
      }
      canvas.translate(3, 3);
      canvas.scale((w - 3) / 100, (h - 6) / 36);
      final panel = Path()
        ..moveTo(0, 0)..lineTo(100, 0)
        ..cubicTo(85, 1, 96, 13, 77, 18)
        ..cubicTo(96, 23, 85, 35, 100, 36)
        ..lineTo(0, 36)..close();
      canvas.drawPath(panel, Paint()..color = night ? const Color(0xff245238) : const Color(0xff509b52));
      canvas.drawPath(panel, rule);
      final vine = Paint()
        ..color = const Color(0xfffff6cf)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1;
      for (int half = 0; half < 2; half++) {
        final branch = Path()
          ..moveTo(2,18)..cubicTo(13,17,16,1,31,6)
          ..cubicTo(46,11,49,23,68,14)
          ..cubicTo(85,4,62,0,59,9)
          ..cubicTo(58,14,68,12,66,8)
          ..moveTo(9,18)..cubicTo(24,17,33,24,51,7)
          ..quadraticBezierTo(57,2,61,4)
          ..moveTo(17,17)..cubicTo(21,4,38,12,30,15)
          ..quadraticBezierTo(25,17,26,13)
          ..moveTo(44,14)..quadraticBezierTo(35,7,42,3)
          ..quadraticBezierTo(49,7,44,14);
        canvas.drawPath(branch, vine);
        canvas.translate(0,36);
        canvas.scale(1,-1);
      }
      canvas.restore();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SurahBand old) => old.title != title || old.night != night;
}
