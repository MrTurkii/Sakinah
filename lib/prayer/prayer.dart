/// Offline, timezone-aware prayer schedules for سَكِينة.
///
/// Methods accepting an instant convert it to the selected place. Day-based
/// APIs use only the Gregorian year, month and day of the supplied value.
library;

import 'dart:math' as math;

import 'package:adhan_dart/adhan_dart.dart' as adhan;
// adhan_dart 2.0.2 does not export the polar validity flag.
// ignore: implementation_imports
import "package:adhan_dart/src/SolarTime.dart" show SolarTime;
import 'package:timezone/data/latest_all.dart' as zones;
import 'package:timezone/timezone.dart' as tz;

part 'engine.dart';
part 'places.dart';
part 'reminders.dart';
part 'settings.dart';
part 'umm_al_qura.dart';
part 'umm_al_qura_data.dart';

bool _zonesReady = false;

/// Load the full database, including aliases used by older device releases.
void initializePrayerTimeZones() {
  if (_zonesReady) return;
  zones.initializeTimeZones();
  _zonesReady = true;
}

tz.Location _zone(String name) {
  initializePrayerTimeZones();
  return tz.getLocation(name);
}

DateTime _civil(DateTime date, [int shift = 0]) =>
    DateTime.utc(date.year, date.month, date.day + shift);

String _two(int n) => n.toString().padLeft(2, '0');

String _dateKey(DateTime d) => '${d.year}-${_two(d.month)}-${_two(d.day)}';

String _digits(String value) => value.replaceAllMapped(
  RegExp('[٠-٩۰-۹]'),
  (m) => (m[0]!.codeUnitAt(0) & 15).toString(),
);
