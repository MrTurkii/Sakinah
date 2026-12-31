import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:sakinah/storage/store.dart';
import 'package:sakinah/prayer/prayer.dart';
import 'model.dart';
export 'model.dart' show wirdSnapshot;
part 'reader.dart';
part 'downloads.dart';
part 'plan.dart';
part 'notes.dart';

Future<Json> _load(String path) async => jsonDecode(
  await rootBundle.loadString('assets/data/quran/$path.json', cache: false),
);
Future<Hafs>? _cached;
Future<Hafs> _book() => _cached ??= _load('hafs').then(Hafs.new);
Future<Json>? _glosses;
@visibleForTesting
void mockQuranBundle(Json hafs, Json words) {
  _cached = Future.value(Hafs(hafs));
  _glosses = Future.value(words);
}

Future<void> _share(BuildContext context, String value) async {
  final box = context.findRenderObject() as RenderBox;
  try {
    final result = await SharePlus.instance.share(
      ShareParams(
        text: value,
        sharePositionOrigin: box.localToGlobal(Offset.zero) & box.size,
      ),
    );
    if (result.status != ShareResultStatus.unavailable) return;
  } catch (_) {}
  await Clipboard.setData(ClipboardData(text: value));
  if (context.mounted)
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('نُسخ النص للمشاركة')));
}

List<String> _ids(SakinahStore store, String key) => store.data[key] is List
    ? (store.data[key] as List).whereType<String>().toList()
    : [];
void _toggle(SakinahStore store, String key, String id) {
  final ids = _ids(store, key);
  if (!ids.remove(id)) ids.add(id);
  store.patch({key: ids});
}

Future<void> showQuranMeanings(
  BuildContext context,
  SakinahStore store,
  List<int> absoluteVerses,
) async {
  final refs = absoluteVerses
      .where((n) => n >= 1 && n <= 6236)
      .toSet()
      .toList();
  if (refs.isEmpty) return;
  await showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => FractionallySizedBox(
      heightFactor: .83,
      child: FutureBuilder(
        future: Future.wait<dynamic>([_book(), _glosses ??= _load('meanings')]),
        builder: (context, s) {
          if (s.hasError)
            return const Center(child: Text('تعذّر فتح التفسير المحلي'));
          if (!s.hasData)
            return const Center(child: CircularProgressIndicator());
          final Hafs b = s.data![0];
          final Json study = s.data![1];
          return ListView.builder(
            padding: const EdgeInsets.all(20),
            itemCount: refs.length,
            itemBuilder: (context, i) {
              final n = refs[i];
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          b.label(n),
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                      ListenableBuilder(
                        listenable: store,
                        builder: (_, __) => IconButton(
                          tooltip: 'علامة القراءة',
                          icon: Icon(
                            _ids(store, 'marks').contains(b.key(n))
                                ? Icons.bookmark
                                : Icons.bookmark_outline,
                          ),
                          onPressed: () => _toggle(store, 'marks', b.key(n)),
                        ),
                      ),
                      IconButton(
                        onPressed: () =>
                            _share(context, '﴿${b.verse(n)}﴾\n${b.label(n)}'),
                        icon: const Icon(Icons.share_outlined),
                        tooltip: 'مشاركة الآية',
                      ),
                    ],
                  ),
                  ListenableBuilder(
                    listenable: store,
                    builder: (ctx, _) {
                      final text = _noteText(store, n);
                      final night = Theme.of(ctx).brightness == Brightness.dark;
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SelectableText(
                            b.verse(n),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              backgroundColor: _verseHighlight(store, n, night),
                              fontFamily: 'Amiri',
                              fontSize: 25,
                              height: 1.85,
                            ),
                          ),
                          if (text.isNotEmpty)
                            ListTile(
                              title: const Text('ملاحظتي'),
                              subtitle: Text(text),
                            ),
                          Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: TextButton.icon(
                              key: ValueKey('note-$n'),
                              onPressed: () => _editNote(ctx, store, b, n),
                              icon: const Icon(Icons.edit_note_outlined),
                              label: Text(_notes(store).containsKey('$n')
                                  ? 'تعديل الملاحظة والتظليل'
                                  : 'ملاحظة وتظليل'),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                  for (final key in ['seraj', 'moyassar']) ...[
                    const SizedBox(height: 16),
                    Text(
                      key == 'seraj' ? 'معاني الكلمات' : 'التفسير الميسّر',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    SelectableText(
                      (study[key]['text'][n - 1] as String).trim().isEmpty
                          ? 'لا يوجد شرح مفردات مستقل لهذه الآية في السراج.'
                          : study[key]['text'][n - 1],
                      style: const TextStyle(height: 1.8, fontSize: 17),
                    ),
                    TextButton(
                      onPressed: () async {
                        final url = Uri.parse(
                          '${study[key]['url']}${b.chapterOf[n] + 1}/${b.number(n)}',
                        );
                        try {
                          if (await launchUrl(
                            url,
                            mode: LaunchMode.externalApplication,
                          ))
                            return;
                        } catch (_) {}
                        if (context.mounted)
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('تعذّر فتح رابط المصدر'),
                            ),
                          );
                      },
                      child: Text(
                        '${study[key]['title']} • موسوعة القرآن الكريم ↗',
                      ),
                    ),
                  ],
                  const Divider(height: 32),
                ],
              );
            },
          );
        },
      ),
    ),
  );
}

