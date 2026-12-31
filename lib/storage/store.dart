import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'firebase.dart';

typedef _Json = Map<String, dynamic>;

dynamic _freeze(dynamic value) {
  if (value is Map)
    return Map<String, dynamic>.unmodifiable({
      for (final e in value.entries) e.key as String: _freeze(e.value),
    });
  if (value is List) return List<dynamic>.unmodifiable(value.map(_freeze));
  if (value == null ||
      value is bool ||
      value is String ||
      value is num && value.isFinite)
    return value;
  throw const FormatException('Not JSON');
}

_Json _legacy(String raw) {
  if (raw.length > 8000000) return {};
  final input = jsonDecode(raw);
  if (input is! _Json) return {};
  final rows = input['Items'] ?? input['alarms'];
  if (rows is List) {
    final alarms = <String, dynamic>{};
    final result = <String, dynamic>{'alarms': alarms};
    if (['12', '24'].contains(input['cycle']))
      result['hourCycle'] = input['cycle'];
    for (final row in rows.whereType<_Json>()) {
      if (row['type'] == 'rules') {
        if (row['options'] is _Json) alarms.addAll(row['options']);
        for (final key in ['selected', 'sound', 'beforeSound']) {
          if (row[key] != null)
            alarms[key] = row[key] == 'windows' ? 'system' : row[key];
        }
        for (final key in ['method', 'hourCycle', 'hanafi']) {
          if (row[key] != null) result[key] = row[key];
        }
        final lat = row['lat'], lon = row['lon'], zone = row['zone'];
        if (lat is num &&
            lon is num &&
            zone is String &&
            row['city'] is String) {
          result['city'] = [
            row['city'],
            lat,
            lon,
            zone,
            row['method'] ?? 'UmmAlQura',
          ];
          if (row['custom'] == true && row['minutes'] is Map) {
            result['iqamaByLocation'] = {
              '${lat.toStringAsFixed(5)}/${lon.toStringAsFixed(5)}/$zone':
                  row['minutes'],
            };
          }
        }
      } else if (row['id'] is String && row['time'] is String) {
        alarms[row['id']] = row['time'];
      }
    }
    return rows.isNotEmpty && alarms.isNotEmpty ? result : {};
  }
  if (!input.keys.any(
    {
      'city',
      'alarms',
      'counter',
      'hourCycle',
      'readAt',
      'khatma',
      'marks',
      'custom',
      'favorites',
      'theme',
      'localRecordingPaths',
    }.contains,
  ))
    return {};
  return input;
}

class SakinahStore extends ChangeNotifier {
  SakinahStore.memory([_Json? initial])
    : _data = _freeze(initial ?? <String, dynamic>{});
  _Json _data;
  _Json get data => _data;
  bool _migrated = false, _closed = false, _dirty = false, _locked = false;
  bool get locked => _locked;
  bool get migratedLegacy => _migrated;
  String? warning;
  Directory? _dir;
  Map<String, int> _stamps = {};
  File _file(String suffix) => File('${_dir!.path}/profile.json$suffix');
  Future<void> _queue = Future.value();
  static Future<SakinahStore> open({Directory? directory}) async {
    final store = SakinahStore.memory();
    try {
      store._dir =
          directory ??
          Directory('${(await getApplicationSupportDirectory()).path}/sakinah');
      await store._dir!.create(recursive: true);
      for (final suffix in ['', '.tmp', '.bak']) {
        final file = store._file(suffix);
        if (!await file.exists()) continue;
        try {
          final json = jsonDecode(await file.readAsString()) as _Json;
          if (json['schema'] is int && json['schema'] > 1) {
            store._locked = true;
            store.warning =
                'هذه البيانات من إصدار أحدث. حدّث التطبيق قبل الحفظ.';
            return store;
          }
          if (json['schema'] != 1 || json['data'] is! _Json)
            throw const FormatException();
          store._stamps = Map<String, int>.from(json['stamps'] ?? {});
          store._data = _freeze(json['data']);
          store._migrated = json['legacy'] == true;
          if (suffix != '') {
            store.warning = 'استعدنا آخر نسخة سليمة من بياناتك.';
            store._dirty = true;
          }
          return store;
        } on FormatException {
          await file.rename(
            '${file.path}.${DateTime.now().microsecondsSinceEpoch}.invalid',
          );
        } on TypeError {
          await file.rename(
            '${file.path}.${DateTime.now().microsecondsSinceEpoch}.invalid',
          );
        }
        store.warning = 'تعذّرت قراءة ملف البيانات. احتفظنا بنسخة منه.';
      }
    } on FileSystemException {
      store._locked = true;
      store.warning = 'تعذّر فتح التخزين. التغييرات مؤقتة.';
    } on Exception {
      store._locked = true;
      store.warning = 'التخزين غير متاح. التغييرات مؤقتة.';
    }
    return store;
  }

