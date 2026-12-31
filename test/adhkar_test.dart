import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:sakinah/adhkar.dart';
import 'package:sakinah/storage/store.dart';
import 'package:sakinah/prayer/prayer.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    initializePrayerTimeZones();
    await AdhkarPage.load();
    for (final f in {
      'Kufi': 'kufi',
      'Amiri': 'script',
      'Readex': 'ui',
    }.entries) {
      final loader = FontLoader(f.key)
        ..addFont(rootBundle.load('assets/fonts/${f.value}.ttf'));
      await loader.load();
    }
  });
  test(
    'catalog entries address real files, trusted URLs, and valid verses',
    () {
      final data = jsonDecode(
        File('assets/data/adhkar.json').readAsStringSync(),
      );
      final ids = <String>{};
      expect(data['groups'].length, 32);
      expect(data['hisn'].length, 298);
      for (final g in data['groups']) {
        for (final item in g['items']) {
          expect(ids.add(item['id']), true);
          expect(item['text'], isNotEmpty);
          expect(item['n'], greaterThan(0));
          for (final n in item['verses'] ?? []) {
            expect(n, inInclusiveRange(1, 6236));
          }
          for (final String path in item['audio'] ?? []) {
            if (path.startsWith('https://')) {
              expect(Uri.parse(path).host, 'static.lifewithallah.com');
            } else {
              expect(File(path).lengthSync(), greaterThan(0));
            }
          }
        }
      }
    },
  );
  Future<void> open(WidgetTester t, SakinahStore s) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(360, 830);
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: ThemeData(fontFamily: 'Kufi'),
        home: Scaffold(body: AdhkarPage(store: s)),
      ),
    );
    await t.pumpAndSettle();
  }

  testWidgets('adhkar day rollover, favorite, count, and linked meaning', (
    t,
  ) async {
    final s = SakinahStore.memory({
      'day': '2001-01-01',
      'counts': {'morning-0': 1, 'salat-0': 1},
    });
    await open(t, s);
    expect(s.data['counts'], {'salat-0': 1});
    await t.tap(find.text('أذكار الصباح'));
    await t.pumpAndSettle();
    expect(find.byTooltip('استماع'), findsOneWidget);
    await t.tap(find.byTooltip('المفضلة'));
    await t.pumpAndSettle();
    expect(s.data['favorites'], ['morning-0']);
    await t.tap(find.text('تكرار 0 من 1'));
    await t.pumpAndSettle();
    expect(s.data['counts']['morning-0'], 1);
    expect(find.text('2 من 13'), findsOneWidget);
    for (int i = 0; i < 3; i++) {
      await t.tap(find.byTooltip('التالي'));
      await t.pumpAndSettle();
    }
    await t.tap(find.byTooltip('المعاني'));
    await t.pumpAndSettle();
    expect(find.textContaining('شرح حصن المسلم'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('standalone counter, Hisn and unvocalized search', (t) async {
    final s = SakinahStore.memory();
    await open(t, s);
    await t.tap(find.text('المسبحة'));
    await t.pumpAndSettle();
    await t.tap(find.text('0'));
    await t.pumpAndSettle();
    expect(s.data['counter'], 1);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await t.tap(find.text('حصن المسلم'));
    await t.pumpAndSettle();
    expect(find.text('المقدمة'), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'اصبحنا');
    await t.pumpAndSettle();
    expect(find.text('0 نتيجة'), findsNothing);
    expect(find.textContaining('نتيجة'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('custom section and custom dua keep stable identifiers', (
    t,
  ) async {
    final s = SakinahStore.memory();
    await open(t, s);
    await t.ensureVisible(find.text('قسم جديد'));
    await t.pumpAndSettle();
    await t.tap(find.text('قسم جديد'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextFormField).first, 'ورد خاص');
    await t.pumpAndSettle();
    await t.tap(find.text('حفظ'));
    await t.pumpAndSettle();
    final id = s.data['folders'].first['id'];
    expect(id, startsWith('folder-'));
    await t.ensureVisible(find.text('ورد خاص'));
    await t.pumpAndSettle();
    await t.tap(find.text('ورد خاص'));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('إضافة ذكر'));
    await t.pumpAndSettle();
    await t.tap(find.text('إضافة ذكر'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextFormField).first, 'اللهم اهدني');
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextFormField).last, '٣');
    await t.pumpAndSettle();
    await t.tap(find.text('حفظ'));
    await t.pumpAndSettle();
    expect(s.data['custom'].first['group'], id);
    expect(s.data['custom'].first['n'], 3);
    final copy = SakinahStore.memory();
    await copy.restore(s.exportJson());
    expect(copy.data['custom'], s.data['custom']);
    await t.pumpWidget(const SizedBox());
  });
}
