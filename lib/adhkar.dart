import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show Uint8List;
import 'dart:ui' as ui;
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'storage/store.dart';
import 'prayer/prayer.dart';
import 'quran/quran.dart';

typedef _J = Map<String, dynamic>;
List<_J> _rows(dynamic v) => v is List ? v.whereType<_J>().toList() : [];
_J _map(dynamic v) => v is Map ? Map<String, dynamic>.from(v) : {};
List<String> _ids(dynamic v) => v is List ? v.whereType<String>().toList() : [];
int _num(dynamic v, [int fallback = 0]) => v is int ? v : fallback;
String _plain(String text) => text
    .toLowerCase()
    .replaceAll(RegExp('[ـً-ٰٟۖ-ۭ]'), '')
    .replaceAll(RegExp('[أإآٱ]'), 'ا')
    .replaceAll('ى', 'ي')
    .replaceAll('ة', 'ه')
    .trim();
String _art(String id) => switch (id) {
  'morning' || 'wake' => 'morning',
  'evening' => 'evening',
  'sleep' => 'sleep',
  'salat' || 'after' || 'masjid' || 'rawatib' => 'prayer',
  'tasbih' || 'repent' || 'praise' => 'beads',
  'qduas' || 'ruqyaq' => 'mushaf',
  'loved' || 'mine' || 'family' => 'jasmine',
  _ => 'lantern',
};
void _notice(BuildContext c, String t) => ScaffoldMessenger.of(c)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(t)));
Future<void> _share(BuildContext c, String text) async {
  final box = c.findRenderObject() as RenderBox;
  try {
    final res = await SharePlus.instance.share(
      ShareParams(
        text: text,
        sharePositionOrigin: box.localToGlobal(Offset.zero) & box.size,
      ),
    );
    if (res.status != ShareResultStatus.unavailable) return;
  } on Exception {}
  await Clipboard.setData(ClipboardData(text: text));
  if (c.mounted) _notice(c, 'نُسخ النص إلى الحافظة');
}

Future<bool> _confirm(BuildContext c, String title) async =>
    await showDialog<bool>(
      context: c,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('تأكيد'),
          ),
        ],
      ),
    ) ??
    false;

Future<_J?> _edit(
  BuildContext context, {
  _J? item,
  bool folder = false,
  bool counter = false,
}) async {
  var text = item?['text'] ?? '', count = _num(item?['n'], 1);
  return showDialog<_J>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, update) => AlertDialog(
        title: Text(
          folder
              ? 'اسم القسم'
              : counter
              ? 'ضبط المسبحة'
              : item == null
              ? 'إضافة ذكر'
              : 'تعديل الذكر',
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                initialValue: text,
                maxLength: folder
                    ? 60
                    : counter
                    ? 120
                    : 4000,
                maxLines: folder || counter ? 1 : 5,
                decoration: InputDecoration(
                  labelText: folder
                      ? 'العنوان'
                      : counter
                      ? 'التسبيح'
                      : 'نص الذكر',
                ),
                onChanged: (s) => update(() => text = s),
              ),
              if (!folder)
                TextFormField(
                  initialValue: '$count',
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: counter ? 'الهدف' : 'عدد التكرارات',
                    helperText: '١ إلى ٩٩٩٩',
                  ),
                  onChanged: (s) => update(
                    () => count =
                        int.tryParse(
                          s.replaceAllMapped(
                            RegExp('[٠-٩]'),
                            (m) => '${m[0]!.codeUnitAt(0) - 1632}',
                          ),
                        ) ??
                        0,
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: text.trim().isEmpty || count < 1 || count > 9999
                ? null
                : () => Navigator.pop(ctx, <String, dynamic>{
                    'text': text.trim(),
                    'n': count,
                  }),
            child: const Text('حفظ'),
          ),
        ],
      ),
    ),
  );
}

const _dailySections = {'morning', 'evening', 'sleep', 'wake'};

String dhikrDisplayText(Map<String, dynamic> row, {required bool vocalized}) {
  final String text = row['text'];
  // Preserve Qur'anic orthography, hamzas, and the original source for copying.
  if (vocalized || row['verses'] != null || text.contains('﴿')) return text;
  return text.replaceAll(RegExp('[ً-ْ]'), '');
}

({int done, int total}) dailyDhikrProgress(
    List<Map<String, dynamic>> groups, Map<String, dynamic> counts) {
  int done = 0, total = 0;
  for (final group in groups) {
    if (!_dailySections.contains(group['id'])) continue;
    for (final row in _rows(group['items'])) {
      total++;
      if (_num(counts[row['id']]) >= _num(row['n'], 1)) done++;
    }
  }
  return (done: done, total: total);
}

