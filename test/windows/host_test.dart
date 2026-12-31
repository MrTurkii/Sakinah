import 'package:flutter_test/flutter_test.dart';
import 'package:sakinah/prayer/prayer.dart';
import 'package:sakinah/windows/host.dart';

void main() {
  setUpAll(initializePrayerTimeZones);
  final profile = {
    'city': ['الجبيل', 26.99921, 49.67047, 'Asia/Riyadh', 'UmmAlQura'],
    'hourCycle': '12',
    'custom': ['sensitive'],
    'alarms': {
      'beforePrayer': true,
      'adhan': true,
      'sound': 'adhan',
      'selected': ['asr'],
      'beforeSound': 'silent',
    },
  };
  test('Flatten native rule options and keep unrelated data out of IPC', () {
    for (var lead = 1; lead <= 15; lead++) {
      final data = {
        ...profile,
        'alarms': {...profile['alarms'] as Map, 'lead': lead},
      };
      final payload = WindowsHost.payload('schedule', {'settings': data});
      final rule = payload['rules'].single;
      expect(rule['city'], 'الجبيل');
      expect(rule['hourCycle'], '12');
      expect(rule['options']['lead'], lead);
      expect(rule['selected'], ['asr']);
      expect(rule['sound'], 'adhan');
      expect(rule['beforeSound'], 'silent');
      expect(payload.toString(), isNot(contains('sensitive')));
    }
  });
  test('Only validated Windows per-prayer options enter the schedule', () {
    final args = {
      'settings': profile,
      'windowsPrayerAlerts': {
        'asr': {'lead': 0, 'sound': 'silent', 'beforeSound': 'system', 'bad': 'private'},
        'fajr': {'lead': 15, 'sound': 'adhan'},
        'sunrise': {'lead': 3},
        'dhuhr': {'lead': 16, 'sound': 'unexpected'},
      },
    };
    final rule = WindowsHost.payload('schedule', args)['rules'].single;
    expect(rule['byPrayer'], {
      'asr': {'lead': 0, 'sound': 'silent', 'beforeSound': 'system'},
      'fajr': {'lead': 15, 'sound': 'adhan'},
    });
    expect(WindowsHost.payload('widget', args)['rules'].single['byPrayer'], isNull);
    expect(WindowsHost.payload('test', args)['rules'].single['byPrayer'], isNull);
  });
  test('Windows media preferences follow tests, previews and schedules', () {
    final args = {
      'settings': profile,
      'windowsMedia': {'shortAdhan': false, 'volume': 63, 'extra': 'private'},
    };
    for (final method in ['schedule', 'test', 'previewAudio']) {
      final payload = WindowsHost.payload(method, args);
      final rule = payload['rules'].single;
      expect(rule['shortAdhan'], isFalse);
      expect(rule['volume'], 63);
      expect(payload.toString(), isNot(contains('private')));
    }
    expect(WindowsHost.payload('widget', args)['rules'].single['volume'], isNull);
    expect(WindowsHost.mediaOptions(null), {'shortAdhan': true, 'volume': 100});
    for (final invalid in [-1, 101, '0', 42.5, null]) {
      expect(WindowsHost.mediaOptions({'volume': invalid})['volume'], 100);
    }
    expect(WindowsHost.mediaOptions({'volume': 0})['volume'], 0);
  });
  test('Widget works without enabling any alerts', () {
    final settings = {...profile, 'alarms': {}};
    final args = {
      'settings': settings,
      'showWidget': true,
      'showWird': true,
      'wird': {'label': '١ - ٢٠'},
    };
    expect(WindowsHost.payload('schedule', args)['rules'], isEmpty);
    final payload = WindowsHost.payload('widget', args);
    expect(payload['rules'].single['city'], 'الجبيل');
    expect(payload['wird'], '١ - ٢٠');
  });
}
