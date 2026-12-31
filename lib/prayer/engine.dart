part of 'prayer.dart';

class PrayerTime {
  const PrayerTime._(
    this.key,
    this.time,
    this.iqamaTime,
    this.clock,
    this.iqama,
    this.friday,
  );
  final String key, clock, iqama;
  String get name => prayerNames[key]!;
  final DateTime? time, iqamaTime;
  final bool friday;
}

class PrayerTimeline {
  const PrayerTimeline._(
    this.day,
    this.last,
    this.next,
    this.waiting,
    this.tomorrow,
    this.remaining,
  );
  final DateTime day;
  final PrayerTime? last, next;
  final bool waiting, tomorrow;
  final Duration remaining;
  PrayerTime? get current => waiting ? last : next;
  DateTime? get target => waiting ? last?.iqamaTime : next?.time;
  String get count {
    if (target == null) return '—';
    final s = (remaining.inMicroseconds + 999999) ~/ 1000000;
    final m = s ~/ 60 % 60;
    return '${s >= 3600 ? "${s ~/ 3600}:${_two(m)}" : m}:${_two(s % 60)}';
  }
}

class PrayerEngine {
  PrayerEngine(this.settings);
  final PrayerSettings settings;
  late final _location = _zone(settings.city.zone);
  late final _coords = adhan.Coordinates(settings.city.lat, settings.city.lon);
  late final double qibla = adhan.Qibla.qibla(_coords);
  final _cache = <DateTime, List<PrayerTime>>{};
  DateTime local(DateTime instant) => tz.TZDateTime.from(instant, _location);
  String clock(DateTime? instant, {bool seconds = false}) {
    if (instant == null) return '—';
    final d = local(instant);
    final h = d.hour;
    final min = '${_two(d.minute)}${seconds ? ":${_two(d.second)}" : ""}';
    return settings.hourCycle == '12'
        ? '${h % 12 == 0 ? 12 : h % 12}:$min ${h < 12 ? "ص" : "م"}'
        : '${_two(h)}:$min';
  }

  String offsetLabel(DateTime instant) {
    final n = local(instant).timeZoneOffset.inMinutes;
    return 'UTC${n < 0 ? "-" : "+"}${_two(n.abs() ~/ 60)}:${_two(n.abs() % 60)}';
  }

  adhan.CalculationParameters _parameters(DateTime d) {
    final p = switch (settings.method) {
      'Turkey' => adhan.CalculationMethodParameters.turkiye(),
      'Egyptian' => adhan.CalculationMethodParameters.egyptian(),
      'Dubai' => adhan.CalculationMethodParameters.dubai(),
      'Kuwait' => adhan.CalculationMethodParameters.kuwait(),
      'Qatar' => adhan.CalculationMethodParameters.qatar(),
      'Karachi' => adhan.CalculationMethodParameters.karachi(),
      'NorthAmerica' => adhan.CalculationMethodParameters.northAmerica(),
      'MuslimWorldLeague' =>
        adhan.CalculationMethodParameters.muslimWorldLeague(),
      _ => adhan.CalculationMethodParameters.ummAlQura(),
    };
    if (settings.method == 'UmmAlQura' && _maybeHijri(d)?.month == 9)
      p.ishaInterval = 120;
    if (settings.hanafi) p.madhab = adhan.Madhab.hanafi;
    return p;
  }

  List<PrayerTime> day(DateTime civilDate) {
    final date = _civil(civilDate);
    if (_cache.length >= 96 && !_cache.containsKey(date))
      _cache.remove(_cache.keys.first);
    return _cache.putIfAbsent(date, () => _calculate(date));
  }

  List<PrayerTime> _calculate(DateTime d) {
    // At the international date line, UTC solar noon can be on the day
    // before/after the requested civil day. Anchor using local transit.
    adhan.PrayerTimes calculate(DateTime date) => adhan.PrayerTimes(
      date: date,
      coordinates: _coords,
      calculationParameters: _parameters(d),
    );
    DateTime anchor = d;
    var p = calculate(d);
    final shift = d.difference(_civil(local(p.dhuhr))).inDays;
    if (shift != 0) {
      anchor = _civil(d, shift);
      p = calculate(anchor);
    }
    final available =
        _civil(local(p.dhuhr)) == d &&
        (_coords.latitude.abs() < 65 ||
            SolarTime(anchor, _coords).hasSunriseAndSunset);
    final raw = [
      p.fajr,
      p.sunrise,
      p.dhuhr,
      p.asr,
      p.maghrib,
      p.isha,
      p.fajrAfter,
    ];
    final keys = prayerNames.keys.toList();
    return List.unmodifiable(
      List.generate(keys.length, (i) {
        final key = keys[i];
        final friday = key == 'dhuhr' && d.weekday == DateTime.friday;
        final t = available && raw[i].difference(p.dhuhr).inHours.abs() <= 18
            ? raw[i].toUtc()
            : null;
        DateTime? iq;
        if (t != null && key != 'sunrise' && !friday) {
          final candidate = t.add(Duration(minutes: settings.minutes[key]!));
          if (candidate.isBefore(raw[i + 1])) iq = candidate;
        }
        return PrayerTime._(
          key,
          t,
          iq,
          clock(t),
          friday ? 'بعد الخطبة' : clock(iq),
          friday,
        );
      }),
    );
  }

  PrayerTimeline timeline(DateTime now) {
    final d = _civil(local(now));
    final all = [
      for (int i = -1; i <= 1; i++)
        for (final p in day(_civil(d, i)))
          if (p.key != 'sunrise' && p.time != null) p,
    ]..sort((a, b) => a.time!.compareTo(b.time!));
    PrayerTime? last, next;
    for (final p in all) {
      if (p.time!.isAfter(now)) {
        next = p;
        break;
      }
      last = p;
    }
    final iq = last?.iqamaTime;
    final waiting =
        iq != null &&
        iq.isAfter(now) &&
        (next == null || iq.isBefore(next.time!));
    final target = waiting ? iq : next?.time;
    return PrayerTimeline._(
      d,
      last,
      next,
      waiting,
      target != null && _civil(local(target)).isAfter(d),
      target?.difference(now) ?? Duration.zero,
    );
  }

  DateTime? lastThird(DateTime civilDate) {
    final sunset = day(civilDate)[4].time;
    final dawn = day(_civil(civilDate, 1)).first.time;
    if (sunset == null || dawn == null || !dawn.isAfter(sunset)) return null;
    return sunset.add(dawn.difference(sunset) * 2 ~/ 3);
  }

  List<Map<String, dynamic>> plan(DateTime now, {int days = 40}) =>
      _plan(this, now, days);
  Map<String, dynamic> widgetData(DateTime now, {int days = 3}) =>
      _widget(this, now, days);
}