Future<Uint8List> renderDhikrCard(String text, String source, String art) async {
  const width = 1080.0;
  const inner = width - 144;
  TextPainter paragraph(String value, double size, Color color, String font) =>
      TextPainter(
        textDirection: TextDirection.rtl,
        textAlign: TextAlign.center,
        text: TextSpan(
          text: value,
          style: TextStyle(fontFamily: font, fontSize: size,
              height: 1.65, color: color, fontFamilyFallback: const ['Amiri','Readex']),
        ),
      )..layout(minWidth: inner, maxWidth: inner);
  const gold = Color(0xffffdf99);
  final label = paragraph('سَكِينة', 70, gold, 'Ruqaa');
  final ref = paragraph(source, 32, gold, 'Readex');
  var body = paragraph(text, 58, Colors.white, 'Amiri');
  try {
    for (var size = 52; size >= 28 && body.height > 1280; size -= 4) {
      body.dispose();
      body = paragraph(text, size.toDouble(), Colors.white, 'Amiri');
    }
    final height = (body.height + ref.height + label.height + 320)
        .ceil().clamp(1250, 6000).toInt();
    if (body.height + ref.height + label.height + 320 > height) {
      throw const FormatException('Text too long');
    }
    final data = await rootBundle.load('assets/images/$art.webp');
    final codec = await ui.instantiateImageCodec(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        targetWidth: 1080);
    try {
      final frame = await codec.getNextFrame();
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      final bounds = Rect.fromLTWH(0, 0, width, height.toDouble());
      paintImage(canvas: canvas, rect: bounds, image: frame.image, fit: BoxFit.cover);
      canvas.drawRect(bounds, Paint()..color = const Color(0xd6092524));
      canvas.drawRRect(RRect.fromRectAndRadius(bounds.deflate(32), const Radius.circular(36)),
          Paint()..style = PaintingStyle.stroke..strokeWidth = 2..color = gold);
      label.paint(canvas, const Offset(72, 64));
      ref.paint(canvas, Offset(72, height - 64 - ref.height));
      body.paint(canvas, Offset(72, (height + label.height - ref.height - body.height) / 2));
      final picture = recorder.endRecording();
      try {
        final image = await picture.toImage(width.toInt(), height);
        try {
          final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
          return bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes);
        } finally {
          image.dispose();
        }
      } finally {
        picture.dispose();
        frame.image.dispose();
      }
    } finally {
      codec.dispose();
    }
  } finally {
    body.dispose();
    label.dispose();
    ref.dispose();
  }
}

Future<void> _shareCard(BuildContext c, _J row, String id) async {
  final desktop = Platform.isWindows || Platform.isLinux;
  final art = await showDialog<String>(
    context: c,
    builder: (ctx) => SimpleDialog(
      title: const Text('خلفية بطاقة الذكر'),
      children: [
        for (final option in <String, String>{
          'morning': 'الصباح',
          'evening': 'المساء',
          'jasmine': 'الزهور',
          'lantern': 'الغابة',
          _art(id): 'خلفية القسم',
        }.entries)
          ListTile(
            leading: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.asset('assets/images/${option.key}.webp',
                  width: 54, height: 40, fit: BoxFit.cover),
            ),
            title: Text(option.value),
            onTap: () => Navigator.pop(ctx, option.key),
          ),
      ],
    ),
  );
  if (art == null || !c.mounted) return;
  try {
    final bytes = await renderDhikrCard(row['text'], row['source'] ?? '', art);
    if (!c.mounted) return;
    final ok = await showDialog<bool>(
      context: c,
      builder: (ctx) => AlertDialog(
        content: SizedBox(width: 360, child: SingleChildScrollView(child: Image.memory(bytes))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true),
              child: Text(desktop ? 'حفظ في التنزيلات' : 'مشاركة الصورة')),
        ],
      ),
    );
    if (ok != true || !c.mounted) return;
    final name = 'Sakinah-${DateTime.now().millisecondsSinceEpoch}.png';
    if (desktop) {
      final dir = await getDownloadsDirectory();
      if (dir == null) throw const FileSystemException();
      await File('${dir.path}/$name').writeAsBytes(bytes, flush: true);
      if (c.mounted) _notice(c, 'حُفظت البطاقة في التنزيلات • $name');
    } else {
      final box = c.findRenderObject() as RenderBox;
      final result = await SharePlus.instance.share(ShareParams(
        files: [XFile.fromData(bytes, mimeType: 'image/png')],
        fileNameOverrides: [name],
        sharePositionOrigin: box.localToGlobal(Offset.zero) & box.size,
      ));
      if (result.status == ShareResultStatus.unavailable && c.mounted) {
        _notice(c, 'المشاركة غير متاحة على هذا الجهاز');
      }
    }
  } on FormatException {
    if (c.mounted) _notice(c, 'النص طويل جدًا للبطاقة. استخدم المشاركة النصية.');
  } catch (_) {
    if (c.mounted) _notice(c, 'تعذّر إنشاء البطاقة أو مشاركتها');
  }
}

class AdhkarPage extends StatefulWidget {
  const AdhkarPage({super.key, required this.store});
  static _J? _cached;
  static Future<_J> load() async => _cached ??=
      jsonDecode(await rootBundle.loadString('assets/data/adhkar.json')) as _J;
  final SakinahStore store;
  @override
  State<AdhkarPage> createState() => _AdhkarPageState();
}

