import '../palette.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';

typedef _Json = Map<String, dynamic>;

const _project = String.fromEnvironment('FIREBASE_PROJECT_ID');
const _key = String.fromEnvironment('FIREBASE_API_KEY');
const firebaseConfigured = _project != '' && _key != '';
const _groups = {
  'reading': ['readAt', 'readWord', 'last'],
  'completion': ['plan', 'khatma', 'khatmaDays', 'khatmaEpoch'],
  'theme': ['theme'],
  'size': ['size'],
  'hourCycle': ['hourCycle'],
  'optionFont': ['optionFont'],
  'tajwid': ['tajwid'],
  'remaining': ['remaining'],
  'advance': ['advance'],
  'vibrate': ['vibrate'],
  'hanafi': ['hanafi'],
  'method': ['method'],
  'readerSize': ['readerSize'],
  'quranSize': ['quranSize'],
  'wall': ['wall'],
};
String? syncGroup(String key) {
  for (final e in _groups.entries) {
    if (e.value.contains(key)) return e.key;
  }
  return null;
}

bool _range(dynamic n, int min, int max) => n is int && n >= min && n <= max;
bool _valid(String key, dynamic v) => switch (key) {
  'readAt' || 'khatmaDays' => _range(v, 1, 604),
  'readWord' => _range(v, 0, 200000),
  'quranSize' => _range(v, 17, 38),
  'wall' => ['night', 'morning'].contains(v),
  'last' => _range(v, 1, 114),
  'khatmaEpoch' => _range(v, 0, 9007199254740991),
  'khatma' => _range(v, 0, 604),
  'size' || 'readerSize' => v is num && v >= 8 && v <= 100,
  'theme' => Palette.valid(v),
  'optionFont' => [
    'readex',
    'kufi',
    'ui',
    'script',
    'brand',
    'amiri',
  ].contains(v),
  'method' => [
    'UmmAlQura',
    'MuslimWorldLeague',
    'Turkey',
    'Egyptian',
    'Dubai',
    'Kuwait',
    'Qatar',
    'Karachi',
    'NorthAmerica',
  ].contains(v),
  'hourCycle' => ['12', '24'].contains(v),
  'plan' =>
    v == null ||
        v is _Json &&
            v['start'] is String &&
            RegExp(r'^\d{4}-\d\d-\d\d$').hasMatch(v['start']) &&
            DateTime.tryParse(v['start']) != null &&
            _range(v['base'], 0, 604) &&
            _range(v['origin'] ?? 1, 1, 604) &&
            _range(v['sessions'] ?? 1, 1, 5) &&
            _range(v['juz'] ?? 1, 1, 30) &&
            ['days', 'pages'].contains(v['mode']) &&
            _range(v['value'], 1, 604) &&
            v.keys.every(
              {
                'start',
                'base',
                'mode',
                'value',
                'juz',
                'origin',
                'sessions',
              }.contains,
            ),
  _ => v is bool,
};

_Json syncSnapshot(_Json profile, Map<String, int> stamps) {
  final rows = <String, dynamic>{};
  for (final e in _groups.entries) {
    final values = {
      for (final k in e.value)
        if (profile.containsKey(k)) k: profile[k],
    };
    if (values.isEmpty || !values.entries.every((v) => _valid(v.key, v.value)))
      continue;
    rows[e.key] = {'t': stamps[e.key] ?? 0, 'data': values};
  }
  return rows;
}

bool mapEqualsEncoded(_Json a, _Json b) => jsonEncode(a) == jsonEncode(b);

_Json mergeProfiles(_Json local, _Json remote) {
  final result = {...local};
  for (final e in remote.entries) {
    final row = e.value;
    if (row is! _Json ||
        row['data'] is! _Json ||
        !_range(
          row['t'],
          0,
          DateTime.now().microsecondsSinceEpoch + 86400000000,
        )) {
      throw const FormatException();
    }
    final data = row['data'] as _Json;
    if (data.isEmpty ||
        !data.entries.every(
          (v) =>
              _groups[e.key]?.contains(v.key) == true && _valid(v.key, v.value),
        )) {
      throw const FormatException();
    }
    final ours = local[e.key];
    if (ours == null) {
      result[e.key] = row;
      continue;
    }
    final current = ours['data'] as _Json;
    final winner = ours['t'] > row['t'] ? ours : row;
    if (e.key == 'completion' &&
        current['plan'] != null &&
        current['khatmaEpoch'] == data['khatmaEpoch'] &&
        mapEqualsEncoded(current['plan'], data['plan'] ?? {})) {
      final a = current['khatma'] ?? 0, b = data['khatma'] ?? 0;
      result[e.key] = {
        't': winner['t'],
        'data': <String, dynamic>{...winner['data'], 'khatma': a > b ? a : b},
      };
    } else {
      result[e.key] = winner;
    }
  }
  return result;
}

