import 'package:flutter_test/flutter_test.dart';
import 'package:sakinah/adhkar.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Toggle vowels without changing source, hamza or Quranic text', () {
    final row = <String, dynamic>{'text': 'أَسْتَغْفِرُ اللَّهَ'};
    expect(dhikrDisplayText(row, vocalized: false), 'أستغفر الله');
    expect(dhikrDisplayText(row, vocalized: true), 'أَسْتَغْفِرُ اللَّهَ');
    final verse = <String, dynamic>{'text': 'قُلْ', 'verses': [6222]};
    expect(dhikrDisplayText(verse, vocalized: false), 'قُلْ');
  });
  test('Daily progress counts completed entries only in the four daily groups', () async {
    final catalog = await AdhkarPage.load();
    final groups = (catalog['groups'] as List).cast<Map<String,dynamic>>();
    expect(dailyDhikrProgress(groups, {
      'morning-0': 1,
      'morning-1': 1,
      'wake-0': 999,
      'salat-0': 9,
    }), (done: 2, total: 40));
    expect(dailyDhikrProgress(groups, {}), (done: 0, total: 40));
  });
  test('Offline card encodes PNG with the selected asset', () async {
    final bytes = await renderDhikrCard('الحمد لله', 'ذكر شخصي', 'morning');
    expect(bytes.take(8).toList(), [137, 80, 78, 71, 13, 10, 26, 10]);
    expect(bytes.length, greaterThan(1000));
  });
}