class _AdhkarPageState extends State<AdhkarPage> {
  final library = AdhkarPage.load();
  SakinahStore get s => widget.store;
  String query = '';
  Timer? timer;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _day();
    });
    timer = Timer.periodic(const Duration(minutes: 1), (_) => _day());
  }

  void _day() {
    final day = PrayerEngine(
      PrayerSettings.fromJson(s.data),
    ).local(DateTime.now()).toIso8601String().split('T').first;
    if (s.data['day'] == day) return;
    final counts = _map(s.data['counts']);
    if (s.data['day'] != null)
      counts.removeWhere(
        (id, _) => RegExp('^(morning|evening|sleep|wake)-').hasMatch(id),
      );
    s.patch({'day': day, 'counts': counts});
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  void open(String title, List<_J> items, {String id = '', int? start}) {
    final counts = _map(s.data['counts']);
    int index =
        start ??
        items.indexWhere((i) => _num(counts[i['id']]) < _num(i['n'], 1));
    if (items.isEmpty) {
      _notice(context, 'لا توجد أذكار هنا بعد');
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => _Cards(s, title, items, index < 0 ? 0 : index, id),
      ),
    );
  }

  Future<void> add(String id, [_J? old]) async {
    final result = await _edit(context, item: old);
    if (result == null || !mounted) return;
    final items = _rows(s.data['custom']);
    final key = old?['id'] ?? 'user-${DateTime.now().microsecondsSinceEpoch}';
    final row = {...result, 'id': key, 'source': 'ذكر شخصي', 'group': id};
    if (old == null) {
      items.add(row);
    } else {
      items[items.indexWhere((r) => r['id'] == key)] = row;
    }
    await s.patch({
      'custom': items,
      'counts': _map(s.data['counts'])..remove(key),
    });
  }

  Future<void> folder([_J? old]) async {
    final r = await _edit(
      context,
      folder: true,
      item: old == null ? null : {'text': old['title']},
    );
    if (r == null || !mounted) return;
    final rows = _rows(s.data['folders']);
    if (old == null) {
      rows.add({
        'title': r['text'],
        'kind': 'custom',
        'id': 'folder-${DateTime.now().microsecondsSinceEpoch}',
      });
    } else {
      rows[rows.indexOf(old)] = {...old, 'title': r['text']};
    }
    await s.patch({'folders': rows});
  }

  Future<void> remove(_J entry, bool group) async {
    if (!await _confirm(
          context,
          group ? 'حذف هذا القسم وأذكاره؟' : 'حذف الذكر؟',
        ) ||
        !mounted)
      return;
    final id = entry['id'], custom = _rows(s.data['custom']);
    final removed = custom
        .where((i) => group ? i['group'] == id : i['id'] == id)
        .map((e) => e['id'])
        .toSet();
    await s.patch({
      'custom': custom..removeWhere((i) => removed.contains(i['id'])),
      'counts': _map(s.data['counts'])
        ..removeWhere((k, v) => removed.contains(k)),
      'favorites': _ids(s.data['favorites'])..removeWhere(removed.contains),
      if (group)
        'folders': _rows(s.data['folders'])..removeWhere((i) => i['id'] == id),
      if (group) 'alarms': _map(s.data['alarms'])..remove(id),
    });
  }

  Widget personal(String id, String title, List<_J> rows, [_J? group]) => Card(
    child: ExpansionTile(
      title: Text(title),
      subtitle: Text('${rows.length} ذكر'),
      children: [
        Wrap(
          children: [
            TextButton.icon(
              onPressed: () => add(id),
              icon: const Icon(Icons.add),
              label: const Text('إضافة ذكر'),
            ),
            if (rows.isNotEmpty)
              TextButton(
                onPressed: () => open(title, rows, id: id),
                child: const Text('قراءة'),
              ),
            if (group != null) ...[
              IconButton(
                tooltip: 'تسمية القسم',
                onPressed: () => folder(group),
                icon: const Icon(Icons.edit_outlined),
              ),
              IconButton(
                tooltip: 'حذف القسم',
                onPressed: () => remove(group, true),
                icon: const Icon(Icons.delete_outline),
              ),
            ],
          ],
        ),
        for (final (index, row) in rows.indexed)
          ListTile(
            title: Text(
              row['text'],
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            onTap: () => open(title, rows, id: id, start: index),
            trailing: Wrap(
              children: [
                IconButton(
                  tooltip: 'تعديل الذكر',
                  onPressed: () => add(id, row),
                  icon: const Icon(Icons.edit),
                ),
                IconButton(
                  tooltip: 'حذف الذكر',
                  onPressed: () => remove(row, false),
                  icon: const Icon(Icons.delete_outline),
                ),
              ],
            ),
          ),
      ],
    ),
  );
  Widget tile(_J group) {
    final String id = group['id'];
    final rows = _rows(group['items']);
    final counts = _map(s.data['counts']);
    final n = rows.where((i) => _num(counts[i['id']]) >= i['n']).length;
    return Material(
      color: const Color(0xff103d36),
      borderRadius: BorderRadius.circular(21),
      clipBehavior: Clip.antiAlias,
      child: Ink(
        decoration: BoxDecoration(
          image: DecorationImage(
            image: AssetImage('assets/images/${_art(id)}.webp'),
            fit: BoxFit.cover,
            colorFilter: const ColorFilter.mode(
              Color(0x7f072d28),
              BlendMode.srcOver,
            ),
          ),
        ),
        child: InkWell(
          onTap: () => open(group['title'], rows, id: id),
          child: Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Colors.transparent, Color(0xe003241e)],
              ),
            ),
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Text(
                  group['title'],
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  n == 0
                      ? '${rows.length} ذكر'
                      : n == rows.length
                      ? 'اكتمل'
                      : '$n من ${rows.length}',
                  style: const TextStyle(
                    color: Color(0xfff3dda7),
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 8),
                LinearProgressIndicator(
                  value: n / rows.length,
                  color: const Color(0xffefd18e),
                  backgroundColor: Colors.white24,
                  borderRadius: BorderRadius.circular(10),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: library,
    builder: (context, snapshot) {
      if (snapshot.hasError)
        return const Center(child: Text('تعذّر فتح الأذكار'));
      if (!snapshot.hasData)
        return const Center(child: CircularProgressIndicator());
      final groups = _rows(snapshot.data!['groups']);
      final hisn = <String, List<_J>>{};
      for (final (i, row) in (snapshot.data!['hisn'] as List).indexed) {
        (hisn[row[0]] ??= []).add({
          'id': 'hisn-$i',
          'n': 1,
          'text': row[1],
          'source': row[0],
        });
      }
      return ListenableBuilder(
        listenable: s,
        builder: (context, _) {
          final personalRows = _rows(s.data['custom']);
          final folders = _rows(s.data['folders']);
          final all = [
            for (final g in groups) ..._rows(g['items']),
            ...personalRows,
            for (final h in hisn.values) ...h,
          ];
          final fav = _ids(s.data['favorites']);
          final saved = all.where((i) => fav.contains(i['id'])).toList();
          final hits = query.isEmpty
              ? <_J>[]
              : all
                    .where(
                      (i) =>
                          _plain('${i['text']} ${i['source']}').contains(query),
                    )
                    .toList();
          final categories =
              groups
                  .where((g) => g['id'] != 'mine' && g['id'] != 'names')
                  .toList()
                ..add(groups.firstWhere((e) => e['id'] == 'names'));
          final width = MediaQuery.sizeOf(context).width;
          final progress = dailyDhikrProgress(groups, _map(s.data['counts']));
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              TextField(
                decoration: const InputDecoration(
                  hintText: 'ابحث في الأذكار وحصن المسلم',
                  prefixIcon: Icon(Icons.search),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.all(Radius.circular(20)),
                  ),
                ),
                onChanged: (v) => setState(() => query = _plain(v)),
              ),
              const SizedBox(height: 12),
              if (query.isNotEmpty) ...[
                Text('${hits.length} نتيجة'),
                for (final (i, h) in hits.indexed)
                  ListTile(
                    title: Text(
                      h['text'],
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontFamily: 'Amiri', fontSize: 21),
                    ),
                    subtitle: Text(h['source'] ?? ''),
                    onTap: () => open('نتائج البحث', hits, start: i),
                  ),
              ] else ...[
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    ActionChip(
                      avatar: const Icon(Icons.favorite_border),
                      label: Text('المفضلة (${saved.length})'),
                      onPressed: () => open('المفضلة', saved),
                    ),
                    ActionChip(
                      avatar: const Icon(Icons.radio_button_checked),
                      label: const Text('المسبحة'),
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(builder: (_) => _Counter(s)),
                      ),
                    ),
                    ActionChip(
                      avatar: const Icon(Icons.auto_stories_outlined),
                      label: const Text('حصن المسلم'),
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => Scaffold(
                            appBar: AppBar(title: const Text('حصن المسلم')),
                            body: ListView(
                              children: [
                                for (final chapter in hisn.entries)
                                  ListTile(
                                    title: Text(chapter.key),
                                    trailing: Text('${chapter.value.length}'),
                                    onTap: () =>
                                        open(chapter.key, chapter.value),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                if (progress.total > 0)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Row(
                      children: [
                        SizedBox.square(
                          dimension: 32,
                          child: CircularProgressIndicator(
                            value: progress.done / progress.total,
                            backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(child: Text('أذكار اليوم • ${progress.done} من ${progress.total}\nالصباح والمساء والنوم والاستيقاظ')),
                      ],
                    ),
                  ),
                LayoutBuilder(
                  builder: (c, b) {
                    final columns = b.maxWidth < 300
                        ? 1
                        : width < 600
                        ? 2
                        : width < 1000
                        ? 3
                        : 4;
                    return Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        for (final g in categories.take(6))
                          SizedBox(
                            width: (b.maxWidth - 12 * (columns - 1)) / columns,
                            height: null,
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 125),
                              child: tile(g),
                            ),
                          ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'أذكاري الخاصة',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () => folder(),
                      icon: const Icon(Icons.create_new_folder_outlined),
                      label: const Text('قسم جديد'),
                    ),
                  ],
                ),
                personal(
                  'mine',
                  'أذكاري',
                  personalRows.where((r) => r['group'] == 'mine').toList(),
                ),
                personal(
                  'loved',
                  'دعائي للأحبة',
                  personalRows.where((r) => r['group'] == 'loved').toList(),
                ),
                for (final f in folders)
                  personal(
                    f['id'],
                    f['title'],
                    personalRows.where((r) => r['group'] == f['id']).toList(),
                    f,
                  ),
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 14),
                  child: Text(
                    'مختارات وأدعية',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                for (final g in categories.skip(6))
                  ListTile(
                    leading: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.asset(
                        'assets/images/${_art(g['id'])}.webp',
                        width: 48,
                        height: 48,
                        fit: BoxFit.cover,
                      ),
                    ),
                    title: Text(g['title']),
                    trailing: Text('${g['items'].length}'),
                    onTap: () =>
                        open(g['title'], _rows(g['items']), id: g['id']),
                  ),
              ],
            ],
          );
        },
      );
    },
  );
}

