import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sakinah/main.dart';
import 'package:sakinah/palette.dart';
import 'package:sakinah/services/alerts.dart';
import 'package:sakinah/storage/store.dart';

void main() {
  test('Theme survives closing and reopening the profile', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive:true));
    for(final id in ['system', ...Palette.values.map((p)=>p.name)]) {
      final s = await SakinahStore.open(directory:dir);
      await s.patch({'theme':id});
      s.dispose();
      final restored = await SakinahStore.open(directory:dir);
      expect(restored.data['theme'],id);
      restored.dispose();
    }
    expect(Palette.resolve('system', systemDark:true), Palette.dark);
    expect(Palette.resolve('invalid'), Palette.light);
    expect(Palette.black.canvas, 0xff000000);
    expect(Palette.white.canvas, 0xffffffff);
  });
  for(final width in [360,1200]) {
    testWidgets('Switch theme inside settings $width', (t) async {
      t.view.devicePixelRatio=1;
      t.view.physicalSize=Size(width.toDouble(),900);
      addTearDown(t.view.reset);
      final s=SakinahStore.memory();
      final a=Alerts(s);
      await t.pumpWidget(Sakinah(store:s,alerts:a));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('الإعدادات').first);
      await t.pumpAndSettle();
      for(final p in Palette.values) {
        final picker=find.byKey(const ValueKey('theme-picker'));
        await t.ensureVisible(picker);
        await t.pumpAndSettle();
        await t.tap(picker);
        await t.pumpAndSettle();
        final tile=find.byKey(ValueKey('palette-${p.name}'));
        await t.ensureVisible(tile);
        await t.pumpAndSettle();
        await t.tap(tile);
        await t.pumpAndSettle();
        expect(s.data['theme'],p.name);
        expect(Theme.of(t.element(picker)).scaffoldBackgroundColor,Color(p.canvas));
      }
      await t.pumpWidget(const SizedBox.shrink());
      a.dispose();s.dispose();
    });
  }
}
