import 'dart:io';
import 'dart:convert';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sakinah/quran/quran.dart';
import 'package:sakinah/quran/model.dart';
import 'package:sakinah/storage/store.dart';

void main() {
  final Json data = jsonDecode(File('assets/data/quran/hafs.json').readAsStringSync());
  final b = Hafs(data);

  test('Reciter URLs use correct chapter and verse without switching voices', () {
    expect(QuranReciter.values.length, 24);
    expect(QuranReciter.values.map((r) => r.folder).toSet(), hasLength(24));
    expect(QuranReciter.values.map((r) => r.label).toSet(), hasLength(24));
    expect(QuranReciter.from('unrecognized'), QuranReciter.alafasy);
    for (final r in QuranReciter.values) {
      expect(QuranReciter.from(r.name), r);
      for (final (n, code) in [(1,'001001'),(262,'002255'),(6236,'114006')]) {
        final options = r.sources(b,n);
        final remote = options.whereType<UrlSource>().first;
        expect(remote.url,'https://everyayah.com/data/${r.folder}/$code.mp3');
        if (r != QuranReciter.alafasy) {
          expect(options, hasLength(1));
          expect(r.isLocal(b,n), false);
        }
      }
    }
    expect(QuranReciter.alafasy.sources(b,262).first,isA<AssetSource>());
  });

  test('Repeat selected range or each verse independently with limits', () {
    expect(recitationOrder([2,3],2,true),[2,2,3,3]);
    expect(recitationOrder([2,3],2,false),[2,3,2,3]);
    expect(recitationOrder([2],0,true),[2]);
    expect(recitationOrder([2],11,false),hasLength(10));
  });

  test('Offline files ignore partial, malformed and cancelled transfers', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive:true));
    final files = RecitationFiles(dir);
    const voice = QuranReciter.sudais;
    final body = [0xff,0xfb,0x90,...List.filled(1300,0)];
    await files.save(voice,1, Stream.value(body),body.length,()=>false);
    await files.save(voice,2, Stream.value(body),body.length,()=>true);
    await expectLater(files.save(voice,3,Stream.value(body),body.length+1,()=>false),
      throwsFormatException);
    await expectLater(files.save(voice,4,Stream.value(List.filled(1300,0)),1300,()=>false),
      throwsFormatException);
    final fresh = RecitationFiles(dir);
    await fresh.index();
    expect(fresh.lookup(voice,1)?.lengthSync(),body.length);
    expect(fresh.lookup(QuranReciter.maher,1),isNull);
    expect(fresh.folder(voice).listSync(),hasLength(1));
    await fresh.remove(voice,[1,2,3,4]);
    expect(fresh.lookup(voice,1),isNull);
    expect(fresh.folder(voice).listSync(),isEmpty);
  });

  testWidgets('Change reciter and save without starting audio', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200,900);
    addTearDown(tester.view.reset);
    mockQuranBundle(data,{});
    final store = SakinahStore.memory();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: QuranPage(store:store,openPlan:(){})),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('متابعة القراءة'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('recitation-settings')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('reciter-choice')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(QuranReciter.maher.label).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('حفظ'));
    await tester.pumpAndSettle();
    expect(store.data['quranReciter'],'maher');
    expect(find.byTooltip('القارئ والتكرار • ماهر المعيقلي'),findsOneWidget);
  });
}