class _Cards extends StatefulWidget {
  const _Cards(this.store, this.title, this.items, this.initial, this.id);
  final SakinahStore store;
  final String title, id;
  final List<_J> items;
  final int initial;
  @override
  State<_Cards> createState() => _CardsState();
}

class _CardsState extends State<_Cards> {
  late int index = widget.initial;
  late final pages = PageController(initialPage: index);
  SakinahStore get s => widget.store;
  AudioPlayer? player;
  AudioRecorder? recorder;
  bool playing = false, recording = false, busy = false;
  int generation = 0;
  StreamSubscription<void>? sub;
  Timer? limit;
  _J get item => widget.items[index];
  String? customPath(_J r) {
    final path = _map(s.data['localRecordingPaths'])[r['id']];
    final info = _map(_map(s.data['localRecordingInfo'])[r['id']]);
    return path is String && info['text'] == r['text'] ? path : null;
  }

  Future<void> stop() async {
    generation++;
    await sub?.cancel();
    await player?.stop();
    if (mounted) setState(() => playing = false);
  }

  Future<void> play() async {
    if (recording || busy) return;
    if (playing) {
      await stop();
      return;
    }
    final token = ++generation;
    final personal = customPath(item);
    final files = personal == null ? _ids(item['audio']) : [personal];
    if (files.isEmpty) return;
    setState(() => playing = true);
    int n = 0;
    Future<void> next() async {
      if (token != generation || !mounted) return;
      if (n >= files.length) {
        await stop();
        return;
      }
      try {
        final p = player ??= AudioPlayer();
        final file = files[n++];
        final Source src = personal != null
            ? DeviceFileSource(file)
            : file.startsWith('https://')
            ? UrlSource(file)
            : AssetSource(file.substring('assets/'.length));
        await sub?.cancel();
        if (token != generation || !mounted) return;
        sub = p.onPlayerComplete.listen((_) => next());
        await p.play(src).timeout(const Duration(seconds: 16));
      } on Exception {
        if (!mounted || token != generation) return;
        _notice(context, 'تعذّر تشغيل الصوت. تحقّق من الملف أو الاتصال.');
        await stop();
      }
    }

    await next();
  }

