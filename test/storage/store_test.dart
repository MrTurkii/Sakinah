import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sakinah/storage/store.dart';
import 'package:sakinah/storage/firebase.dart';

typedef Json = Map<String, dynamic>;

class FakeRemote implements SyncSession {
  Json saved = {};
  int writes = 0;
  Future<({String? version, Json fields})> read() async =>
      (fields: saved, version: writes.toString());
  Future<bool> write(Json rows, String? version) async {
    if (version != writes.toString()) return false;
    writes++;
    if (writes == 1) {
      saved = syncSnapshot({'hourCycle': '12'}, {'hourCycle': 2});
      return false;
    }
    saved = rows;
    return true;
  }
}

void main() {
  test(
    'two isolated stores sync after stale-write retry and intentional reset',
    () async {
      final server = FakeRemote();
      final a = SakinahStore.memory({
        'city': ['not sent'],
        'alarms': {'lead': 7},
      });
      final b = SakinahStore.memory();
      addTearDown(a.dispose);
      addTearDown(b.dispose);
      a.setSession(server);
      b.setSession(server);
      await a.patch({
        'khatma': 47,
        'plan': {'start': '2026-12-18', 'base': 0, 'mode': 'days', 'value': 30},
        'readAt': 36,
      });
      await a.synchronize();
      expect(server.writes, 2);
      expect(a.data['hourCycle'], '12');
      await b.synchronize();
      expect(b.data['readAt'], 36);
      expect(b.data['khatma'], 47);
      expect(b.data['city'], isNull);
      expect(b.data['alarms'], isNull);
      await b.patch({'khatma': 0});
      await b.synchronize();
      await a.synchronize();
      expect(a.data['khatma'], 0);
      a.logout();
      expect(a.signedIn, false);
    },
  );
  test(
    'concurrent patches persist immutable data and recover a corrupt file',
    () async {
      final dir = await Directory.systemTemp.createTemp();
      addTearDown(() => dir.delete(recursive: true));
      final store = await SakinahStore.open(directory: dir);
      await Future.wait([
        for (int i = 0; i < 100; i++) store.patch({'counter': i}),
      ]);
      final a = {'lead': 1};
      await store.patch({'alarms': a});
      a['lead'] = 9;
      expect(store.data['alarms']['lead'], 1);
      expect(() => store.data['alarms']['lead'] = 3, throwsUnsupportedError);
      expect(
        (await SakinahStore.open(directory: dir)).data['alarms']['lead'],
        1,
      );
      await File('${dir.path}/profile.json').writeAsString('{');
      final recovered = await SakinahStore.open(directory: dir);
      expect(recovered.data['counter'], 99);
      expect(recovered.warning, isNotNull);
    },
  );

  test('newer schema is never overwritten', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/profile.json');
    await file.writeAsString('{"schema":8}');
    final s = await SakinahStore.open(directory: dir);
    await s.patch({'counter': 1});
    expect(s.warning, isNotNull);
    expect(await file.readAsString(), '{"schema":8}');
  });
  test(
    'legacy import is one-time, additive, tolerates invalid bridge replies',
    () async {
      final store = SakinahStore.memory({'theme': 'dark'});
      for (final bad in ['', '{}', 'null', '{"Items":[]}'])
        await store.migrateLegacy(bad);
      expect(store.migratedLegacy, isFalse);
      await store.migrateLegacy('{"theme":"light","counter":8,"khatma":90}');
      expect(store.data['theme'], 'dark');
      expect(store.data['counter'], 8);
      await store.migrateLegacy('{"last":9}');
      expect(store.data['last'], isNull);
    },
  );

  test(
    'native schedules preserve exact minutes, selected prayers, city and custom iqama',
    () async {
      for (final key in ['Items', 'alarms']) {
        final store = SakinahStore.memory();
        await store.migrateLegacy(
          jsonEncode({
            key: [
              {'id': 'morning', 'time': '06:34'},
              {
                'type': 'rules',
                'city': 'الجبيل',
                'lat': 27,
                'lon': 49.6,
                'zone': 'Asia/Riyadh',
                'custom': true,
                'minutes': {'asr': 10},
                'hourCycle': '12',
                'sound': 'windows',
                'selected': ['asr'],
                'options': {'lead': 1, 'beforePrayer': true},
              },
            ],
          }),
        );
        expect(store.data['alarms'], {
          'morning': '06:34',
          'lead': 1,
          'beforePrayer': true,
          'sound': 'system',
          'selected': ['asr'],
        });
        expect(
          store.data['iqamaByLocation']['27.00000/49.60000/Asia/Riyadh']['asr'],
          10,
        );
        expect(store.data['hourCycle'], '12');
      }
    },
  );

  test('confirmed backup format restores portable data only', () async {
    final a = SakinahStore.memory({
      'city': ['Private'],
      'phrase': 'الله أكبر',
      'marks': ['q:1:1'],
      'goal': 33,
    });
    final b = SakinahStore.memory();
    await b.restore(a.exportJson());
    expect(b.data['marks'], ['q:1:1']);
    expect(b.data['city'], isNull);
    await expectLater(
      b.restore('{"version":1,"goal":-1}'),
      throwsFormatException,
    );
    expect(b.data['goal'], 33);
  });

  test(
    'sync excludes local and personal data, resolves groups and rejects invalid remote rows',
    () {
      final plan = {
        'start': '2026-02-02',
        'base': 0,
        'mode': 'days',
        'value': 30,
      };
      final local = syncSnapshot(
        {
          'khatma': 30,
          'plan': plan,
          'city': 'Private',
          'alarms': {'folder-1': 'Private'},
          'custom': 'Private',
          'theme': 'light',
          'last': 2,
          'readAt': 34,
        },
        {'completion': 1, 'reading': 5},
      );
      expect(jsonEncode(local).contains('Private'), isFalse);
      final remote = syncSnapshot(
        {'khatma': 17, 'plan': plan, 'theme': 'dark', 'last': 1, 'readAt': 3},
        {'completion': 2, 'theme': 3, 'reading': 2},
      );
      final result = mergeProfiles(local, remote);
      expect(result['reading']['data']['last'], 2);
      expect(result['theme']['data']['theme'], 'dark');
      expect(result['completion']['data']['khatma'], 30);
      expect(
        () => mergeProfiles(local, {
          'completion': {
            'data': {'khatma': 605},
            't': 1,
          },
        }),
        throwsFormatException,
      );
      expect(
        () => mergeProfiles(local, {
          'theme': {
            'data': {'city': 'secret'},
            't': 1,
          },
        }),
        throwsFormatException,
      );
    },
  );
}