  Future<void> migrateLegacy(String json) async {
    if (_migrated) return;
    final _Json initial;
    try {
      initial = _legacy(json);
    } on FormatException {
      return;
    }
    if (initial.isEmpty) return;
    _migrated = true;
    final diff = {
      for (final e in initial.entries)
        if (!_data.containsKey(e.key)) e.key: e.value,
    };
    await _change(diff);
  }

  void _notify() {
    if (!_closed) notifyListeners();
  }

  Future<void> patch(_Json delta) {
    final diff = <String, dynamic>{};
    for (final e in delta.entries) {
      if (!_data.containsKey(e.key) ||
          jsonEncode(_data[e.key]) != jsonEncode(e.value))
        diff[e.key] = e.value;
    }
    if (diff.isEmpty) return _queue;
    // Resetting to fewer pages is a new generation, even on the same day.
    if (diff['khatma'] is int &&
        _data['khatma'] is int &&
        diff['khatma'] < _data['khatma']) {
      diff['khatmaEpoch'] = DateTime.now().microsecondsSinceEpoch;
    }
    for (final key in diff.keys) {
      final group = syncGroup(key);
      if (group == null) continue;
      final now = DateTime.now().microsecondsSinceEpoch;
      final previous = _stamps[group] ?? 0;
      _stamps[group] = now > previous ? now : previous + 1;
      _defer();
    }
    return _change(diff);
  }

  Future<void> _change(_Json delta) {
    _data = Map<String, dynamic>.unmodifiable({
      ..._data,
      ...(_freeze(delta) as _Json),
    });
    _dirty = true;
    final save = flush();
    _notify();
    return save;
  }

  Future<void> flush() => _queue = _queue.then((_) async {
    if (!_dirty || _locked || _dir == null) return;
    _dirty = false;
    try {
      final encoded = jsonEncode({
        'schema': 1,
        'data': _data,
        'stamps': _stamps,
        'legacy': _migrated,
      });
      final temp = _file('.tmp'), file = _file('');
      await temp.writeAsString(encoded, flush: true);
      if (await file.exists()) await file.rename(_file('.bak').path);
      await temp.rename(file.path);
      if (warning == _saveError) {
        warning = null;
        _notify();
      }
    } on FileSystemException {
      _dirty = true;
      if (warning != _saveError) {
        warning = _saveError;
        _notify();
      }
    }
  });
  static const _saveError =
      'تعذّر حفظ التغييرات. تحقّق من مساحة التخزين ثم أعد المحاولة.';