Future<void> openQuranReader(
  BuildContext context,
  SakinahStore store,
  VoidCallback openPlan, {
  int? page,
  int? verse,
  VerseAudio Function() createAudio = DeviceVerseAudio.new,
  Future<Directory?> Function() audioDirectory = getApplicationSupportDirectory,
}) async {
  final b = await _book();
  if (!context.mounted) return;
  await Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => _Reader(
        store: store,
        b: b,
        createAudio: createAudio,
        audioDirectory: audioDirectory,
        openPlan: openPlan,
        page: verse == null
            ? page ?? bounded(store.data['readAt'], 1, 604)
            : b.page(verse),
        word: verse != null
            ? b.offset(verse)
            : page != null
            ? 0
            : bounded(store.data['readWord'], 0, 9999),
      ),
    ),
  );
}

class QuranPage extends StatefulWidget {
  final SakinahStore store;
  final VoidCallback openPlan;
  final bool resume;
  const QuranPage({
    super.key,
    required this.store,
    required this.openPlan,
    this.resume = false,
  });
  @override
  State<QuranPage> createState() => _Index();
}

class _Index extends State<QuranPage> {
  String query = '';
  int tab = 0;
  @override
  void initState() {
    super.initState();
    if (widget.resume) _resume();
  }

  @override
  void didUpdateWidget(QuranPage old) {
    super.didUpdateWidget(old);
    if (widget.resume && !old.resume) _resume();
  }

