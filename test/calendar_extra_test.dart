import 'package:flutter_test/flutter_test.dart';
import 'package:sakinah/prayer/pages.dart';
import 'package:sakinah/prayer/prayer.dart';

PrayerEngine _engine({
  String cycle = '24',
  List<Object> city = const ['الجبيل', 26.99921, 49.67047, 'Asia/Riyadh'],
}) => PrayerEngine(PrayerSettings.fromJson({'city': city, 'hourCycle': cycle}));

void main() {
  test('Jubail midpoint uses next Fajr, not civil midnight', () {
    final e = _engine();
    final date = DateTime.utc(2026, 12, 16);
    // Legacy fixture: 16:50 Maghrib through 04:59 Fajr, 729 minutes.
    final midpoint = prayerNightMidpoint(e, date)!;
    expect(e.clock(midpoint), '22:54');
    expect(e.clock(e.lastThird(date)), '00:56');
    expect(midpoint.isBefore(e.lastThird(date)!), isTrue);
  });

  test('Night midpoint uses elapsed time across DST and excludes polar day', () {
    final e = _engine(
      city: ['نيويورك', 40.7, -74, 'America/New_York', 'NorthAmerica'],
    );
    final date = DateTime.utc(2026, 3, 7);
    final sunset = e.day(date)[4].time!;
    final dawn = e.day(DateTime.utc(2026, 3, 8)).first.time!;
    expect(e.offsetLabel(sunset), isNot(e.offsetLabel(dawn)));
    final half = prayerNightMidpoint(e, date)!;
    expect(half.difference(sunset), dawn.difference(half));
    final polar = _engine(city: ['ترومسو', 69.65, 18.96, 'Europe/Oslo']);
    expect(prayerNightMidpoint(polar, DateTime.utc(2026, 6, 21)), isNull);
  });

  test('Monthly calendar exports leap day, Friday and both clocks', () {
    final e = _engine();
    final date = DateTime.utc(2024, 2, 15);
    final lines = prayerCalendarCsv(e, date).trimRight().split('\r\n');
    expect(lines, hasLength(30));
    expect(lines.first, startsWith('\uFEFF"المدينة"'));
    expect(lines.last, contains('2024-02-29'));
    expect(lines[2], contains('بعد الخطبة'));
    expect(lines[15], contains('"${e.day(date)[3].clock}"'));
    expect(lines[15], contains('"${e.clock(prayerNightMidpoint(e, date))}"'));
    for (final row in lines) {
      expect(row.split('","'), hasLength(20));
    }
    final twelve = _engine(cycle: '12');
    expect(prayerCalendarCsv(twelve, date), contains('"${twelve.day(date)[3].clock}"'));
  });

  test('CSV escapes custom place and prevents spreadsheet formula injection', () {
    final e = _engine(city: ['=1+2,"test"\nline', 26.99, 49.67, 'Asia/Riyadh']);
    final row = prayerCalendarCsv(e, DateTime.utc(2026, 3)).split('\r\n')[1];
    expect(row, startsWith('''"\'=1+2,""test"" line"'''));
  });
}
