import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sakinah/prayer/prayer.dart';

const jubail = ['الجبيل', 26.99921, 49.67047, 'Asia/Riyadh', 'UmmAlQura'];
PrayerEngine make({
  Map<String, dynamic> alarms = const {},
  String cycle = '24',
  List city = jubail,
}) => PrayerEngine(
  PrayerSettings.fromJson({'city': city, 'hourCycle': cycle, 'alarms': alarms}),
);
void main() {
  final start = DateTime.utc(2026, 12, 16);
  test('17,712 legacy prayer instants across both Asr conventions', () {
    final data = jsonDecode(
      File('test/prayer/legacy_days.json').readAsStringSync(),
    );
    expect(data['startDate'], start.millisecondsSinceEpoch);
    var count = 0;
    for (final row in data['reference']) {
      final engine = PrayerEngine(PrayerSettings.fromJson(row));
      var i = 0;
      for (final times in row['days']) {
        final date = start.add(Duration(days: i++));
        final results = engine
            .day(date)
            .map((p) => p.time?.difference(date).inMinutes)
            .toList();
        expect(results, times, reason: '${row["city"]} $date');
        count += results.length;
      }
    }
    expect(count, 17712);
  });
  test('all places, aliases and GPS', () {
    final dir = PlaceDirectory.fromJson(
      jsonDecode(File('assets/data/places.json').readAsStringSync()),
    );
    expect(dir.places.length, 9247);
    expect(dir.places.where((p) => p.region > 0).length, 9230);
    expect(dir.search('Jubail').first.toJson(), jubail);
    expect(dir.search('الْجُبَيْل').first.name, 'الجبيل');
    final gps = dir.gps(27.0, 49.67, deviceZone: 'Europe/Paris');
    expect(gps.zone, 'Asia/Riyadh');
    expect(gps.lat, 27.0);
    expect(dir.gps(48.8, 2.3, deviceZone: 'Europe/Paris').zone, 'Europe/Paris');
    expect(make().qibla, inInclusiveRange(239, 245));
    expect(parseCoordinate('٢٦٫٩٩٩٢١'), 26.99921);
    expect(
      () => PrayerPlace(name: '', lat: 0, lon: 0, zone: 'Unknown/Here'),
      throwsFormatException,
    );
  });
  test('all 15 lead choices, selected prayers and sounds, daily rules', () {
    for (final n in [null, 0, -1, 16, 3.5, '20', '١٦'])
      expect(prayerLead(n), 1);
    expect(prayerLead('١٥'), 15);
    expect(
      [leadText(1), leadText(2), leadText(5), leadText(11)],
      ['دقيقة', 'دقيقتان', '5 دقائق', '11 دقيقة'],
    );
    for (var n = 1; n <= 15; n++) {
      final engine = make(
        alarms: {
          'morning': '06:30',
          'evening': '24:00',
          'adhan': true,
          'beforePrayer': true,
          'lead': n,
          'selected': ['asr'],
          'sound': 'adhan',
          'beforeSound': 'silent',
        },
      );
      expect(engine.settings.dailyRules().single['time'], '06:30');
      final options = engine.settings.androidRules().last['options'];
      expect(options['lead'], n);
      expect(options['selected'], ['asr']);
      final list = engine.plan(start, days: 1);
      expect(list.length, 2);
      expect(list.last['at'] - list.first['at'], n * 60000);
      expect(list.first['sound'], 'silent');
      expect(list.last['sound'], 'adhan');
      expect(list.first['title'], 'باقي ${leadText(n)} على صلاة العصر');
      expect(list.last['title'], 'حان الآن وقت صلاة العصر');
      expect(list.last['clock'], engine.day(start)[3].clock);
    }
    expect(make(alarms: {'adhan': true, 'selected': []}).plan(start), isEmpty);
    expect(make().settings.androidRules(), isEmpty);
  });
  test(
    'widget switches from adhan to iqama and next prayer at exact boundaries',
    () {
      final e = make();
      final asr = e.day(start)[3];
      final before = asr.time!.subtract(const Duration(milliseconds: 500));
      expect(e.timeline(before).count, '0:01');
      expect(e.widgetData(before)['kind'], 'prayer');
      expect(e.widgetData(before)['name'], 'العصر');
      expect(e.widgetData(asr.time!)['kind'], 'iqama');
      expect(e.timeline(asr.time!).remaining, const Duration(minutes: 20));
      expect(e.widgetData(asr.iqamaTime!)['name'], 'المغرب');
      expect(e.timeline(e.day(start).last.iqamaTime!).tomorrow, isTrue);
      expect(e.day(DateTime.utc(2026, 12, 18))[2].iqamaTime, isNull);
      final custom = e.settings.withMinutes({'maghrib': 90});
      expect(PrayerEngine(custom).day(start)[4].iqamaTime, isNull);
      expect(
        custom
            .withCity(PrayerPlace(name: 'الرياض', lat: 24.71, lon: 46.67))
            .minutes['maghrib'],
        10,
      );
    },
  );
  test('clock follows chosen city at midnight and DST transitions', () {
    final e = make(cycle: '12');
    expect(
      e.clock(DateTime.utc(2026, 12, 15, 21), seconds: true),
      '12:00:00 ص',
    );
    expect(e.clock(DateTime.utc(2026, 12, 16, 9)), '12:00 م');
    expect(e.timeline(DateTime.utc(2026, 12, 15, 21)).day, start);
    final us = make(
      city: ['نيويورك', 40.7, -74, 'America/New_York', 'NorthAmerica'],
    );
    final dst = DateTime.utc(2026, 3, 8, 7);
    expect(us.clock(dst.subtract(const Duration(minutes: 1))), '01:59');
    expect(us.clock(dst), '03:00');
    expect(us.offsetLabel(dst), 'UTC-04:00');
    expect(
      make(
        city: ['ترومسو', 69.65, 18.96, 'Europe/Oslo'],
      ).day(DateTime.utc(2026, 6, 21)).first.time,
      isNull,
    );
  });
  test('separate dawn reminder works without enabling Fajr adhan', () {
    final e = make(alarms: {
      'selected': ['asr'],
      'dawn': true,
    });
    final at = e.day(start).first.time!.subtract(const Duration(minutes: 20));
    expect(e.plan(start, days: 1).single['at'], at.millisecondsSinceEpoch);
  });
  test('international date line preserves local Friday and first Ramadan', () {
    final e = make(city: ['كيريتيماتي', 1.87, -157.4, 'Pacific/Kiritimati']);
    final friday = e.day(DateTime.utc(2026, 12, 18))[2];
    expect(e.local(friday.time!).day, 18);
    expect(friday.iqamaTime, isNull);
    final first = e.day(gregorianDate(1446, 9, 1)!);
    expect(first.last.time!.difference(first[4].time!).inMinutes, 120);
  });
  test('Ramadan and Umm al-Qura boundaries', () {
    expect(gregorianDate(1446, 9, 1), DateTime.utc(2025, 3, 1));
    expect(gregorianDate(1446, 9, 30), isNull);
    for (final month in [8, 9, 10]) {
      final date = gregorianDate(1446, month, 12)!;
      expect(hijriDate(date).month, month);
      final t = make().day(date);
      expect(
        t.last.time!.difference(t[4].time!).inMinutes,
        month == 9 ? 120 : 90,
      );
    }
  });
  test(
    'non-prayer reminders persist across midnight and have distinct IDs',
    () {
      final e = make(alarms: {for (final k in reminderPatterns.keys) k: true});
      final plan = e.plan(start);
      expect(plan.first['at'], greaterThan(start.millisecondsSinceEpoch));
      expect(plan.map((m) => m['id']).toSet().length, plan.length);
      expect(
        plan.map((m) => m['at']).toList(),
        orderedEquals(plan.map((m) => m['at']).toList()..sort()),
      );
      final third = e.lastThird(start)!;
      expect(
        e.plan(third.subtract(const Duration(seconds: 1)), days: 1).first['at'],
        third.millisecondsSinceEpoch,
      );
    },
  );
}
