import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sakinah/main.dart';
import 'package:sakinah/quran/quran.dart';
import 'package:sakinah/storage/store.dart';

void main() {
  test('Prayer journal keeps local dates separate and supports undo', () {
    final day = DateTime.utc(2026,1,1);
    final yesterday = day.subtract(const Duration(days:1));
    final log = prayerLog({},yesterday,'isha',true);
    final today = prayerLog({'prayerLog':log},day,'fajr',true);
    expect(today['2025-12-31'],['isha']);
    expect(today['2026-01-01'],['fajr']);
    expect(prayerLog({'prayerLog':today},day,'fajr',false),log);
    expect(SakinahStore.memory({'prayerLog':today}).exportJson(),
      isNot(contains('prayerLog')));
  });

  testWidgets('Open second wird segment across page 604 without crediting unread pages',(t) async {
    mockQuranBundle(jsonDecode(File('assets/data/quran/hafs.json').readAsStringSync()),{});
    final s=SakinahStore.memory({'plan':{'origin':600,'value':10,'mode':'pages','sessions':2}});
    var opened=false;
    await t.pumpWidget(MaterialApp(home:Scaffold(body:KhatmaPage(
      store:s,openReader:()=>opened=true,openReminders:(){}))));
    await t.pumpAndSettle();
    final target=find.byKey(const ValueKey('session-2'));
    await t.scrollUntilVisible(target,160,scrollable:find.byType(Scrollable).first);
    await t.pumpAndSettle();
    await t.tap(target);
    await t.pumpAndSettle();
    expect(opened,true);
    expect(s.data['readAt'],1);
    expect(s.data['khatma'],isNull);
  });
}