  void _resume() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) _read();
  });
  void _read({int? page, int? verse}) => openQuranReader(
    context,
    widget.store,
    widget.openPlan,
    page: page,
    verse: verse,
  );
  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _book(),
    builder: (context, s) {
      if (s.hasError) return const Center(child: Text('تعذّر تحميل المصحف'));
      if (!s.hasData) return const Center(child: CircularProgressIndicator());
      final b = s.data!;
      return ListenableBuilder(
        listenable: widget.store,
        builder: (context, _) {
          final last = bounded(widget.store.data['readAt'], 1, 604);
          final marks = _ids(widget.store, 'marks');
          final numbers = tab == 3
              ? _matchingNotes(widget.store, b, query)
              : query.isNotEmpty
              ? [
                  for (int n = 1; n <= 6236; n++)
                    if (b.searchable[n - 1].contains(query) ||
                        (b.number(n) == 1 &&
                            normalize(b.name(n)).contains(query)))
                      n,
                ]
              : switch (tab) {
                  0 => [for (final surah in b.surahs) surah['first'] as int],
                  1 => b.parts.sublist(1, 31),
                  _ => [
                    for (int n = 1; n <= 6236; n++)
                      if (marks.contains(b.key(n))) n,
                  ],
                };
          final go = int.tryParse(query);
          return CustomScrollView(
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.all(14),
                sliver: SliverList.list(
                  children: [
                    Card(
                      clipBehavior: Clip.antiAlias,
                      child: Container(
                        padding: const EdgeInsets.all(20),
                        decoration: const BoxDecoration(
                          color: Color(0xff123f38),
                          image: DecorationImage(
                            image: AssetImage('assets/images/mushaf.webp'),
                            fit: BoxFit.cover,
                            opacity: .28,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'القرآن الكريم',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 32,
                                fontFamily: 'Amiri',
                              ),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 12,
                              children: [
                                FilledButton.tonalIcon(
                                  onPressed: () => _read(),
                                  icon: const Icon(Icons.menu_book),
                                  label: Text('متابعة القراءة • ص $last'),
                                ),
                                TextButton(
                                  onPressed: widget.openPlan,
                                  child: const Text(
                                    'ورد اليوم',
                                    style: TextStyle(color: Colors.white),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      textInputAction: TextInputAction.search,
                      onChanged: (q) => setState(
                        () => query = normalize(q.trim()).replaceAllMapped(
                          RegExp('[٠-٩]'),
                          (m) => ('${m[0]!.codeUnitAt(0) - 1632}'),
                        ),
                      ),
                      decoration: InputDecoration(
                        hintText: tab == 3
                            ? 'بحث في الملاحظات والسور والآيات'
                            : 'سورة، نص آية أو رقم الصفحة',
                        prefixIcon: const Icon(Icons.search),
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    if (query.isEmpty || tab == 3)
                      Wrap(
                        spacing: 10,
                        children: [
                          for (final (i, label) in [
                            'السور',
                            'الأجزاء',
                            'العلامات',
                            'ملاحظاتي',
                          ].indexed)
                            ChoiceChip(
                              label: Text(label),
                              selected: tab == i,
                              onSelected: (_) => setState(() => tab = i),
                            ),
                        ],
                      ),
                    if (tab != 3 && go != null && go >= 1 && go <= 604)
                      ListTile(
                        title: Text('الانتقال إلى صفحة $go'),
                        onTap: () => _read(page: go),
                      )
                    else if (numbers.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(22),
                        child: Text(
                          query.isNotEmpty
                              ? 'لا توجد نتائج'
                              : tab == 3
                              ? 'افتح معاني الكلمات في المصحف واختر ملاحظة وتظليل.'
                              : 'احفظ علامة من شريط المصحف لتجدها هنا',
                          textAlign: TextAlign.center,
                        ),
                      ),
                  ],
                ),
              ),
              SliverList.builder(
                itemCount: numbers.length,
                itemBuilder: (context, i) {
                  final n = numbers[i];
                  if (tab == 3) {
                    final note = _noteText(widget.store, n);
                    return ListTile(
                      tileColor: _verseHighlight(widget.store, n,
                          Theme.of(context).brightness == Brightness.dark),
                      title: Text('${b.label(n)} • ص ${b.page(n)}'),
                      subtitle: Text(
                        note.isEmpty ? b.verse(n) : note,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: IconButton(
                        tooltip: 'تعديل الملاحظة والتظليل',
                        icon: const Icon(Icons.edit_note_outlined),
                        onPressed: () => _editNote(context, widget.store, b, n),
                      ),
                      onTap: () => _read(verse: n),
                    );
                  }
                  return ListTile(
                    leading: CircleAvatar(child: Text('${i + 1}')),
                    title: Text(
                      query.isEmpty && tab == 0
                          ? b.name(n)
                          : query.isEmpty && tab == 1
                          ? 'الجزء ${i + 1}  •  ${b.name(n)}'
                          : b.label(n),
                    ),
                    subtitle: query.isEmpty && tab < 2
                        ? null
                        : Text(
                            b.verse(n),
                            style: const TextStyle(
                              fontFamily: 'Amiri',
                              fontSize: 19,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                    trailing: Text('ص ${b.page(n)}'),
                    onTap: () => _read(verse: n),
                  );
                },
              ),
            ],
          );
        },
      );
    },
  );
}