  Future<void> record() async {
    if (busy) return;
    final current = item;
    final id = current['id'];
    setState(() => busy = true);
    try {
      await stop();
      if (!mounted) return;
      final r = recorder ??= AudioRecorder();
      if (recording) {
        limit?.cancel();
        final path = await r.stop();
        if (path == null || !mounted) return;
        final info = _map(s.data['localRecordingInfo'])
          ..[id] = {'text': current['text']};
        final paths = _map(s.data['localRecordingPaths'])..[id] = path;
        await s.patch({
          'localRecordingInfo': info,
          'localRecordingPaths': paths,
        });
        if (mounted) _notice(context, 'حُفظ تسجيلك على هذا الجهاز');
        return;
      }
      if (!await r.hasPermission()) {
        if (mounted) _notice(context, 'اسمح باستخدام الميكروفون لتسجيل صوتك');
        return;
      }
      final dir = Directory(
        '${(await getApplicationDocumentsDirectory()).path}/recordings',
      );
      await dir.create(recursive: true);
      if (!mounted) return;
      final wav = Platform.isWindows;
      final path =
          '${dir.path}/personal-${DateTime.now().microsecondsSinceEpoch}.${wav ? 'wav' : 'm4a'}';
      await r.start(
        RecordConfig(
          encoder: wav ? AudioEncoder.wav : AudioEncoder.aacLc,
          numChannels: 1,
          sampleRate: 44100,
        ),
        path: path,
      );
      if (!mounted) {
        await r.cancel();
        return;
      }
      limit = Timer(const Duration(minutes: 5), record);
      setState(() => recording = true);
      return;
    } on Exception {
      if (mounted) _notice(context, 'تعذّر استخدام المسجّل على هذا الجهاز');
      limit?.cancel();
    } finally {
      if (mounted)
        setState(() {
          busy = false;
          if (limit?.isActive != true) recording = false;
        });
    }
  }

