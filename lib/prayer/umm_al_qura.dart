part of 'prayer.dart';

const hijriMonths = [
  'محرم',
  'صفر',
  'ربيع الأول',
  'ربيع الآخر',
  'جمادى الأولى',
  'جمادى الآخرة',
  'رجب',
  'شعبان',
  'رمضان',
  'شوال',
  'ذو القعدة',
  'ذو الحجة',
];

/// A civil Umm al-Qura date. It changes at local midnight as in the old app.
class HijriDate {
  const HijriDate._(this.year, this.month, this.day, this.monthLength);

  final int year;
  final int month;
  final int day;
  final int monthLength;

  String get text => '$day ${hijriMonths[month - 1]} $year هـ';

  @override
  String toString() => text;
}

// The final sentinel lets the last supported month use the same bounds check.
final List<int> _monthStart = () {
  final starts = [_startEpochDay];
  for (final year in _monthBits) {
    for (int m = 0; m < 12; m++) {
      starts.add(starts.last + 29 + ((year >> m) & 1));
    }
  }
  return starts;
}();

DateTime? gregorianDate(int year, int month, int day) {
  if (month < 1 || month > 12 || day < 1) return null;
  final index = (year - _startHijriYear) * 12 + month - 1;
  if (index < 0 || index >= _monthStart.length - 1) return null;
  final epochDay = _monthStart[index] + day - 1;
  if (epochDay >= _monthStart[index + 1]) return null;
  return DateTime.fromMillisecondsSinceEpoch(
    epochDay * Duration.millisecondsPerDay,
    isUtc: true,
  );
}

HijriDate? _maybeHijri(DateTime civilDate) {
  final n =
      _civil(civilDate).millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;
  if (n < _monthStart.first || n >= _monthStart.last) return null;
  int lo = 0, hi = _monthStart.length - 1;
  while (lo + 1 < hi) {
    final mid = (lo + hi) ~/ 2;
    if (_monthStart[mid] <= n) {
      lo = mid;
    } else {
      hi = mid;
    }
  }
  return HijriDate._(
    _startHijriYear + lo ~/ 12,
    lo % 12 + 1,
    n - _monthStart[lo] + 1,
    _monthStart[lo + 1] - _monthStart[lo],
  );
}

/// Throws outside 1300–1600 AH instead of substituting another calendar.
HijriDate hijriDate(DateTime civilDate) =>
    _maybeHijri(civilDate) ??
    (throw RangeError('Umm al-Qura date outside 1300–1600 AH'));
