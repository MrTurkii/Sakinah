import 'dart:io';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:sakinah/quran/quran.dart';
import 'package:sakinah/quran/model.dart';
import 'package:sakinah/storage/store.dart';

void main() {
  test('Complete Hafs boundaries and verse keys', () {
    final b = Hafs(
      jsonDecode(File('assets/data/quran/hafs.json').readAsStringSync()),
    );
    expect(b.key(6236), 'q:114:6');
    expect(b.key(262), 'q:2:255');
    expect(b.audio(262), 'v262');
    expect(
      [for (int p = 1; p <= 604; p++) ...b.onPage(p)],
      [for (int i = 1; i <= 6236; i++) i],
    );
    for (int n = 1; n <= 6236; n++) {
      expect(b.verse(n), isNotEmpty);
      expect(b.part(n), inInclusiveRange(1, 30));
    }
  });
  test('No missed pages with 5 sessions and non-first starting juz', () {
    final day = DateTime.utc(2026, 1, 1);
    for (final mode in ['days', 'pages']) {
      for (final value in [1, 2, 5, 23, 30, 80, 603, 604]) {
        final data = {
          'plan': {
            'mode': mode,
            'value': value,
            'origin': 582,
            'start': '2026-01-01',
            'sessions': 5,
          },
        };
        final pages = <int>[];
        final w = Wird(data, day);
        for (int d = 0; d < w.days; d++) {
          final today = Wird(data, day.add(Duration(days: d)));
          for (int i = 1; i <= today.sessions; i++) {
            for (
              int n = today.boundary(i - 1) + 1;
              n <= today.boundary(i);
              n++
            ) {
              pages.add(w.page(n));
            }
          }
        }
        expect(pages.first, 582);
        expect(pages.last, 581);
        expect(pages.length, 604);
        expect(pages.toSet().length, 604);
      }
    }
  });
  testWidgets('RTL reader saves progress, shows meanings, and turns pages', (
    tester,
  ) async {
    mockQuranBundle(
      jsonDecode(File('assets/data/quran/hafs.json').readAsStringSync()),
      jsonDecode(File('assets/data/quran/meanings.json').readAsStringSync()),
    );
    final store = SakinahStore.memory();
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: QuranPage(store: store, openPlan: () {}),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('متابعة القراءة'));
    await tester.pumpAndSettle();
    expect(store.data['readAt'], 1);
    await tester.tap(find.text('معاني الكلمات'));
    await tester.pumpAndSettle();
    expect(find.text('التفسير الميسّر'), findsWidgets);
    Navigator.pop(tester.element(find.text('معاني الكلمات').last));
    await tester.pumpAndSettle();
    await tester.dragFrom(const Offset(180, 300), const Offset(230, 0));
    await tester.pumpAndSettle();
    expect(store.data['readWord'] > 0 || store.data['readAt'] == 2, true);
  });

  testWidgets('Dark RTL reader saves progress, shows meanings, and turns pages', (
    tester,
  ) async {
    mockQuranBundle(
      jsonDecode(File('assets/data/quran/hafs.json').readAsStringSync()),
      jsonDecode(File('assets/data/quran/meanings.json').readAsStringSync()),
    );
    final store = SakinahStore.memory({'tajwid': true});
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: QuranPage(store: store, openPlan: () {}),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('متابعة القراءة'));
    await tester.pumpAndSettle();
    expect(store.data['readAt'], 1);
    expect(tester.widget<BackButton>(find.byType(BackButton).first)
        .color!.computeLuminance(), lessThan(.1));
    await tester.tap(find.byType(PopupMenuButton<String>).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('القراءة الليلية'));
    await tester.pumpAndSettle();
    expect(store.data['nightPaper'], true);
    expect(tester.widget<BackButton>(find.byType(BackButton).first)
        .color!.computeLuminance(), greaterThan(.75));
    await tester.tap(find.text('معاني الكلمات'));
    await tester.pumpAndSettle();
    expect(find.text('التفسير الميسّر'), findsWidgets);
    Navigator.pop(tester.element(find.text('معاني الكلمات').last));
    await tester.pumpAndSettle();
    await tester.dragFrom(const Offset(180, 300), const Offset(230, 0));
    await tester.pumpAndSettle();
    expect(store.data['readWord'] > 0 || store.data['readAt'] == 2, true);
  });

  testWidgets(
    'Configure khatma, open reading and reminders, credit daily goal',
    (tester) async {
      mockQuranBundle(
        jsonDecode(File('assets/data/quran/hafs.json').readAsStringSync()),
        {},
      );
      final store = SakinahStore.memory();
      int reading = 0, reminders = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: KhatmaPage(
              store: store,
              openReader: () => reading++,
              openReminders: () => reminders++,
            ),
          ),
        ),
      );
      await tester.tap(find.text('ختمة جديدة'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), '٣٠');
      await tester.tap(find.text('حفظ'));
      await tester.pumpAndSettle();
      expect(store.data['plan']['value'], 30);
      await tester.tap(find.text('قراءة الورد'));
      await tester.pumpAndSettle();
      expect(reading, 1);
      expect(store.data['readAt'], 1);
      await tester.scrollUntilVisible(find.text('أتممت الورد كاملًا'), 140);
      await tester.pumpAndSettle();
      await tester.tap(find.text('أتممت الورد كاملًا'));
      await tester.pumpAndSettle();
      expect(store.data['khatma'], 21);
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('تذكير الورد اليومي'), 140);
      await tester.pumpAndSettle();
      await tester.tap(find.text('تذكير الورد اليومي'));
      expect(reminders, 1);
    },
  );
}
