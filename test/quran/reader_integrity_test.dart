import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sakinah/quran/model.dart';
import 'package:sakinah/quran/quran.dart';
import 'package:sakinah/storage/store.dart';

// Exercises the reader and queue deterministically without claiming to test
// the Windows audio device, decoder or remote service.
class _Audio implements VerseAudio {
  final done = StreamController<void>.broadcast();
  final prepared = Completer<void>();
  Source? source;
  int pauses = 0, starts = 0;
  bool disposed = false;

  @override
  Stream<void> get completed => done.stream;
  @override
  Future<void> prepare(Source value) {
    source = value;
    return prepared.future;
  }
  @override
  Future<void> pause() async { pauses++; }
  @override
  Future<void> resume() async { starts++; }
  @override
  Future<void> dispose() async {
    disposed = true;
    unawaited(done.close());
  }
}

void main() {
  final Json data = jsonDecode(
    File('assets/data/quran/hafs.json').readAsStringSync(),
  );
  final b = Hafs(data);

  test('Exact Quran JSON 3.1.2 verses and Quran-Meta 7.1.0 page and juz starts', () {
    String digest(List<Object> items) =>
        sha256.convert(utf8.encode(items.join('\n'))).toString();
    expect(digest(b.verses), '39ff52afa15b2e3f1027dda4dfbcfeec5b4001a19430ccc3e141a2d0f1b490c0');
    expect(digest(b.pages), '687d45553aa3fea01d25b633042cf2d3adbeec5f6484792d116d95aa4c6725d3');
    expect(digest(b.parts), '61f0a0e650e8e6d728abc1512dbc03ce07efb2d5a100ab7afcd85f2fbd6ca533');
  });

  test('604 pages preserve all 6236 verses at multiple screen capacities', () {
    var absolute = 0, mixedPages = 0;
    for (var page = 1; page <= 604; page++) {
      final words = b.pageWords(page);
      if (b.chapterOf[words.first.n] != b.chapterOf[words.last.n]) mixedPages++;
      for (final capacity in [1, 9, 40, 9999]) {
        var cursor = 0;
        final sections = b.sections(words, (a, z) => z - a <= capacity);
        for (final (a, z) in sections) {
          if (a != cursor || z <= a || z - a > capacity ||
              b.chapterOf[words[a].n] != b.chapterOf[words[z - 1].n]) {
            fail('Invalid section on page $page at [$a, $z)');
          }
          cursor = z;
        }
        expect(cursor, words.length);
      }
      var index = 0;
      for (final n in b.onPage(page)) {
        expect(n, ++absolute);
        expect(b.page(n), page);
        expect(b.offset(n), index);
        final text = <String>[];
        while (index < words.length && words[index].n == n) {
          final word = words[index++];
          text.add(b.verse(n).substring(word.a, word.z));
        }
        expect(text.join(' '), b.verse(n));
        expect(b.chapterVerses(n)[b.number(n) - 1], n);
      }
      expect(index, words.length);
    }
    expect(absolute, 6236);
    expect(mixedPages, 51);
  });

  test('Each reciter addresses every chapter and verse by its exact key', () {
    for (final reciter in QuranReciter.values) {
      var n = 0;
      for (final (i, s) in b.surahs.indexed) {
        for (int v = 1; v <= s['count']; v++) {
          final key = '${(i + 1).toString().padLeft(3, "0")}${v.toString().padLeft(3, "0")}';
          final src = reciter.sources(b, ++n).whereType<UrlSource>().first;
          if (src.url != 'https://everyayah.com/data/${reciter.folder}/$key.mp3') {
            fail('Incorrect recording key at $n for ${reciter.name}');
          }
        }
      }
      expect(n, 6236);
    }
  });

  Future<SakinahStore> setup(WidgetTester t) async {
    mockQuranBundle(data, {});
    final store = SakinahStore.memory();
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(1200, 1200);
    addTearDown(t.view.reset);
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: Text('open'))));
    return store;
  }

  testWidgets('Shared printed pages open the selected surah and resume it', (t) async {
    final store = await setup(t);
    Future<void> open(int? n) async {
      unawaited(openQuranReader(t.element(find.text('open')), store, () {}, verse: n));
      await t.pumpAndSettle();
    }
    await open(670); // First verse of Al-Maidah follows 4:176 on page 106.
    expect(store.data['readAt'], 106);
    expect(store.data['last'], 5);
    expect(find.byTooltip('علامة عند المائدة • 1'), findsOneWidget);
    await t.tap(find.byTooltip('السابق'));
    await t.pumpAndSettle();
    expect(store.data['last'], 4);
    expect(find.textContaining('سورة المائدة', findRichText: true), findsNothing);
    await t.tap(find.byTooltip('التالي'));
    await t.pumpAndSettle();
    expect(store.data['readWord'], b.offset(670));
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await open(null);
    expect(find.byTooltip('علامة عند المائدة • 1'), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await open(6231);
    expect(store.data['readAt'], 604);
    expect(store.data['last'], 114);
    expect(find.byTooltip('علامة عند الناس • 1'), findsOneWidget);
    expect(find.textContaining('سورة الفلق', findRichText: true), findsNothing);
  });

  testWidgets('Queue follows active ayah, pauses, resumes, skips and cancels stale loads', (t) async {
    final store = await setup(t);
    final attempts = <_Audio>[];
    var delay = false, overlap = false;
    unawaited(openQuranReader(t.element(find.text('open')), store, () {},
      verse: 1, audioDirectory: () async => null, createAudio: () {
        if (attempts.isNotEmpty && !attempts.last.disposed) overlap = true;
        final audio = _Audio();
        attempts.add(audio);
        if (!delay) audio.prepared.complete();
        return audio;
      },
    ));
    await t.pumpAndSettle();
    Future<void> press(String tooltip) async {
      await t.tap(find.byTooltip(tooltip));
      await t.pumpAndSettle();
    }
    // Choose a known queue, independent of how many words fit a test font.
    await t.tap(find.byKey(const ValueKey('recitation-settings')));
    await t.pumpAndSettle();
    await t.tap(find.text('تشغيل'));
    await t.pumpAndSettle();
    expect((attempts.single.source as AssetSource).path, 'audio/v1.mp3');
    await press('إيقاف مؤقت');
    await t.pump(const Duration(minutes: 7));
    expect(attempts.single.pauses, 1);
    await press('استئناف التلاوة');
    expect(attempts.single.starts, 2);
    attempts.single.done.add(null);
    await t.pump();
    await t.pumpAndSettle();
    expect(attempts.first.disposed, isTrue);
    expect(attempts, hasLength(2));
    expect(store.data['readWord'], b.offset(2));
    expect((attempts.last.source as AssetSource).path, 'audio/v2.mp3');
    expect(find.byTooltip('علامة عند الفاتحة • 2'), findsOneWidget);
    await press('السورة التالية');
    expect(store.data['readAt'], 2);
    expect(find.byTooltip('علامة عند البقرة • 1'), findsOneWidget);
    await press('الآية السابقة');
    expect(store.data['readAt'], 1);
    expect(store.data['readWord'], b.offset(7));
    delay = true;
    await press('الآية التالية');
    final lateAudio = attempts.last;
    await press('إيقاف التلاوة');
    lateAudio.prepared.complete();
    await t.pumpAndSettle();
    expect(lateAudio.disposed, isTrue);
    expect(lateAudio.starts, 0);
    expect(overlap, isFalse);
    expect(find.byIcon(Icons.volume_up_outlined), findsOneWidget);
  });

  testWidgets('Lay out all 604 reader pages with the bundled Amiri font', (t) async {
    final bytes = File('assets/fonts/script.ttf').readAsBytesSync();
    final font = FontLoader('Amiri')
      ..addFont(Future.value(ByteData.sublistView(bytes)));
    await t.runAsync(() async { await font.load(); });
    final store = await setup(t);
    for (var page = 1; page <= 604; page++) {
      t.view.physicalSize = page.isEven ? const Size(1264, 700) : const Size(980, 680);
      unawaited(openQuranReader(t.element(find.text('open')), store, () {},
          verse: b.pageWords(page).first.n));
      await t.pumpAndSettle();
      expect(store.data['readAt'], page, reason: 'Page $page');
      expect(t.takeException(), isNull, reason: 'Layout on page $page');
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
    }
  }, timeout: const Timeout(Duration(minutes: 12)));
}
