part of 'prayer.dart';

const prayerNames = {
  'fajr': 'الفجر',
  'sunrise': 'الشروق',
  'dhuhr': 'الظهر',
  'asr': 'العصر',
  'maghrib': 'المغرب',
  'isha': 'العشاء',
};

const prayerMethods = {
  'UmmAlQura': 'أم القرى',
  'MuslimWorldLeague': 'رابطة العالم الإسلامي',
  'Turkey': 'رئاسة الشؤون الدينية التركية',
  'Egyptian': 'الهيئة المصرية للمساحة',
  'Dubai': 'دبي',
  'Kuwait': 'الكويت',
  'Qatar': 'قطر',
  'Karachi': 'كراتشي',
  'NorthAmerica': 'أمريكا الشمالية',
};

const prayerKeys = ['fajr', 'dhuhr', 'asr', 'maghrib', 'isha'];
const defaultMinutes = {
  'fajr': 25,
  'dhuhr': 20,
  'asr': 20,
  'maghrib': 10,
  'isha': 20,
};

const dailyOptions = {
  'wird': ['ورد القرآن اليومي', '19:00'],
  'morning': ['أذكار الصباح', '06:30'],
  'evening': ['أذكار المساء', '17:00'],
  'sleep': ['أذكار النوم', '22:00'],
  'loved': ['أذكار الأحبة', '20:00'],
};

const reminderPatterns = {
  'adhan': 'أوقات الصلوات الخمس',
  'iqama': 'وقت الإقامة حسب إعداداتك',
  'beforePrayer': 'التذكير قبل الصلاة',
  'kahf': 'قراءة سورة الكهف يوم الجمعة',
  'duha': 'صلاة الضحى',
  'night': 'الثلث الأخير من الليل',
  'jumua': 'سنن الجمعة',
  'white': 'صيام الأيام البيض',
  'dawn': 'تنبيه قبل الفجر بعشرين دقيقة',
  'varied': 'أذكار منوعة',
};

final _integer = RegExp(r'^\d+$');
final _wallClock = RegExp(r'^(?:[01]\d|2[0-3]):[0-5]\d$');

int? _boundedInt(Object? value, int limit) {
  if (value is num && value >= 1 && value <= limit && value == value.toInt()) {
    return value.toInt();
  }
  if (value is String) {
    final text = _digits(value.trim());
    final parsed = _integer.hasMatch(text) ? int.tryParse(text) : null;
    if (parsed != null && parsed >= 1 && parsed <= limit) return parsed;
  }
  return null;
}

int? parseIqama(String value) => _boundedInt(value, 90);

/// Invalid and legacy lead values fall back to one minute on every platform.
int prayerLead(Object? value) => _boundedInt(value, 15) ?? 1;

String leadText(int n) => switch (n) {
  1 => 'دقيقة',
  2 => 'دقيقتان',
  _ => '$n ${n <= 10 ? "دقائق" : "دقيقة"}',
};

Map<String, dynamic> _readAlarms(Object? raw) {
  if (raw is! Map || raw.isEmpty) return const {};
  final legacy = raw['windows'];
  Object? option(String key) =>
      raw[key] ?? (legacy is Map ? legacy[key] : null);
  final selected = option('selected');
  final sound = option('sound');
  return Map.unmodifiable({
    for (final id in reminderPatterns.keys)
      if (raw[id] == true) id: true,
    for (final id in raw.keys.whereType<String>())
      if ((dailyOptions.containsKey(id) || id.startsWith('folder-')) &&
          raw[id] is String &&
          _wallClock.hasMatch(raw[id] as String))
        id: raw[id],
    if (raw.containsKey('lead') || raw['beforePrayer'] == true)
      'lead': prayerLead(raw['lead']),
    if (selected is List)
      'selected': List<String>.unmodifiable(
        prayerKeys.where(selected.contains),
      ),
    if (sound != null)
      'sound': const ['voice', 'adhan', 'silent'].contains(sound)
          ? sound
          : 'system',
    if (option('beforeSound') != null)
      'beforeSound': option('beforeSound') == 'silent' ? 'silent' : 'system',
  });
}

/// Snapshot of only the prayer fields in a local سَكِينة profile.
class PrayerSettings {
  PrayerSettings._({
    required this.city,
    required this.method,
    required this.hanafi,
    required this.hourCycle,
    required this.iqamaByLocation,
    required this.methodByLocation,
    required this.alarms,
  });

