import 'dart:io';
import 'package:flutter/material.dart';
import 'dart:convert';
import 'package:sakinah/prayer/prayer.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sakinah/prayer/pages.dart';
import 'package:sakinah/storage/store.dart';

void main() {
  late SakinahStore store;
  setUp(
    () => store = SakinahStore.memory({
      'alarms': {'lead': 12},
    }),
  );
  tearDown(() => store.dispose());
  Future<void> render(WidgetTester t, Widget page) async {
    t.view.physicalSize = const Size(360, 760);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        supportedLocales: const [Locale('ar')],
        home: page,
      ),
    );
    await t.pumpAndSettle();
  }

  Future<void> click(WidgetTester t, String title) async {
    final target = find.text(title).first;
    await Scrollable.ensureVisible(t.element(target), alignment: 0.5);
    await t.pumpAndSettle();
    await t.tap(target);
    await t.pumpAndSettle();
  }

  testWidgets('Location changes city and remembers local profile', (t) async {
    final places = PlaceDirectory.fromJson(
      jsonDecode(File('assets/data/places.json').readAsStringSync()),
    );
    await render(t, LocationPage(store: store, directory: places));
    await click(t, '12 ساعة');
    expect(store.data['hourCycle'], '12');
    await click(t, 'البحث عن مدينة أو حي');
    await t.enterText(find.byType(TextField), 'Jubail');
    await t.pump(const Duration(milliseconds: 200));
    await t.pumpAndSettle();
    await click(t, 'الجبيل');
    expect(store.data['city'][0], 'الجبيل');
    await click(t, 'طريقة الحساب');
    await click(t, 'دبي');
    expect(store.data['method'], 'Dubai');
    await click(t, 'المدة بين الأذان والإقامة');
    await t.enterText(find.byType(TextField).first, '١٧');
    await click(t, 'حفظ');
    expect(store.data['iqamaByLocation'].values.first['fajr'], 17);
    expect(store.data['alarms']['lead'], 12);
  });
  testWidgets('Manual coordinates validate and retain IANA zone', (t) async {
    await render(t, LocationPage(store: store));
    await click(t, 'الإحداثيات والمنطقة الزمنية');
    await t.enterText(find.byType(TextField).at(0), 'لندن');
    await t.enterText(find.byType(TextField).at(1), '٩١');
    await click(t, 'اعتماد الموقع');
    expect(find.textContaining('تحقق من خط العرض'), findsOneWidget);
    expect(store.data['city'], isNull);
    await t.enterText(find.byType(TextField).at(1), '٥١٫٥');
    await t.enterText(find.byType(TextField).at(2), '-٠٫١٢');
    await click(t, 'المنطقة الزمنية');
    await t.enterText(find.byType(TextField).last, 'London');
    await t.pumpAndSettle();
    await click(t, 'Europe/London');
    await click(t, 'اعتماد الموقع');
    expect(store.data['city'], [
      'لندن',
      51.5,
      -0.12,
      'Europe/London',
      'UmmAlQura',
    ]);
  });
  testWidgets('Calendar month navigation and converter', (t) async {
    await render(t, CalendarPage(store: store));
    await t.tap(find.byTooltip('الشهر التالي'));
    await t.pumpAndSettle();
    await click(t, 'تحويل التاريخ');
    await click(t, 'ميلادي');
    final inputs = find.byType(TextField);
    await t.enterText(inputs.at(0), '٢٩');
    await t.enterText(inputs.at(1), '٢');
    await t.enterText(inputs.at(2), '٢٠٢٥');
    await t.pumpAndSettle();
    expect(find.textContaining('تحقق من التاريخ'), findsOneWidget);
    await t.enterText(inputs.at(0), '١');
    await t.enterText(inputs.at(1), '٣');
    await t.pumpAndSettle();
    expect(find.text('1 رمضان 1446 هـ'), findsOneWidget);
    await click(t, 'عرض المواقيت');
    expect(find.text('1 رمضان 1446 هـ'), findsOneWidget);
  });
  testWidgets('Qibla offers true north without a compass', (t) async {
    await render(t, QiblaPage(store: store));
    expect(find.textContaining('الاتجاه ثابت'), findsOneWidget);
    await click(t, 'تغيير الموقع');
    expect(find.text('الموقع والمواقيت'), findsOneWidget);
  });
}