  static const _portable = {
    'folders',
    'custom',
    'favorites',
    'marks',
    'counter',
    'goal',
    'phrase',
  };
  String exportJson() => jsonEncode({
    'version': 1,
    for (final key in _portable)
      if (_data[key] != null) key: _data[key],
  });
  Future<void> restore(String raw) async {
    if (raw.length > 4000000) throw const FormatException();
    final input = jsonDecode(raw);
    if (input is! _Json || input['version'] != 1) throw const FormatException();
    final diff = {
      for (final key in _portable)
        if (input.containsKey(key)) key: input[key],
    };
    bool str(dynamic v) => v is String && v.length <= 4000;
    bool id(dynamic v, String re) => str(v) && RegExp(re).hasMatch(v);
    bool array(dynamic v, bool Function(dynamic) check) =>
        v is List && v.every(check);
    if (diff.isEmpty) throw const FormatException();
    for (final e in diff.entries) {
      final v = e.value;
      final valid = switch (e.key) {
        'counter' || 'goal' => v is int && v >= (e.key == 'counter' ? 0 : 1),
        'phrase' => str(v),
        'favorites' ||
        'marks' => array(v, (x) => id(x, r'^(?:[a-zA-Z]+-[\d-]+|q:\d+:\d+)$')),
        'folders' => array(
          v,
          (f) =>
              f is _Json &&
              id(f['id'], r'^folder-\d+$') &&
              str(f['title']) &&
              str(f['kind'] ?? ''),
        ),
        'custom' => array(
          v,
          (f) =>
              f is _Json &&
              id(f['id'], r'^user-[\d-]+$') &&
              id(f['group'], r'^(mine|loved|folder-\d+)$') &&
              str(f['text']) &&
              str(f['source'] ?? '') &&
              f['n'] is int &&
              f['n'] > 0,
        ),
        _ => false,
      };
      if (!valid) throw const FormatException();
    }
    if (diff.containsKey('custom')) diff['counts'] = <String, int>{};
    await patch(diff);
  }

  SyncSession? _session;
  @visibleForTesting
  void setSession(SyncSession session) {
    _session = session;
  }

  Timer? _timer;
  bool get signedIn => _session != null;
  bool syncing = false;
  String? syncMessage;
  Future<void> login(
    String email,
    String password, {
    bool register = false,
  }) async {
    if (syncing || signedIn) return;
    syncing = true;
    _notify();
    try {
      final session = await FirebaseSession.login(
        email.trim(),
        password,
        register,
      );
      if (_closed) return;
      _session = session;
    } on Exception {
      syncMessage =
          'تعذّر تسجيل الدخول. تحقّق من الاتصال والبريد وكلمة المرور.';
      return;
    } finally {
      syncing = false;
      _notify();
    }
    await synchronize();
  }

  void logout() {
    _timer?.cancel();
    _session = null;
    syncMessage = null;
    _notify();
  }

  void _defer([int seconds = 2]) {
    if (!signedIn || _closed) return;
    _timer?.cancel();
    _timer = Timer(Duration(seconds: seconds), synchronize);
  }

  void resumeSync() {
    _defer(0);
  }

  Future<void> synchronize() async {
    final session = _session;
    if (session == null || _closed) return;
    if (syncing) {
      _defer();
      return;
    }
    syncing = true;
    _notify();
    _timer?.cancel();
    try {
      for (var i = 0; i < 3; i++) {
        final remote = await session.read();
        if (_session != session || _closed) return;
        final merged = mergeProfiles(
          syncSnapshot(_data, _stamps),
          remote.fields,
        );
        if (!mapEqualsEncoded(remote.fields, merged) &&
            !await session.write(merged, remote.version))
          continue;
        if (_session != session || _closed) return;
        final latest = mergeProfiles(syncSnapshot(_data, _stamps), merged);
        final diff = <String, dynamic>{};
        final oldStamps = Map.of(_stamps);
        for (final e in latest.entries) {
          final row = e.value;
          _stamps[e.key] = row['t'];
          for (final v in (row['data'] as _Json).entries) {
            if (jsonEncode(_data[v.key]) != jsonEncode(v.value))
              diff[v.key] = v.value;
          }
        }
        if (diff.isNotEmpty || !mapEquals(oldStamps, _stamps))
          await _change(diff);
        if (_session == session) syncMessage = 'تمت المزامنة';
        return;
      }
      throw const HttpException('Retry later');
    } on Exception {
      if (_session == session) {
        syncMessage =
            'تعذّرت المزامنة. تبقى بيانات الجهاز متاحة وسنحاول مجددًا.';
        _defer(45);
      }
    } finally {
      syncing = false;
      _notify();
      if (_timer?.isActive != true) _defer(300);
    }
  }

  @override
  void dispose() {
    _closed = true;
    _timer?.cancel();
    _session = null;
    super.dispose();
  }
}