  Future<void> forget() async {
    if (!await _confirm(context, 'حذف تسجيلك الشخصي لهذا الذكر؟') || !mounted)
      return;
    await stop();
    final path = customPath(item);
    final id = item['id'];
    await s.patch({
      'localRecordingPaths': _map(s.data['localRecordingPaths'])..remove(id),
      'localRecordingInfo': _map(s.data['localRecordingInfo'])..remove(id),
    });
    if (path != null) {
      final dir = await getApplicationDocumentsDirectory();
      if (File(path).parent.path == '${dir.path}/recordings' &&
          path.split(Platform.pathSeparator).last.startsWith('personal-')) {
        try {
          await File(path).delete();
        } on FileSystemException {
          if (mounted) _notice(context, 'تعذر حذف ملف التسجيل من الجهاز');
        }
      }
    }
  }

  @override
  void dispose() {
    limit?.cancel();
    generation++;
    sub?.cancel();
    player?.dispose();
    pages.dispose();
    final r = recorder;
    if (r != null) {
      if (recording) {
        r.cancel().whenComplete(r.dispose);
      } else {
        r.dispose();
      }
    }
    super.dispose();
  }

  void explain(_J row) {
    final refs = row['verses'];
    if (refs is List && refs.isNotEmpty) {
      showQuranMeanings(context, s, refs.whereType<int>().toList());
      return;
    }
    final note = _map(row['meaning']);
    Widget link(String label, String target) => TextButton.icon(
      onPressed: () async {
        if (!await launchUrl(Uri.parse(target)) && mounted)
          _notice(context, 'تعذّر فتح المصدر');
      },
      icon: const Icon(Icons.open_in_new, size: 17),
      label: Text(label),
    );
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 34),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              note['label'] ?? 'معنى الدعاء',
              style: Theme.of(c).textTheme.titleLarge,
            ),
            const SizedBox(height: 14),
            SelectableText(
              note['text'],
              style: const TextStyle(fontSize: 18, height: 1.95),
            ),
            const Divider(height: 30),
            Text(
              note['personal'] == true
                  ? 'دعاء عام غير منسوب إلى النبي ﷺ'
                  : 'معنى مختصر • راجع المصدر للتفصيل',
            ),
            if (note['h'] != null)
              link(
                'موسوعة الأحاديث النبوية • ${note['h']}',
                'https://hadeethenc.com/ar/browse/hadith/${note['h']}',
              ),
            if (note['pg'] != null)
              link(
                'شرح حصن المسلم • ص ${note['pg'] + 1}',
                'https://shamela.ws/book/96495/${note['pg']}',
              ),
            if (note['url'] != null) link(note['ref'] ?? 'المرجع', note['url']),
          ],
        ),
      ),
    );
  }

  void move(int i) {
    if (i >= 0 && i < widget.items.length && !recording && !busy)
      pages.animateToPage(
        i,
        duration: const Duration(milliseconds: 230),
        curve: Curves.easeOut,
      );
  }

  void count() {
    final counts = _map(s.data['counts']);
    final id = item['id'];
    final n = _num(item['n'], 1);
    final done = _num(counts[id]);
    if (done >= n) {
      counts.remove(id);
    } else {
      counts[id] = done + 1;
      if (s.data['vibrate'] != false) HapticFeedback.selectionClick();
      if (done + 1 == n && s.data['advance'] != false && !playing)
        move(index + 1);
    }
    s.patch({'counts': counts});
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: s,
    builder: (context, _) {
      final fav = _ids(s.data['favorites']);
      final String id = item['id'];
      final counts = _map(s.data['counts']);
      final n = _num(item['n'], 1), done = _num(counts[id]).clamp(0, n);
      final paths = _ids(item['audio']);
      final mine = customPath(item) != null;
      final voice = paths.isNotEmpty || mine;
      final online = !mine && paths.any((v) => v.startsWith('https:'));
      final size = (s.data['size'] is num ? s.data['size'] as num : 25)
          .clamp(18, 44)
          .toDouble();
      final controls = busy || recording;
      final scheme = Theme.of(context).colorScheme;
      return PopScope(
        canPop: !controls,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) _notice(context, 'أوقف التسجيل واحفظه أولًا');
        },
        child: Scaffold(
          appBar: AppBar(
            title: Text(widget.title),
            actions: [
              PopupMenuButton<String>(
                enabled: !controls,
                onSelected: (k) async {
                  if (k == 'record') {
                    await record();
                  }
                  if (k == 'delete') {
                    await forget();
                  }
                  if (k == 'reset' &&
                      await _confirm(context, 'تصفير تكرارات القسم؟') &&
                      mounted) {
                    final ids = widget.items.map((i) => i['id']).toSet();
                    s.patch({
                      'counts': _map(s.data['counts'])
                        ..removeWhere((k, v) => ids.contains(k)),
                    });
                    move(0);
                  }
                  if (k == 'vocalized') {
                    s.patch({'dhikrVocalized': s.data['dhikrVocalized'] == false});
                    if (item['verses'] != null) _notice(context, 'يبقى تشكيل الآيات القرآنية محفوظًا');
                  }
                  if (k == 'advance')
                    s.patch({'advance': s.data['advance'] == false});
                  if (k == 'remaining')
                    s.patch({'remaining': s.data['remaining'] != true});
                  if (k == 'up' || k == 'down')
                    s.patch({
                      'size': (size.toInt() + (k == 'up' ? 2 : -2)).clamp(
                        18,
                        44,
                      ),
                    });
                },
                itemBuilder: (_) => [
                  if (mine)
                    const PopupMenuItem(
                      value: 'delete',
                      child: Text('حذف تسجيلي'),
                    )
                  else
                    const PopupMenuItem(
                      value: 'record',
                      child: Text('تسجيل بصوتي • محلي'),
                    ),
                  CheckedPopupMenuItem(
                    value: 'vocalized',
                    checked: s.data['dhikrVocalized'] != false,
                    child: const Text('إظهار التشكيل'),
                  ),
                  const PopupMenuItem(value: 'up', child: Text('تكبير الخط')),
                  const PopupMenuItem(value: 'down', child: Text('تصغير الخط')),
                  CheckedPopupMenuItem(
                    value: 'advance',
                    checked: s.data['advance'] != false,
                    child: const Text('الانتقال التلقائي'),
                  ),
                  CheckedPopupMenuItem(
                    value: 'remaining',
                    checked: s.data['remaining'] == true,
                    child: const Text('عرض المتبقي'),
                  ),
                  const PopupMenuItem(
                    value: 'reset',
                    child: Text('تصفير القسم'),
                  ),
                ],
              ),
            ],
          ),
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 780),
                child: Column(
                  children: [
                    Wrap(
                      alignment: WrapAlignment.center,
                      children: [
                        if (voice)
                          IconButton(
                            tooltip: playing
                                ? 'إيقاف الصوت'
                                : online
                                ? 'استماع عبر الإنترنت'
                                : mine
                                ? 'تسجيلي'
                                : 'استماع',
                            onPressed: controls ? null : play,
                            icon: Icon(
                              playing
                                  ? Icons.stop_circle
                                  : online
                                  ? Icons.cloud_outlined
                                  : Icons.volume_up_outlined,
                            ),
                          ),
                        if (item['meaning'] != null || item['verses'] != null)
                          IconButton(
                            tooltip: 'المعاني',
                            onPressed: () => explain(item),
                            icon: const Icon(Icons.menu_book_outlined),
                          ),
                        IconButton(
                          tooltip: 'المفضلة',
                          onPressed: () {
                            if (!fav.remove(id)) fav.add(id);
                            s.patch({'favorites': fav});
                          },
                          icon: Icon(
                            fav.contains(id)
                                ? Icons.favorite
                                : Icons.favorite_border,
                          ),
                        ),
                        IconButton(
                          tooltip: 'نسخ',
                          onPressed: () {
                            Clipboard.setData(
                              ClipboardData(text: item['text']),
                            );
                            _notice(context, 'تم النسخ');
                          },
                          icon: const Icon(Icons.copy_outlined),
                        ),
                        Builder(
                          builder: (c) => IconButton(
                            tooltip: 'بطاقة الذكر',
                            onPressed: controls ? null : () => _shareCard(c, item, widget.id),
                            icon: const Icon(Icons.image_outlined),
                          ),
                        ),
                        Builder(
                          builder: (c) => IconButton(
                            tooltip: 'مشاركة',
                            onPressed: () => _share(c, item['text']),
                            icon: const Icon(Icons.share_outlined),
                          ),
                        ),
                      ],
                    ),
                    if (recording)
                      FilledButton.icon(
                        onPressed: busy ? null : record,
                        icon: const Icon(Icons.stop_circle),
                        label: const Text('إيقاف التسجيل وحفظه'),
                      ),
                    Expanded(
                      child: PageView.builder(
                        controller: pages,
                        physics: controls
                            ? const NeverScrollableScrollPhysics()
                            : null,
                        itemCount: widget.items.length,
                        onPageChanged: (i) {
                          stop();
                          setState(() => index = i);
                        },
                        itemBuilder: (context, i) {
                          final row = widget.items[i];
                          return Container(
                            margin: const EdgeInsets.symmetric(
                              vertical: 6,
                              horizontal: 14,
                            ),
                            clipBehavior: Clip.antiAlias,
                            decoration: BoxDecoration(
                              color: scheme.surfaceContainerLow,
                              borderRadius: BorderRadius.circular(24),
                              border: Border.all(color: scheme.outlineVariant),
                              image: DecorationImage(
                                image: AssetImage(
                                  'assets/images/${_art(widget.id)}.webp',
                                ),
                                fit: BoxFit.cover,
                                opacity: .09,
                              ),
                            ),
                            child: LayoutBuilder(
                              builder: (_, b) => SingleChildScrollView(
                                key: ValueKey(row['id']),
                                child: ConstrainedBox(
                                  constraints: BoxConstraints(
                                    minHeight: b.maxHeight,
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.all(22),
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Icon(
                                          Icons.spa_outlined,
                                          color: scheme.primary,
                                        ),
                                        const SizedBox(height: 14),
                                        SelectableText(
                                          dhikrDisplayText(row, vocalized: s.data['dhikrVocalized'] != false),
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontFamily: 'Amiri',
                                            fontSize: size,
                                            height: 1.95,
                                          ),
                                        ),
                                        if ((row['source'] ?? '') != '')
                                          Padding(
                                            padding: const EdgeInsets.only(
                                              top: 18,
                                            ),
                                            child: Text(
                                              row['source'],
                                              textAlign: TextAlign.center,
                                              style: TextStyle(
                                                color: scheme.primary,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          IconButton(
                            tooltip: 'السابق',
                            onPressed: controls || index == 0
                                ? null
                                : () => move(index - 1),
                            icon: const Icon(Icons.arrow_back_ios_new),
                          ),
                          Expanded(
                            child: Column(
                              children: [
                                Text('${index + 1} من ${widget.items.length}'),
                                const SizedBox(height: 5),
                                FilledButton.icon(
                                  onPressed: controls ? null : count,
                                  icon: Icon(
                                    done >= n
                                        ? Icons.restart_alt
                                        : Icons.touch_app_outlined,
                                  ),
                                  label: Text(
                                    done >= n
                                        ? 'اكتمل • إعادة'
                                        : s.data['remaining'] == true
                                        ? 'تبقّى ${n - done}'
                                        : 'تكرار $done من $n',
                                  ),
                                ),
                                const SizedBox(height: 5),
                                LinearProgressIndicator(value: done / n),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: 'التالي',
                            onPressed:
                                controls || index == widget.items.length - 1
                                ? null
                                : () => move(index + 1),
                            icon: const Icon(Icons.arrow_forward_ios),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _Counter extends StatelessWidget {
  const _Counter(this.s);
  final SakinahStore s;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: s,
    builder: (c, _) {
      final n = _num(s.data['counter']),
          goal = _num(s.data['goal'], 33).clamp(1, 9999);
      final phrase = s.data['phrase'] ?? 'سُبْحَانَ اللَّهِ';
      final color = Theme.of(c).colorScheme;
      return Scaffold(
        appBar: AppBar(
          title: const Text('المسبحة'),
          actions: [
            IconButton(
              tooltip: 'ضبط المسبحة',
              onPressed: () async {
                final r = await _edit(
                  c,
                  item: {'text': phrase, 'n': goal},
                  counter: true,
                );
                if (r != null)
                  await s.patch({
                    'phrase': r['text'],
                    'goal': r['n'],
                    'counter': 0,
                  });
              },
              icon: const Icon(Icons.tune),
            ),
          ],
        ),
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(26),
              child: Column(
                children: [
                  Text(
                    phrase,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontFamily: 'Amiri', fontSize: 34),
                  ),
                  const SizedBox(height: 30),
                  SizedBox.square(
                    dimension: (MediaQuery.sizeOf(c).width - 70)
                        .clamp(135, 270)
                        .toDouble(),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        CircularProgressIndicator(
                          value: n == 0 ? 0 : ((n - 1) % goal + 1) / goal,
                          strokeWidth: 8,
                          backgroundColor: color.surfaceContainerHighest,
                        ),
                        Material(
                          shape: const CircleBorder(),
                          color: color.primaryContainer,
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: () {
                              final next = _num(s.data['counter']) + 1;
                              if (s.data['vibrate'] != false) {
                                if (next % goal == 0) {
                                  HapticFeedback.heavyImpact();
                                } else {
                                  HapticFeedback.selectionClick();
                                }
                              }
                              s.patch({'counter': next});
                            },
                            child: Center(
                              child: Text(
                                '$n',
                                style: TextStyle(
                                  color: color.onPrimaryContainer,
                                  fontSize: 54,
                                  fontFamily: 'Readex',
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 26),
                  Text('الهدف $goal  •  عدد الجولات ${n ~/ goal}'),
                  const SizedBox(height: 12),
                  Wrap(
                    children: [
                      TextButton(
                        onPressed: n == 0
                            ? null
                            : () => s.patch({'counter': n - 1}),
                        child: const Text('تراجع'),
                      ),
                      TextButton(
                        onPressed: n == 0
                            ? null
                            : () async {
                                if (await _confirm(c, 'تصفير المسبحة؟'))
                                  s.patch({'counter': 0});
                              },
                        child: const Text('تصفير'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}
