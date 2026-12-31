part of 'prayer.dart';

List<Map<String, dynamic>> _plan(PrayerEngine engine, DateTime now, int days) {
  final settings = engine.settings, alarms = settings.alarms;
  final base = _civil(engine.local(now));
  final items = <Map<String, dynamic>>[];
  if (days < 1 || !reminderPatterns.keys.any((id) => alarms[id] == true))
    return items;
  void add(
    String id,
    String title,
    DateTime? at, {
    String kind = 'other',
    PrayerTime? p,
    String sound = 'system',
  }) {
    if (at == null || !at.isAfter(now)) return;
    items.add({
      'at': at.millisecondsSinceEpoch,
      'id': '$id-${at.millisecondsSinceEpoch}',
      'title': title,
      'kind': kind,
      'prayer': p?.key ?? '',
      'sound': sound,
      'clock': p?.clock ?? engine.clock(at),
    });
  }

  // Include the prior night's events (the last third is usually after midnight).
  for (int i = -1; i < days; i++) {
    final d = _civil(base, i), times = engine.day(d);
    final sunrise = times[1].time, fajr = times.first.time;
    for (final p in times) {
      if (!settings.selected.contains(p.key)) continue;
      if (alarms['adhan'] == true)
        add(
          p.key,
          'حان الآن وقت صلاة ${p.name}',
          p.time,
          kind: 'prayer',
          p: p,
          sound: settings.sound,
        );
      if (alarms['beforePrayer'] == true)
        add(
          'early-${p.key}',
          'باقي ${leadText(settings.lead)} على صلاة ${p.name}',
          p.time?.subtract(Duration(minutes: settings.lead)),
          kind: 'lead',
          p: p,
          sound: settings.beforeSound,
        );
      if (alarms['iqama'] == true)
        add(
          'iqama-${p.key}',
          'وقت إقامة ${p.name} ${settings.custom ? "حسب إعداداتك" : "التقديري"}',
          p.iqamaTime,
          kind: 'iqama',
          p: p,
        );
    }
    void other(String key, DateTime? at) {
      if (alarms[key] == true) add(key, reminderPatterns[key]!, at);
    }

    if (d.weekday == DateTime.friday) {
      other('kahf', sunrise?.add(const Duration(hours: 3)));
      other('jumua', sunrise?.add(const Duration(hours: 2)));
    }
    other('dawn', fajr?.subtract(const Duration(minutes: 20)));
    other('duha', sunrise?.add(const Duration(minutes: 30)));
    if (alarms['night'] == true) other('night', engine.lastThird(d));
    final h = _maybeHijri(d);
    if (h != null &&
        h.day >= 13 &&
        h.day <= 15 &&
        h.month != 9 &&
        !(h.month == 12 && h.day == 13)) {
      other('white', fajr?.subtract(const Duration(hours: 1)));
    }
    if (alarms['varied'] == true) {
      for (final e in ['سبحان الله', 'الحمد لله', 'الله أكبر'].indexed) {
        add('varied', e.$2, sunrise?.add(Duration(hours: e.$1 * 4 + 2)));
      }
    }
  }
  items.sort(_byInstant);
  return items;
}

int _byInstant(Map<String, dynamic> a, Map<String, dynamic> b) {
  final t = (a['at'] as int).compareTo(b['at'] as int);
  return t == 0 ? (a['title'] as String).compareTo(b['title'] as String) : t;
}

Map<String, dynamic> _widget(PrayerEngine engine, DateTime now, int days) {
  final d = _civil(engine.local(now)), s = engine.settings;
  final events = <Map<String, dynamic>>[];
  for (int i = -1; i < days; i++) {
    for (final p in engine.day(_civil(d, i))) {
      if (p.key == 'sunrise') continue;
      for (final iq in [false, true]) {
        final at = iq ? p.iqamaTime : p.time;
        if (at == null || !at.isAfter(now)) continue;
        events.add({
          'at': at.millisecondsSinceEpoch,
          'prayer': p.key,
          'name': p.name,
          'clock': engine.clock(at),
          'kind': iq ? 'iqama' : 'prayer',
          'title': iq ? 'إقامة ${p.name}' : 'صلاة ${p.name}',
          'adhan': p.clock,
          'iqama': p.iqama,
          'prayerAt': p.time!.millisecondsSinceEpoch,
          'iqamaAt': p.iqamaTime?.millisecondsSinceEpoch ?? 0,
        });
      }
    }
  }
  events.sort(_byInstant);
  final t = engine.timeline(now);
  return {
    'city': s.city.name,
    'zone': s.city.zone,
    'hourCycle': s.hourCycle,
    'locationClock': engine.clock(now),
    'offsetMinutes': engine.local(now).timeZoneOffset.inMinutes,
    'date': _dateKey(d),
    'hijri': _maybeHijri(d)?.text ?? '',
    ...events.firstOrNull ??
        {
          'at': 0,
          'prayer': '',
          'name': '',
          'clock': '—',
          'kind': '',
          'title': '',
        },
    'waiting': t.waiting,
    'count': t.count,
    'updatedAt': now.millisecondsSinceEpoch,
    'events': events,
  };
}