  factory PrayerSettings.fromJson(Map<String, dynamic> flat) {
    PrayerPlace city;
    try {
      city = PrayerPlace.fromJson(flat['city']);
    } on FormatException {
      city = PrayerPlace(name: 'مكة المكرمة', lat: 21.422, lon: 39.826);
    }
    final locations = <String, Map<String, int>>{};
    final raw = flat['iqamaByLocation'];
    if (raw is Map) {
      for (final key in raw.keys.whereType<String>()) {
        final value = raw[key];
        if (value is! Map) continue;
        final saved = <String, int>{};
        for (final id in prayerKeys) {
          final n = _boundedInt(value[id], 90);
          if (n != null) saved[id] = n;
        }
        if (saved.isNotEmpty) locations[key] = Map.unmodifiable(saved);
      }
    }
    final methods = <String, String>{};
    final stored = flat['methodByLocation'];
    if (stored is Map) {
      for (final key in stored.keys.whereType<String>()) {
        if (prayerMethods.containsKey(stored[key]))
          methods[key] = stored[key] as String;
      }
    }
    final method = prayerMethods.containsKey(flat['method'])
        ? flat['method'] as String
        : methods[city.key] ?? city.method;
    if (method != city.method) {
      methods[city.key] = method;
    } else {
      methods.remove(city.key);
    }
    return PrayerSettings._(
      city: city,
      method: method,
      hanafi: flat['hanafi'] == true,
      hourCycle: flat['hourCycle']?.toString() == '12' ? '12' : '24',
      iqamaByLocation: Map.unmodifiable(locations),
      methodByLocation: Map.unmodifiable(methods),
      alarms: _readAlarms(flat['alarms']),
    );
  }

  final PrayerPlace city;
  final String method;
  final bool hanafi;
  final String hourCycle;
  final Map<String, Map<String, int>> iqamaByLocation;
  final Map<String, String> methodByLocation;
  final Map<String, dynamic> alarms;

  late final Map<String, int> minutes = Map.unmodifiable({
    ...defaultMinutes,
    ...?iqamaByLocation[city.key],
  });
  bool get custom => iqamaByLocation.containsKey(city.key);

  List<String> get selected =>
      alarms['selected'] as List<String>? ?? prayerKeys;
  int get lead => prayerLead(alarms['lead']);
  String get sound => alarms['sound'] as String? ?? 'system';
  String get beforeSound => alarms['beforeSound'] as String? ?? 'system';

  Map<String, dynamic> toJson() => {
    'city': city.toJson(),
    'method': method,
    'hanafi': hanafi,
    'hourCycle': hourCycle,
    'iqamaByLocation': iqamaByLocation,
    'methodByLocation': methodByLocation,
    'alarms': alarms,
  };

  PrayerSettings withCity(PrayerPlace place) => PrayerSettings.fromJson({
    ...toJson(),
    'city': place.toJson(),
    'method': methodByLocation[place.key] ?? place.method,
  });

  /// Pass null to restore the defaults at this location only.
  PrayerSettings withMinutes(Map<String, int>? values) {
    final byPlace = {...iqamaByLocation};
    if (values == null) {
      byPlace.remove(city.key);
    } else {
      if (values.keys.any((key) => !prayerKeys.contains(key)) ||
          values.values.any((n) => n < 1 || n > 90)) {
        throw ArgumentError.value(
          values,
          'values',
          'Use one to ninety minutes per prayer',
        );
      }
      byPlace[city.key] = {...minutes, ...values};
    }
    return PrayerSettings.fromJson({...toJson(), 'iqamaByLocation': byPlace});
  }

  /// Recur in the device's wall time even when the chosen city is abroad.
  List<Map<String, dynamic>> dailyRules() => [
    for (final id in alarms.keys)
      if (dailyOptions.containsKey(id) || id.startsWith('folder-'))
        {
          'id': id,
          'title': dailyOptions[id]?.first ?? 'أذكاري',
          'time': alarms[id],
        },
  ];

  /// Native receivers can re-evaluate this recurrence after reboot or travel.
  List<Map<String, dynamic>> androidRules({bool includeLocation = false}) => [
    ...dailyRules(),
    if (includeLocation || reminderPatterns.keys.any((k) => alarms[k] == true))
      {
        'type': 'rules',
        'city': city.name,
        'lat': city.lat,
        'lon': city.lon,
        'zone': city.zone,
        'method': method,
        'hanafi': hanafi,
        'hourCycle': hourCycle,
        'minutes': minutes,
        'custom': custom,
        'options': {
          for (final id in reminderPatterns.keys)
            if (alarms[id] == true) id: true,
          'lead': lead,
          'selected': selected,
          'sound': sound,
          'beforeSound': beforeSound,
        },
      },
  ];
}