abstract interface class SyncSession {
  Future<({String? version, _Json fields})> read();
  Future<bool> write(_Json rows, String? version);
}

class FirebaseSession implements SyncSession {
  FirebaseSession._(this._uid, this._token, this._refresh)
    : _expires = DateTime.now().add(const Duration(minutes: 50));
  final String _uid;
  String _token, _refresh;
  DateTime _expires;

  static Future<FirebaseSession> login(
    String email,
    String password,
    bool register,
  ) async {
    if (!firebaseConfigured || !RegExp(r'^[a-z0-9-]+$').hasMatch(_project))
      throw const FormatException();
    final response = await _request(
      'POST',
      Uri.https(
        'identitytoolkit.googleapis.com',
        '/v1/accounts:${register ? "signUp" : "signInWithPassword"}',
        {'key': _key},
      ),
      body: jsonEncode({
        'email': email,
        'password': password,
        'returnSecureToken': true,
      }),
    );
    final data = response.data;
    if (data['localId'] is! String ||
        data['idToken'] is! String ||
        data['refreshToken'] is! String ||
        !RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(data['localId']))
      throw const FormatException();
    return FirebaseSession._(
      data['localId'],
      data['idToken'],
      data['refreshToken'],
    );
  }

  String get _path =>
      '/v1/projects/$_project/databases/(default)/documents/sakinah/$_uid';
  Future<({String? version, _Json fields})> read() async {
    if (DateTime.now().isAfter(_expires)) {
      final renewed = (await _request(
        'POST',
        Uri.https('securetoken.googleapis.com', '/v1/token', {'key': _key}),
        body: Uri(
          queryParameters: {
            'grant_type': 'refresh_token',
            'refresh_token': _refresh,
          },
        ).query,
        form: true,
      )).data;
      if (renewed['id_token'] is! String ||
          renewed['refresh_token'] is! String ||
          renewed['user_id'] != _uid)
        throw const FormatException();
      _token = renewed['id_token'];
      _refresh = renewed['refresh_token'];
      _expires = DateTime.now().add(const Duration(minutes: 50));
    }
    final res = await _request(
      'GET',
      Uri.https('firestore.googleapis.com', _path),
      token: _token,
      allowed: {404},
    );
    if (res.status == 404) return (version: null, fields: <String, dynamic>{});
    final body = res.data;
    final fields = body['fields'];
    if (fields is! _Json ||
        fields['payload'] is! _Json ||
        fields['payload']['stringValue'] is! String ||
        body['updateTime'] is! String)
      throw const FormatException();
    final decoded = jsonDecode(fields['payload']['stringValue']);
    if (decoded is! _Json ||
        decoded['schema'] != 1 ||
        decoded['rows'] is! _Json)
      throw const FormatException();
    return (
      version: body['updateTime'] as String,
      fields: decoded['rows'] as _Json,
    );
  }

  Future<bool> write(_Json rows, String? version) async {
    final precondition = version == null
        ? {'currentDocument.exists': 'false'}
        : {'currentDocument.updateTime': version};
    final payload = jsonEncode({'schema': 1, 'rows': rows});
    final res = await _request(
      'PATCH',
      Uri.https('firestore.googleapis.com', _path, precondition),
      token: _token,
      body: jsonEncode({
        'fields': {
          'payload': {'stringValue': payload},
        },
      }),
      allowed: {409, 412, 400},
    );
    return res.status == 200;
  }

  static Future<({int status, _Json data})> _request(
    String method,
    Uri uri, {
    String? body,
    String? token,
    bool form = false,
    Set<int> allowed = const {},
  }) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    const wait = Duration(seconds: 15);
    try {
      final request = await client.openUrl(method, uri).timeout(wait);
      request.followRedirects = false;
      if (token != null)
        request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      if (body != null) {
        request.headers.contentType = form
            ? ContentType('application', 'x-www-form-urlencoded')
            : ContentType.json;
        request.add(utf8.encode(body));
      }
      final response = await request.close().timeout(wait);
      if (allowed.contains(response.statusCode))
        return (status: response.statusCode, data: <String, dynamic>{});
      if (response.statusCode != 200)
        throw HttpException('HTTP ${response.statusCode}');
      final encoded = await response
          .transform(utf8.decoder)
          .join()
          .timeout(wait);
      if (encoded.length > 150000) throw const FormatException();
      final decoded = jsonDecode(encoded);
      if (decoded is! _Json) throw const FormatException();
      return (status: response.statusCode, data: decoded);
    } finally {
      client.close(force: true);
    }
  }
}
