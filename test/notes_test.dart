import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sakinah/quran/quran.dart';
import 'package:sakinah/storage/store.dart';

void main() {
  testWidgets('Verse notes support highlighting, editing, search and deletion', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(1200, 1000);
    addTearDown(t.view.reset);
    mockQuranBundle(
      jsonDecode(File('assets/data/quran/hafs.json').readAsStringSync()),
      jsonDecode(File('assets/data/quran/meanings.json').readAsStringSync()),
    );
    final s = SakinahStore.memory();
    addTearDown(s.dispose);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: QuranPage(store: s, openPlan: () {}),
        ),
      ),
    );
    await t.pumpAndSettle();
    Future<void> press(Finder f) async {
      await t.ensureVisible(f);
      await t.pumpAndSettle();
      await t.tap(f);
      await t.pumpAndSettle();
    }
    showQuranMeanings(t.element(find.byType(QuranPage)), s, [1]);
    await t.pumpAndSettle();
    await press(find.byKey(const ValueKey('note-1')));
    await t.enterText(find.byType(TextFormField), 'تَأَمُّل');
    await press(find.text('أزرق'));
    await press(find.text('حفظ'));
    expect(s.data['verseNotes']['1']['tone'], 'blue');
    expect(s.data['verseNotes']['1']['text'], 'تَأَمُّل');
    expect(s.exportJson(), isNot(contains('تَأَمُّل')));
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await press(find.text('ملاحظاتي'));
    await t.enterText(find.byType(TextField), 'تامل');
    await t.pumpAndSettle();
    expect(find.text('تَأَمُّل'), findsOneWidget);
    await press(find.byTooltip('تعديل الملاحظة والتظليل'));
    await t.enterText(find.byType(TextFormField), 'تأمل في الآية');
    await press(find.text('حفظ'));
    expect(s.data['verseNotes']['1']['text'], 'تأمل في الآية');
    await press(find.byTooltip('تعديل الملاحظة والتظليل'));
    await press(find.text('حذف'));
    await press(find.text('تأكيد الحذف'));
    expect(s.data['verseNotes'], isEmpty);
    expect(find.text('لا توجد نتائج'), findsOneWidget);
  });
}
