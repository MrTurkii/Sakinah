part of 'prayer.dart';

/// Parse a decimal coordinate. Validate latitude/longitude limits separately.
double? parseCoordinate(String value) {
  final text = _digits(value).trim().replaceAll(RegExp('[٫،,]'), '.');
  if (!RegExp(r'^[+-]?(?:\d+\.?\d*|\.\d+)$').hasMatch(text)) return null;
  final result = double.tryParse(text);
  return result != null && result.isFinite ? result : null;
}

bool _validPoint(double lat, double lon) => lat.abs() <= 90 && lon.abs() <= 180;

class PrayerPlace {
  factory PrayerPlace({
    required String name,
    required double lat,
    required double lon,
    String zone = 'Asia/Riyadh',
    String method = 'UmmAlQura',
    bool gps = false,
  }) {
    if (!_validPoint(lat, lon)) {
      throw const FormatException('Invalid latitude or longitude');
    }
    if (!prayerMethods.containsKey(method)) {
      throw const FormatException('Unknown calculation method');
    }
    try {
      _zone(zone);
    } on tz.LocationNotFoundException {
      throw FormatException('Unknown IANA zone: $zone');
    }
    final label = name.trim();
    return PrayerPlace._(
      short: label.isEmpty ? 'موقع مخصّص' : label,
      lat: lat,
      lon: lon,
      zone: zone,
      method: method,
      source: gps ? 'gps' : 'custom',
    );
  }

  factory PrayerPlace.fromJson(Object? data) {
    if (data is! List ||
        data.length < 4 ||
        data[0] is! String ||
        data[1] is! num ||
        data[2] is! num ||
        data[3] is! String) {
      throw const FormatException('Invalid place record');
    }
    final method = data.length > 4 ? data[4] : null;
    return PrayerPlace(
      name: data[0] as String,
      lat: (data[1] as num).toDouble(),
      lon: (data[2] as num).toDouble(),
      zone: data[3] as String,
      method: prayerMethods.containsKey(method)
          ? method as String
          : 'UmmAlQura',
      gps: data.length > 5 && data[5] == 'gps',
    );
  }

  const PrayerPlace._({
    required this.short,
    required this.lat,
    required this.lon,
    required this.zone,
    required this.method,
    required this.source,
    this.region = 0,
    this.regionName = '',
    this.parent = '',
    this.near = '',
  });

  final String short;
  final double lat;
  final double lon;
  final String zone;
  final String method;
  final String source;
  final int region;
  final String regionName;
  final String parent;
  final String near;

  String get name => parent.isEmpty ? short : '$short، $parent';
  bool get gps => source == 'gps';
  String get detail =>
      [parent, regionName, near].where((s) => s.isNotEmpty).join(' · ');

  // Keep the exact profile key used by the previous web and mobile versions.
  String get key => '${lat.toStringAsFixed(5)}/${lon.toStringAsFixed(5)}/$zone';

  List<dynamic> toJson() => [name, lat, lon, zone, method, if (gps) 'gps'];
}

final _marks = RegExp(
  '[\u0300-\u036f\u0640\u064b-\u065f\u0670\u06d6-\u06ed\u200c-\u200f]',
);
final _boundary = RegExp('[^a-z0-9ء-ي]+');
final _alef = RegExp('[أإآٱ]');
final _latin = RegExp('[āáàâäīíïūúüḍḥṣṭẓ]');
const _plain = {
  'ā': 'a',
  'á': 'a',
  'à': 'a',
  'â': 'a',
  'ä': 'a',
  'ī': 'i',
  'í': 'i',
  'ï': 'i',
  'ū': 'u',
  'ú': 'u',
  'ü': 'u',
  'ḍ': 'd',
  'ḥ': 'h',
  'ṣ': 's',
  'ṭ': 't',
  'ẓ': 'z',
};

String _normalize(String value) => _digits(value.toLowerCase())
    .replaceAll(_marks, '')
    .replaceAll(_alef, 'ا')
    .replaceAll('ى', 'ي')
    .replaceAll('ؤ', 'و')
    .replaceAll('ئ', 'ي')
    .replaceAll('ة', 'ه')
    .replaceAllMapped(_latin, (m) => _plain[m[0]]!)
    .replaceAll(_boundary, ' ')
    .trim();

class _PlaceIndex {
  _PlaceIndex(this.place, this.aliases, String english)
    : title = _normalize(place.short),
      detail = _normalize('${place.detail} $english $aliases');

