import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:sakinah/prayer/prayer.dart';

/// Only the notification rules cross the helper boundary, not the user profile.
class WindowsHost {
  // Windows-only options never enter Android or Apple rule serialization.
  // Missing fields inherit the global value. A zero lead disables pre-alerts.
  static Map<String, Map<String, dynamic>> prayerAlerts(Object? raw) {
    final normalized = <String, Map<String, dynamic>>{};
    if (raw is! Map) return normalized;
    for (final key in prayerKeys) {
      final record = raw[key];
      if (record is! Map) continue;
      final lead = record['lead'];
      final sound = record['sound'];
      final beforeSound = record['beforeSound'];
      final values = <String, dynamic>{
        if (lead is int && lead >= 0 && lead <= 15) 'lead': lead,
        if (const ['system', 'silent', 'voice', 'adhan'].contains(sound))
          'sound': sound,
        if (const ['system', 'silent'].contains(beforeSound))
          'beforeSound': beforeSound,
      };
      if (values.isNotEmpty) normalized[key] = values;
    }
    return normalized;
  }

  static Map<String, dynamic> mediaOptions(Object? raw) {
    final map = raw is Map ? raw : const {};
    final level = map['volume'];
    return {
      'shortAdhan': map['shortAdhan'] != false,
      'volume': level is int && level >= 0 && level <= 100 ? level : 100,
    };
  }

  static Map<String, dynamic> payload(String method, Object? arguments) {
    final args = Map<String, dynamic>.from(arguments as Map? ?? {});
    final settings = PrayerSettings.fromJson(
      Map<String, dynamic>.from(
        args['settings'] as Map? ?? args['renewal'] as Map? ?? {},
      ),
    );
    final custom = prayerAlerts(args['windowsPrayerAlerts']);
    final rules =
        (args['rules'] as List? ??
        settings.androidRules(includeLocation: method != 'schedule'));
    return {
      'rules': [
        for (final rule in rules)
          if (rule is Map)
            {
              ...rule,
              if (rule['type'] == 'rules' &&
                  const ['schedule', 'test', 'previewAudio'].contains(method))
                ...mediaOptions(args['windowsMedia']),
              if (method == 'schedule' && rule['type'] == 'rules' && custom.isNotEmpty)
                'byPrayer': custom,
              if (rule['options'] is Map)
                for (final k in ['selected', 'sound', 'beforeSound'])
                  k: rule['options'][k],
            },
      ],
      for (final k in [
        'showWidget',
        'showWird',
        'opacity',
        'alwaysOnTop',
        'immediate',
        'pair',
        'sound',
        'prayer',
      ])
        if (args[k] != null) k: args[k],
      if (args['wird'] is Map) 'wird': args['wird']['label']?.toString() ?? '',
    };
  }

  Future<Map<String, dynamic>> call(String method, [Object? arguments]) async {
    if (!Platform.isWindows) throw UnsupportedError('Windows');
    final binary = File(
      Platform.resolvedExecutable,
    ).parent.uri.resolve('Sakinah.Reminders.exe').toFilePath();
    final request = utf8.encode('${jsonEncode(payload(method, arguments))}\n');
    final operation = method == 'widget' ? 'widgetLine' : method;
    final p = await Process.start(binary, ['--ipc', operation]);
    final errors = p.stderr.listen((_) {}, onError: (Object _) {});
    final response = p.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .first;
    try {
      Future<void> send() async {
        p.stdin.add(request);
        await p.stdin.close();
      }

      // A child preview may outlive the bridge and retain a pipe handle.
      // One complete JSON reply and a successful bridge exit are sufficient.
      final result = await Future.wait<Object?>([
        response,
        p.exitCode,
        send().then<Object?>((_) => null),
      ], eagerError: true).timeout(
        Duration(seconds: method == 'chooseVoice' ? 300 : 70),
      );
      final raw = result[0] as String;
      final code = result[1] as int;
      if (code != 0 || raw.isEmpty)
        throw ProcessException(
          binary,
          [method],
          'تعذّر تشغيل مساعد التنبيهات',
          code,
        );
      return jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      p.kill();
      rethrow;
    } finally {
      unawaited(errors.cancel());
    }
  }
}
