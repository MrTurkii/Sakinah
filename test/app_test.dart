import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sakinah/main.dart';
import 'package:sakinah/storage/store.dart';
import 'package:sakinah/services/alerts.dart';
import 'package:sakinah/prayer/prayer.dart';

class FakeHost extends Alerts {
  FakeHost(super.store);
  @override
  bool get supported => true;
  final sent = <String>[];
  bool ack = false;
  @override
  bool windows = false;
  bool legacyActive = false;
  @override
  Future<Json> call(String method, [Object? payload]) async {
    sent.add(method);
    return {'saved': ack, 'allowed': true, 'legacyActive': legacyActive};
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    initializePrayerTimeZones();
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
    for (final f in {
      'Kufi': 'kufi',
      'Thuluth': 'thuluth',
      'Ruqaa': 'brand',
      'Amiri': 'script',
      'Readex': 'ui',
      'Latin': 'latin',
    }.entries) {
      final loader = FontLoader(f.key)
        ..addFont(rootBundle.load('assets/fonts/${f.value}.ttf'));
      await loader.load();
    }
  });
  test(
    'An active Windows 1.5 schedule blocks duplicate enrollment until disabled',
    () async {
      final store = SakinahStore.memory({
        'alarms': {'beforePrayer': true, 'lead': 1},
      });
      final host = FakeHost(store)
        ..windows = true
        ..legacyActive = true
        ..ack = true;
      await host.apply();
      expect(host.sent, contains('status'));
      expect(host.sent, isNot(contains('schedule')));
      expect(host.sent, contains('widget'));
      expect(host.feedback, contains('الإصدار السابق'));
      host.legacyActive = false;
      await host.apply(force: true);
      expect(host.sent.where((v) => v == 'schedule'), hasLength(1));
      expect(store.data['hadAlerts'], true);
      host.dispose();
      store.dispose();
    },
  );
  test('Windows close drains debounced edits without reapplying unchanged data', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final store = await SakinahStore.open(directory: dir);
    final host = FakeHost(store)
      ..windows = true
      ..ack = true;
    addTearDown(store.dispose);
    addTearDown(host.dispose);
    await host.start();
    await host.apply();
    host.sent.clear();
    final patch = store.patch({
      'showWidget': true,
      'alarms': {'beforePrayer': true, 'lead': 4},
      'windowsMedia': {'shortAdhan': false, 'volume': 55},
    });
    await host.prepareExit();
    await patch;
    expect(host.sent.where((s) => s == 'widget'), hasLength(1));
    expect(host.sent.where((s) => s == 'schedule'), hasLength(1));
    final restored = await SakinahStore.open(directory: dir);
    addTearDown(restored.dispose);
    expect(restored.data['showWidget'], true);
    expect(restored.data['alarms']['lead'], 4);
    expect(restored.data['windowsMedia']['volume'], 55);
    expect(restored.data['hadAlerts'], true);
    host.sent.clear();
    await host.prepareExit();
    expect(host.sent, isEmpty);
  });
  test('A newer profile preserves native widget and reminders even on refresh', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/profile.json');
    await file.writeAsString('{"schema":8}');
    final store = await SakinahStore.open(directory: dir);
    final host = FakeHost(store)..windows = true;
    addTearDown(store.dispose);
    addTearDown(host.dispose);
    expect(store.locked, isTrue);
    await host.start();
    await store.patch({'showWidget': false, 'alertsEdited': true});
    await host.apply(force: true);
    await host.prepareExit();
    expect(host.sent, isEmpty);
    expect(await file.readAsString(), '{"schema":8}');
  });
  test('Update checks never offer rollback or malformed releases', () {
    for (final v in ['1.5.4', '1.6.0', '1.6.1', '1.6.2', '1.6.3', '1.6.1.exe', 'x', '1.7']) {
      expect(newer(v,current:'1.6.3'), false);
    }
    expect(newer('1.6.4',current:'1.6.3'), true);
  });
  test(
    'An unconfirmed schedule is retried, successful schedules deduplicate',
    () async {
      final store = SakinahStore.memory({
        'alarms': {'adhan': true},
      });
      final a = FakeHost(store);
      await a.apply();
      expect(a.feedback, contains('لم يؤكد'));
      a.ack = true;
      await a.apply();
      await a.apply();
      expect(a.sent.where((s) => s == 'schedule').length, 2);
      await store.patch({'alarms': {}});
      await a.apply();
      expect(a.sent.last, 'widget');
      expect(a.sent.where((s) => s == 'schedule').length, 3);
    },
  );
  test('Successful opt-out is not repeated when resuming after a test', () async {
    final store = SakinahStore.memory({'alertsEdited': true, 'alarms': {}});
    final host = FakeHost(store)..ack = true;
    await host.apply();
    expect(store.data['hadAlerts'], false);
    await host.apply(force: true);
    expect(host.sent.where((s) => s == 'schedule'), hasLength(1));
    expect(host.sent, contains('status'));
    host.dispose();
    store.dispose();
  });

  test('Failed forced refresh retries despite the previous successful key', () async {
    final store = SakinahStore.memory({'alarms': {'adhan': true}});
    final host = FakeHost(store)..ack = true;
    await host.apply();
    host.ack = false;
    await host.apply(force: true);
    host.ack = true;
    await host.apply();
    expect(host.sent.where((s) => s == 'schedule'), hasLength(3));
    host.dispose();
    store.dispose();
  });

  for (final width in [360, 430, 900, 1200, 1264, 1920]) {
    testWidgets('RTL home, settings and retained lead $width', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = Size(width.toDouble(), width==1264?680:900);
      addTearDown(t.view.reset);
      final s = SakinahStore.memory({
        'hourCycle':width==1264?'12':'24',
        'city': ['الجبيل', 26.99921, 49.67047, 'Asia/Riyadh', 'UmmAlQura'],
      });
      final a = Alerts(s);
      final key = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(
          key: key,
          child: Sakinah(store: s, alerts: a),
        ),
      );
      await t.pumpAndSettle();
      await t.runAsync(() async {
        for (final name in ['word.png', 'makkah.jpg']) {
          await precacheImage(
            AssetImage('assets/images/$name'),
            t.element(find.byType(Home)),
          );
        }
      });
      await t.pumpAndSettle();
      expect(find.text('الجبيل'), findsOneWidget);
      expect(find.text('مواقيت اليوم'),findsOneWidget);
      expect(find.textContaining(RegExp(r'^\d{2}:\d{2}:\d{2}$')),findsOneWidget);
      if (Platform.environment.containsKey('SAKINAH_PREVIEW'))
        await t.runAsync(() async {
          final b =
              key.currentContext!.findRenderObject() as RenderRepaintBoundary;
          final im = await b.toImage(pixelRatio: 1.5);
          final data = await im.toByteData(format: ui.ImageByteFormat.png);
          File(
            '${Platform.environment['SAKINAH_PREVIEW']}/home-$width.png',
          ).writeAsBytesSync(data!.buffer.asUint8List());
          im.dispose();
        });
      await t.tap(find.byTooltip('التنبيهات'));
      await t.pumpAndSettle();
      final finder = find.byKey(const ValueKey('lead'));
      expect(t.widget<DropdownButton<int>>(finder).value, 1);
      expect(t.widget<DropdownButton<int>>(finder).items!.length, 15);
      t.widget<DropdownButton<int>>(finder).onChanged!(13);
      await t.pumpAndSettle();
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('التنبيهات'));
      await t.pumpAndSettle();
      expect(t.widget<DropdownButton<int>>(finder).value, 13);
      await t.pumpWidget(const SizedBox.shrink());
      a.dispose();
      s.dispose();
    });
  }
}