  final PrayerPlace place;
  final String title;
  final String detail;
  final String aliases;
  late final String simple = title.startsWith('حي ')
      ? title.substring(3)
      : title;
  late final String flatTitle = title.replaceAll(' ', '');
  late final String flat = flatTitle + detail.replaceAll(' ', '');

  int? grade(String query, String compact, List<String> terms) {
    if (!terms.every((t) => title.contains(t) || detail.contains(t)) &&
        !flat.contains(compact))
      return null;
    if (title == query || simple == query) return 0;
    if (flatTitle == compact ||
        (place.parent.isEmpty && aliases.split(' ').contains(query)))
      return 1;
    if (title.startsWith(query) || simple.startsWith(query)) return 2;
    if (title.contains(query)) return 3;
    return title.contains(terms.first) ? 4 : 5;
  }
}

class PlaceDirectory {
  PlaceDirectory._(this.regions, this._index);

  factory PlaceDirectory.fromJson(Map<String, dynamic> data) {
    if (data['version'] != 1) {
      throw const FormatException('Unsupported place directory');
    }
    final regions = List<String>.unmodifiable(data['regions'] as List);
    final aliases = (data['aliases'] as Map).cast<String, String>();
    final rows = (data['rows'] as List).cast<List>();
    // Districts inherit transliterated city names as well as Arabic names.
    final english = <String, String>{};
    final index = <_PlaceIndex>[];
    final checkedZones = <String>{};
    for (final row in rows) {
      final region = row[0] as int;
      final name = row[1] as String, parent = row[2] as String;
      final city = parent.isEmpty ? name : parent;
      final lat = (row[3] as num).toDouble(), lon = (row[4] as num).toDouble();
      final zone = row.length > 8 ? row[8] as String : 'Asia/Riyadh';
      final method = row.length > 9 ? row[9] as String : 'UmmAlQura';
      if (!_validPoint(lat, lon) ||
          !prayerMethods.containsKey(method) ||
          region < 0 ||
          region > regions.length) {
        throw const FormatException('Invalid directory entry');
      }
      if (checkedZones.add(zone)) _zone(zone);
      final place = PrayerPlace._(
        short: name,
        parent: parent,
        lat: lat,
        lon: lon,
        zone: zone,
        method: method,
        source: row[6] as String,
        region: region,
        regionName: region == 0 ? 'خارج المملكة' : regions[region - 1],
        near: row.length > 7 ? row[7] as String : '',
      );
      if (parent.isEmpty && row[5] != '') {
        english.putIfAbsent('$region/$city', () => row[5] as String);
      }
      final en = parent.isEmpty
          ? row[5] as String
          : english['$region/$city'] ?? '';
      index.add(_PlaceIndex(place, aliases[city] ?? '', en));
    }
    return PlaceDirectory._(regions, index);
  }

  final List<String> regions;
  final List<_PlaceIndex> _index;
  late final List<PrayerPlace> places = List.unmodifiable(
    _index.map((e) => e.place),
  );

  /// Results retain the old directory order within each relevance tier.
  List<PrayerPlace> search(String query, {int? region}) {
    final q = _normalize(query);
    if (q.isEmpty) {
      if (region == null) return places;
      return places.where((place) => place.region == region).toList();
    }
    final terms = q.split(' '), flat = terms.join();
    final groups = List.generate(6, (_) => <PrayerPlace>[]);
    for (final entry in _index) {
      if (region != null && entry.place.region != region) continue;
      final grade = entry.grade(q, flat, terms);
      if (grade != null) groups[grade].add(entry.place);
    }
    return [for (final group in groups) ...group];
  }

  /// Preserve the measured fix. Use a nearby Saudi place for labeling only.
  PrayerPlace gps(
    double lat,
    double lon, {
    required String deviceZone,
    String method = 'UmmAlQura',
  }) {
    if (!_validPoint(lat, lon)) throw const FormatException('Invalid GPS fix');
    double nearest = 12;
    PrayerPlace? match;
    // At this range a local tangent plane is accurate to far below 1%.
    final scale = 111.32 * math.cos(lat * math.pi / 180);
    for (final place in places) {
      if (place.region == 0 || (place.lat - lat).abs() > 0.12) continue;
      final dx = (place.lon - lon) * scale, dy = (place.lat - lat) * 111.2;
      final km = math.sqrt(dx * dx + dy * dy);
      if (km < nearest) {
        match = place;
        nearest = km;
      }
    }
    return PrayerPlace(
      name: nearest < 3 ? match!.name : 'موقعي الحالي',
      lat: lat,
      lon: lon,
      zone: match == null ? deviceZone : 'Asia/Riyadh',
      method: match == null ? method : 'UmmAlQura',
      gps: true,
    );
  }
}
