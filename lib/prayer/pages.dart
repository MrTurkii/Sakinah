import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_compass/flutter_compass.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:geolocator/geolocator.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:timezone/timezone.dart' as tz;
import '../storage/store.dart';
import 'prayer.dart';

Widget _column(Widget child, {double width = 700}) => SafeArea(
  child: Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: width),
      child: child,
    ),
  ),
);

class _Title extends StatelessWidget {
  const _Title(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 20, 8, 8),
    child: Text(
      text,
      style: Theme.of(context).textTheme.titleMedium?.copyWith(
        color: Theme.of(context).colorScheme.primary,
        fontWeight: FontWeight.bold,
      ),
    ),
  );
}

Future<PlaceDirectory>? _places;
Future<PlaceDirectory> loadPrayerDirectory() => _places ??= rootBundle
    .loadString('assets/data/places.json')
    .then((s) => PlaceDirectory.fromJson(jsonDecode(s)));

class LocationPage extends StatefulWidget {
  const LocationPage({super.key, required this.store, this.directory});
  final PlaceDirectory? directory;
  final SakinahStore store;
  @override
  State<LocationPage> createState() => _LocationPageState();
}

class _LocationPageState extends State<LocationPage> {
  bool loading = false;
  PrayerSettings get settings => PrayerSettings.fromJson(widget.store.data);
  List<PrayerPlace> get recent {
    final list = widget.store.data['recentCities'];
    final out = <PrayerPlace>[];
    if (list is List) {
      for (final row in list.take(8)) {
        try {
          out.add(PrayerPlace.fromJson(row));
        } on FormatException {
          continue;
        }
      }
    }
    return out;
  }

  Future<void> select(PrayerPlace? place) async {
    if (place == null || !mounted) return;
    final next = settings.withCity(place);
    final cities = {
      for (final p in [place, settings.city, ...recent])
        if (!p.gps) p.key: p.toJson(),
    };
    await widget.store.patch({
      'city': place.toJson(),
      'method': next.method,
      'methodByLocation': next.methodByLocation,
      'recentCities': cities.values.take(6).toList(),
    });
  }

  Future<void> manual([PrayerPlace? initial, bool confirmZone = false]) async {
    final place = await showDialog<PrayerPlace>(
      context: context,
      builder: (_) => _Manual(initial ?? settings.city, confirmZone),
    );
    await select(place);
  }

  Future<void> locate() async {
    setState(() => loading = true);
    try {
      if (!await Geolocator.isLocationServiceEnabled())
        throw 'خدمات الموقع متوقفة. فعّلها أو ابحث عن مدينتك.';
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied)
        permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.deniedForever ||
          permission == LocationPermission.denied) {
        throw 'السماح بالموقع مطلوب لهذا الخيار. تقدر تختار المدينة يدويًا.';
      }
      final p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.medium,
          timeLimit: Duration(seconds: 20),
        ),
      );
      final directory = widget.directory ?? await loadPrayerDirectory();
      String? deviceZone;
      try {
        final id = (await FlutterTimezone.getLocalTimezone()).identifier;
        tz.getLocation(id);
        deviceZone = id;
      } catch (_) {
        /* Ask explicitly when the device supplies a non-IANA identifier. */
      }
      final place = directory.gps(
        p.latitude,
        p.longitude,
        deviceZone: deviceZone ?? 'UTC',
        method: settings.method,
      );
      if (!mounted) return;
      await manual(place, deviceZone == null && place.zone == 'UTC');
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              e is String ? e : 'تعذّر تحديد موقعك. جرّب البحث باسم المدينة.',
            ),
          ),
        );
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> iqama() async {
    final initial = settings;
    final result = await showDialog<Map<String, int>>(
      context: context,
      builder: (_) => _Iqama(initial),
    );
    if (!mounted || result == null || initial.city.key != settings.city.key)
      return;
    await widget.store.patch({
      'iqamaByLocation': settings
          .withMinutes(result.isEmpty ? null : result)
          .iqamaByLocation,
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('الموقع والمواقيت')),
    body: _column(
      ListenableBuilder(
        listenable: widget.store,
        builder: (context, _) {
          final s = settings, colors = Theme.of(context).colorScheme;
          final e = PrayerEngine(s);
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
            children: [
              Card(
                color: colors.primaryContainer,
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    children: [
                      Icon(
                        Icons.location_on_outlined,
                        color: colors.onPrimaryContainer,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        s.city.name,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.headlineSmall
                            ?.copyWith(color: colors.onPrimaryContainer),
                      ),
                      Text(
                        [
                          s.city.zone,
                          '  ·  ',
                          e.offsetLabel(DateTime.now()),
                        ].join(),
                        textDirection: TextDirection.ltr,
                        style: TextStyle(color: colors.onPrimaryContainer),
                      ),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        icon: const Icon(Icons.search),
                        label: const Text('البحث عن مدينة أو حي'),
                        onPressed: loading
                            ? null
                            : () async {
                                final result = await Navigator.of(context)
                                    .push<PrayerPlace>(
                                      MaterialPageRoute(
                                        builder: (_) => _CityPicker(
                                          recent,
                                          widget.directory,
                                        ),
                                      ),
                                    );
                                await select(result);
                              },
                      ),
                    ],
                  ),
                ),
              ),
              if (loading) const LinearProgressIndicator(),
              ListTile(
                leading: const Icon(Icons.my_location),
                title: const Text('تحديد موقعي الحالي'),
                subtitle: const Text(
                  'قراءة واحدة عند الطلب. حدّث الموقع عند السفر.',
                ),
                onTap: loading ? null : locate,
              ),
              ListTile(
                leading: const Icon(Icons.public),
                title: const Text('الإحداثيات والمنطقة الزمنية'),
                subtitle: Text(
                  [
                    s.city.lat.toStringAsFixed(5),
                    s.city.lon.toStringAsFixed(5),
                  ].join(' , '),
                  textDirection: TextDirection.ltr,
                  textAlign: TextAlign.right,
                ),
                onTap: loading ? null : () => manual(),
              ),
              const _Title('تنسيق الساعة'),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: '12', label: Text('12 ساعة')),
                  ButtonSegment(value: '24', label: Text('24 ساعة')),
                ],
                selected: {s.hourCycle},
                onSelectionChanged: (v) =>
                    widget.store.patch({'hourCycle': v.single}),
              ),
              const _Title('حساب المواقيت'),
              Card(
                child: Column(
                  children: [
                    ListTile(
                      title: const Text('طريقة الحساب'),
                      subtitle: Text(prayerMethods[s.method]!),
                      trailing: const Icon(Icons.expand_more),
                      onTap: () async {
                        final key = await showDialog<String>(
                          context: context,
                          builder: (context) => SimpleDialog(
                            title: const Text('طريقة الحساب'),
                            children: [
                              for (final m in prayerMethods.entries)
                                ListTile(
                                  title: Text(m.value),
                                  selected: s.method == m.key,
                                  trailing: s.method == m.key
                                      ? const Icon(Icons.check)
                                      : null,
                                  onTap: () => Navigator.pop(context, m.key),
                                ),
                            ],
                          ),
                        );
                        if (key == null ||
                            !mounted ||
                            settings.city.key != s.city.key)
                          return;
                        final next = PrayerSettings.fromJson({
                          ...settings.toJson(),
                          'method': key,
                        });
                        await widget.store.patch({
                          'method': key,
                          'methodByLocation': next.methodByLocation,
                        });
                      },
                    ),
                    SwitchListTile(
                      title: const Text('العصر على المذهب الحنفي'),
                      subtitle: const Text('الافتراضي حسب قول الجمهور'),
                      value: s.hanafi,
                      onChanged: (v) => widget.store.patch({'hanafi': v}),
                    ),
                    ListTile(
                      title: const Text('المدة بين الأذان والإقامة'),
                      subtitle: Text(
                        s.custom
                            ? 'مخصّصة لهذا الموقع'
                            : 'تقديرية وقد تختلف من مسجد لآخر',
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: iqama,
                    ),
                  ],
                ),
              ),
              if (widget.store.warning != null) Text(widget.store.warning!),
            ],
          );
        },
      ),
    ),
  );
}

class _CityPicker extends StatefulWidget {
  const _CityPicker(this.recent, this.directory);
  final PlaceDirectory? directory;
  final List<PrayerPlace> recent;
  @override
  State<_CityPicker> createState() => _CityState();
}

class _CityState extends State<_CityPicker> {
  late final Future<PlaceDirectory> future = widget.directory == null
      ? loadPrayerDirectory()
      : Future.value(widget.directory!);
  String text = '';
  int region = -1;
  Timer? delay;
  @override
  void dispose() {
    delay?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('دليل المدن والأحياء')),
    body: _column(
      FutureBuilder(
        future: future,
        builder: (context, snapshot) {
          if (snapshot.hasError)
            return const Center(
              child: Text('تعذّر فتح الدليل. استخدم الإحداثيات.'),
            );
          final dir = snapshot.data;
          if (dir == null)
            return const Center(child: CircularProgressIndicator());
          final results = dir.search(
            text,
            region: region == -1 ? null : region,
          );
          final recent = region == -1 && text.isEmpty
              ? widget.recent
              : const <PrayerPlace>[];
          return CustomScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              SliverToBoxAdapter(
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: TextField(
                        decoration: const InputDecoration(
                          prefixIcon: Icon(Icons.search),
                          hintText: 'مثال الجبيل أو Jubail',
                          border: OutlineInputBorder(),
                        ),
                        onChanged: (v) {
                          delay?.cancel();
                          delay = Timer(
                            const Duration(milliseconds: 150),
                            () => setState(() => text = v.trim()),
                          );
                        },
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: DropdownButton<int>(
                        value: region,
                        isExpanded: true,
                        items: [
                          const DropdownMenuItem(
                            value: -1,
                            child: Text('كل المناطق'),
                          ),
                          for (final r in dir.regions.indexed)
                            DropdownMenuItem(
                              value: r.$1 + 1,
                              child: Text(r.$2),
                            ),
                          const DropdownMenuItem(
                            value: 0,
                            child: Text('خارج المملكة'),
                          ),
                        ],
                        onChanged: (value) =>
                            setState(() => region = value ?? -1),
                      ),
                    ),
                    if (results.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(18),
                        child: Text('ما وجدنا موقعًا مطابقًا. جرّب إحداثياتك.'),
                      ),
                  ],
                ),
              ),
              SliverList.builder(
                key: ValueKey((region, text)),
                itemCount: results.length + recent.length,
                itemBuilder: (context, i) {
                  final p = i < recent.length
                      ? recent[i]
                      : results[i - recent.length];
                  return ListTile(
                    title: Text(p.short),
                    subtitle: Text(p.detail.isEmpty ? p.zone : p.detail),
                    leading: Icon(
                      i < recent.length ? Icons.history : Icons.place_outlined,
                    ),
                    onTap: () => Navigator.pop(context, p),
                  );
                },
              ),
            ],
          );
        },
      ),
    ),
  );
}

class _Manual extends StatefulWidget {
  const _Manual(this.place, this.confirm);
  final PrayerPlace place;
  final bool confirm;
  @override
  State<_Manual> createState() => _ManualState();
}

class _ManualState extends State<_Manual> {
  late String name = widget.place.name,
      lat = widget.place.lat.toString(),
      lon = widget.place.lon.toString();
  late String? zone = widget.confirm ? null : widget.place.zone;
  String? error;
  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('تأكيد الموقع والتوقيت'),
    scrollable: true,
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextFormField(
          initialValue: name,
          maxLength: 70,
          decoration: const InputDecoration(labelText: 'اسم الموقع'),
          onChanged: (v) => name = v,
        ),
        for (final isLat in [true, false])
          TextFormField(
            initialValue: isLat ? lat : lon,
            textDirection: TextDirection.ltr,
            keyboardType: const TextInputType.numberWithOptions(
              decimal: true,
              signed: true,
            ),
            decoration: InputDecoration(
              labelText: isLat ? 'خط العرض' : 'خط الطول',
            ),
            onChanged: (v) {
              if (isLat) {
                lat = v;
              } else {
                lon = v;
              }
            },
          ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('المنطقة الزمنية'),
          subtitle: Text(zone ?? 'اختر المنطقة'),
          trailing: const Icon(Icons.expand_more),
          onTap: () async {
            final result = await showDialog<String>(
              context: context,
              builder: (context) {
                String query = '';
                final zones = tz.timeZoneDatabase.locations.keys.toList()
                  ..sort();
                return StatefulBuilder(
                  builder: (context, change) {
                    final filtered = zones
                        .where(
                          (z) => z
                              .toLowerCase()
                              .replaceAll('_', ' ')
                              .contains(query),
                        )
                        .toList();
                    return Dialog(
                      child: SizedBox(
                        width: 420,
                        height: 480,
                        child: Column(
                          children: [
                            TextField(
                              decoration: const InputDecoration(
                                prefixIcon: Icon(Icons.search),
                                hintText: 'Riyadh',
                              ),
                              onChanged: (v) => change(
                                () => query = v.trim().toLowerCase().replaceAll(
                                  '_',
                                  ' ',
                                ),
                              ),
                            ),
                            Expanded(
                              child: ListView.builder(
                                key: ValueKey(query),
                                itemCount: filtered.length,
                                itemBuilder: (context, i) => ListTile(
                                  title: Text(
                                    filtered[i],
                                    textDirection: TextDirection.ltr,
                                  ),
                                  selected: zone == filtered[i],
                                  onTap: () =>
                                      Navigator.pop(context, filtered[i]),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            );
            if (mounted && result != null) setState(() => zone = result);
          },
        ),
        if (error != null)
          Text(
            error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('إلغاء'),
      ),
      FilledButton(
        onPressed: () {
          try {
            Navigator.pop(
              context,
              PrayerPlace(
                name: name,
                lat: parseCoordinate(lat) ?? double.nan,
                lon: parseCoordinate(lon) ?? double.nan,
                zone: zone ?? '',
                method: widget.place.method,
                gps: widget.place.gps,
              ),
            );
          } on FormatException {
            setState(
              () => error =
                  'تحقق من خط العرض ±90 وخط الطول ±180 والمنطقة الزمنية.',
            );
          }
        },
        child: const Text('اعتماد الموقع'),
      ),
    ],
  );
}

class _Iqama extends StatefulWidget {
  const _Iqama(this.settings);
  final PrayerSettings settings;
  @override
  State<_Iqama> createState() => _IqamaState();
}

class _IqamaState extends State<_Iqama> {
  final form = GlobalKey<FormState>();
  final minutes = <String, int>{};
  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text('دقائق الإقامة'),
    content: Form(
      key: form,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('من دقيقة إلى 90 دقيقة. إقامة الجمعة بعد الخطبة.'),
          for (final id in prayerKeys)
            TextFormField(
              initialValue: widget.settings.minutes[id].toString(),
              decoration: InputDecoration(
                labelText: prayerNames[id],
                suffixText: 'دقيقة',
              ),
              keyboardType: TextInputType.number,
              validator: (v) =>
                  parseIqama(v ?? '') == null ? 'من 1 إلى 90' : null,
              onSaved: (v) => minutes[id] = parseIqama(v!)!,
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('إلغاء'),
      ),
      TextButton(
        onPressed: () => Navigator.pop(context, <String, int>{}),
        child: const Text('استعادة الافتراضي'),
      ),
      FilledButton(
        onPressed: () {
          if (form.currentState!.validate()) {
            form.currentState!.save();
            Navigator.pop(context, minutes);
          }
        },
        child: const Text('حفظ'),
      ),
    ],
  );
}

class QiblaPage extends StatelessWidget {
  const QiblaPage({super.key, required this.store});
  final SakinahStore store;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('اتجاه القبلة')),
    body: _column(
      ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          final e = PrayerEngine(PrayerSettings.fromJson(store.data)),
              colors = Theme.of(context).colorScheme;
          return ListView(
            padding: const EdgeInsets.all(22),
            children: [
              Center(
                child: Text(
                  e.settings.city.name,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
              ),
              Text(
                'زاوية القبلة من الشمال الحقيقي',
                textAlign: TextAlign.center,
              ),
              Text(
                [e.qibla.toStringAsFixed(1), '°'].join(),
                textAlign: TextAlign.center,
                textDirection: TextDirection.ltr,
                style: Theme.of(
                  context,
                ).textTheme.displayMedium?.copyWith(color: colors.primary),
              ),
              const SizedBox(height: 24),
              StreamBuilder(
                stream: Platform.isIOS || Platform.isAndroid
                    ? FlutterCompass.events
                    : null,
                builder: (context, snapshot) {
                  final bearing = snapshot.data?.heading;
                  final live =
                      bearing != null && bearing.isFinite && !snapshot.hasError;
                  final heading = live ? bearing : 0.0;
                  final relative = (e.qibla - heading + 180) % 360 - 180;
                  return Column(
                    children: [
                      Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 320),
                          child: AspectRatio(
                            aspectRatio: 1,
                            child: CustomPaint(
                              painter: _Dial(heading, relative, colors),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 24),
                      Text(
                        !live
                            ? 'الاتجاه ثابت. طابق علامة الشمال مع الشمال الحقيقي.'
                            : relative.abs() < 4
                            ? 'أنت باتجاه القبلة تقريبًا'
                            : [
                                relative > 0 ? 'استدر يمينًا' : 'استدر يسارًا',
                                relative.abs().round().toString(),
                                'درجة',
                              ].join(' '),
                        style: Theme.of(context).textTheme.titleMedium,
                        textAlign: TextAlign.center,
                      ),
                      if (live)
                        const Text(
                          'ضع الهاتف أفقيًا بعيدًا عن المعادن. قد يتأثر الاتجاه بالشمال المغناطيسي ودقة الحساس.',
                          textAlign: TextAlign.center,
                        ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 20),
              OutlinedButton.icon(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => LocationPage(store: store)),
                ),
                icon: const Icon(Icons.place),
                label: const Text('تغيير الموقع'),
              ),
            ],
          );
        },
      ),
    ),
  );
}

class _Dial extends CustomPainter {
  _Dial(this.heading, this.angle, this.colors);
  final double heading, angle;
  final ColorScheme colors;
  @override
  void paint(Canvas c, Size size) {
    final r = size.width / 2;
    c.translate(r, r);
    final paint = Paint()..color = colors.primaryContainer;
    c.drawCircle(Offset.zero, r, paint);
    paint.color = colors.onPrimaryContainer;
    c.save();
    c.rotate(-heading * math.pi / 180);
    for (var i = 0; i < 72; i++) {
      paint.strokeWidth = i % 9 == 0 ? 3 : 1;
      c.drawLine(
        Offset(0, -r * .96),
        Offset(0, -r * (i % 9 == 0 ? .83 : .9)),
        paint,
      );
      c.rotate(math.pi / 36);
    }
    final text = TextPainter(
      text: TextSpan(
        text: 'شمال',
        style: TextStyle(
          color: colors.onPrimaryContainer,
          fontSize: 14,
          fontWeight: FontWeight.bold,
        ),
      ),
      textDirection: TextDirection.rtl,
    )..layout();
    text.paint(c, Offset(-text.width / 2, -r * .82));
    text.dispose();
    c.restore();
    c.rotate(angle * math.pi / 180);
    paint.color = colors.onPrimaryContainer;
    c.drawPath(
      Path()
        ..moveTo(0, -r * .61)
        ..lineTo(r * .16, r * .26)
        ..lineTo(0, r * .13)
        ..lineTo(-r * .16, r * .26)
        ..close(),
      paint,
    );
    c.drawCircle(Offset.zero, 5, paint..color = colors.primaryContainer);
  }

  @override
  bool shouldRepaint(_Dial old) =>
      heading != old.heading || angle != old.angle || colors != old.colors;
}

const _months = [
  'يناير',
  'فبراير',
  'مارس',
  'أبريل',
  'مايو',
  'يونيو',
  'يوليو',
  'أغسطس',
  'سبتمبر',
  'أكتوبر',
  'نوفمبر',
  'ديسمبر',
];
const _week = [
  'الاثنين',
  'الثلاثاء',
  'الأربعاء',
  'الخميس',
  'الجمعة',
  'السبت',
  'الأحد',
];
String _dayText(DateTime d) =>
    [_week[d.weekday - 1], d.day, _months[d.month - 1], d.year].join(' ');

/// Elapsed midpoint from the selected date's Maghrib to the next civil
/// date's Fajr. Keep both instants in UTC across timezone offset changes.
DateTime? prayerNightMidpoint(PrayerEngine engine, DateTime day) {
  final sunset = engine.day(day).firstWhere((p) => p.key == 'maghrib').time;
  final next = DateTime.utc(day.year, day.month, day.day + 1);
  final dawn = engine.day(next).firstWhere((p) => p.key == 'fajr').time;
  if (sunset == null || dawn == null || !dawn.isAfter(sunset)) return null;
  return sunset.add(dawn.difference(sunset) ~/ 2);
}

String _csvField(String value) {
  // City names can be user-entered. Prevent spreadsheet formula evaluation.
  var v = value.replaceAll(RegExp(r'[\x00-\x1f]'), ' ').trim();
  if (RegExp(r'^[=+@-]').hasMatch(v)) v = "'$v";
  return '"${v.replaceAll('"', '""')}"';
}

String prayerCalendarCsv(PrayerEngine engine, DateTime month) {
  final s = engine.settings;
  final days = DateTime.utc(month.year, month.month + 1, 0).day;
  final out = StringBuffer('\uFEFF'); // Arabic UTF-8 in desktop Excel.
  void row(List<String> fields) {
    out.write(fields.map(_csvField).join(','));
    out.write('\r\n');
  }

  row([
    'المدينة', 'المنطقة الزمنية', 'طريقة الحساب', 'مذهب العصر',
    'الميلادي', 'الهجري', 'اليوم',
    ...prayerNames.values,
    'منتصف الليل الشرعي', 'بداية الثلث الأخير',
    for (final k in prayerKeys)
      'إقامة ${prayerNames[k]} ${s.custom ? "(مخصّصة)" : "(تقديرية)"}',
  ]);
  for (int i = 1; i <= days; i++) {
    final date = DateTime.utc(month.year, month.month, i);
    final times = engine.day(date);
    row([
      s.city.name, s.city.zone, prayerMethods[s.method]!,
      s.hanafi ? 'الحنفي' : 'الجمهور',
      date.toIso8601String().split('T').first,
      hijriDate(date).text, _week[date.weekday - 1],
      for (final t in times) t.clock,
      engine.clock(prayerNightMidpoint(engine, date)),
      engine.clock(engine.lastThird(date)),
      for (final t in times) if (t.key != 'sunrise') t.iqama,
    ]);
  }
  return out.toString();
}

class CalendarPage extends StatefulWidget {
  const CalendarPage({super.key, required this.store});
  final SakinahStore store;
  @override
  State<CalendarPage> createState() => _CalendarState();
}

class _CalendarState extends State<CalendarPage> {
  late final engine = PrayerEngine(PrayerSettings.fromJson(widget.store.data));
  late final today = engine.timeline(DateTime.now()).day;
  late DateTime selected = today;
  void move(int shift) {
    final d = DateTime.utc(selected.year, selected.month + shift);
    if (d.year >= 1883 && d.year <= 2076) setState(() => selected = d);
  }

  bool exporting = false;

  Future<void> exportMonth({bool save = false}) async {
    if (exporting) return;
    setState(() => exporting = true);
    final anchor = context.findRenderObject() as RenderBox;
    final month = selected;
    final name = 'Sakinah-${month.year}-${month.month.toString().padLeft(2, '0')}';
    void notify(String text) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(text)),
      );
    }
    try {
      final data = utf8.encode(prayerCalendarCsv(engine, month));
      if (save) {
        final folder = await getDownloadsDirectory();
        if (folder == null) throw const FileSystemException();
        final filename = '$name-${DateTime.now().millisecondsSinceEpoch}.csv';
        final file = File.fromUri(folder.uri.resolve(filename));
        await file.create(exclusive: true);
        await file.writeAsBytes(data, flush: true);
        notify('حُفظ جدول الشهر في التنزيلات باسم $filename');
      } else {
        final result = await SharePlus.instance.share(
          ShareParams(
            title: 'مواقيت ${engine.settings.city.name} • ${_months[month.month - 1]} ${month.year}',
            files: [XFile.fromData(data, mimeType: 'text/csv')],
            fileNameOverrides: ['$name.csv'],
            sharePositionOrigin: anchor.localToGlobal(Offset.zero) & anchor.size,
          ),
        );
        if (result.status == ShareResultStatus.unavailable) {
          notify('مشاركة الملفات غير متاحة على هذا الجهاز');
        }
      }
    } catch (_) {
      notify(save ? 'تعذّر حفظ جدول الشهر' : 'تعذّرت مشاركة جدول الشهر');
    } finally {
      if (mounted) setState(() => exporting = false);
    }
  }

  Future<void> convert() async {
    final date = await showDialog<DateTime>(
      context: context,
      builder: (_) => _Converter(selected),
    );
    if (date != null && mounted) setState(() => selected = date);
  }

  @override
  Widget build(BuildContext context) {
    final s = engine.settings, colors = Theme.of(context).colorScheme;
    final days = DateTime.utc(selected.year, selected.month + 1, 0).day;
    final offset = DateTime.utc(selected.year, selected.month).weekday % 7;
    final times = engine.day(selected);
    return Scaffold(
      appBar: AppBar(
        title: const Text('تقويم الصلاة'),
        actions: [
          IconButton(
            onPressed: exporting ? null : () => exportMonth(),
            tooltip: 'مشاركة جدول الشهر بصيغة CSV',
            icon: const Icon(Icons.share_outlined),
          ),
          IconButton(
            onPressed: convert,
            tooltip: 'تحويل التاريخ',
            icon: const Icon(Icons.date_range),
          ),
        ],
      ),
      body: _column(
        ListView(
          padding: const EdgeInsets.all(14),
          children: [
            Row(
              children: [
                IconButton(
                  onPressed: () => move(-1),
                  tooltip: 'الشهر السابق',
                  icon: const Icon(Icons.arrow_back),
                ),
                Expanded(
                  child: Text(
                    [_months[selected.month - 1], selected.year].join(' '),
                    style: Theme.of(context).textTheme.titleMedium,
                    textAlign: TextAlign.center,
                  ),
                ),
                IconButton(
                  onPressed: () => move(1),
                  tooltip: 'الشهر التالي',
                  icon: const Icon(Icons.arrow_forward),
                ),
              ],
            ),
            Card(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  children: [
                    Row(
                      children: [
                        for (final letter in [
                          'ح',
                          'ن',
                          'ث',
                          'ر',
                          'خ',
                          'ج',
                          'س',
                        ])
                          Expanded(
                            child: Center(
                              child: Text(
                                letter,
                                style: TextStyle(color: colors.primary),
                              ),
                            ),
                          ),
                      ],
                    ),
                    for (int row = 0; row < days + offset; row += 7)
                      Row(
                        children: [
                          for (int i = 1; i <= 7; i++)
                            Expanded(
                              child: Builder(
                                builder: (context) {
                                  final n = row + i - offset;
                                  if (n < 1 || n > days)
                                    return const SizedBox.shrink();
                                  final d = DateTime.utc(
                                    selected.year,
                                    selected.month,
                                    n,
                                  );
                                  return Semantics(
                                    selected: d == selected,
                                    label: _dayText(d),
                                    button: true,
                                    child: InkWell(
                                      onTap: () => setState(() => selected = d),
                                      child: Container(
                                        alignment: Alignment.center,
                                        margin: const EdgeInsets.all(1),
                                        height: 44,
                                        decoration: BoxDecoration(
                                          color: d == selected
                                              ? colors.primary
                                              : d == today
                                              ? colors.secondaryContainer
                                              : null,
                                          shape: BoxShape.circle,
                                        ),
                                        child: FittedBox(
                                          child: Text(
                                            n.toString(),
                                            style: TextStyle(
                                              color: d == selected
                                                  ? colors.onPrimary
                                                  : null,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
            Wrap(
              alignment: WrapAlignment.center,
              children: [
                TextButton(
                  onPressed: () => setState(() => selected = today),
                  child: const Text('اليوم'),
                ),
                TextButton.icon(
                  onPressed: convert,
                  label: const Text('تحويل التاريخ'),
                  icon: const Icon(Icons.swap_horiz),
                ),
              ],
            ),
            Center(
              child: Text(
                _dayText(selected),
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            Center(
              child: Text(
                hijriDate(selected).text,
                style: TextStyle(color: colors.primary),
              ),
            ),
            _Title(s.city.name),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Table(
                  defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                  children: [
                    for (final row in [
                      [
                        'الصلاة',
                        'الأذان',
                        s.custom ? 'الإقامة' : 'إقامة تقديرية',
                      ],
                      for (final p in times) [p.name, p.clock, p.iqama],
                    ])
                      TableRow(
                        children: [
                          for (final t in row)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Text(
                                t,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: row.first == 'الصلاة'
                                      ? colors.primary
                                      : null,
                                ),
                              ),
                            ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
            ListTile(
              title: const Text('منتصف الليل الشرعي'),
              subtitle: const Text('بين مغرب هذا اليوم وفجر اليوم التالي'),
              trailing: Text(engine.clock(prayerNightMidpoint(engine, selected))),
            ),
            ListTile(
              title: const Text('بداية الثلث الأخير'),
              trailing: Text(engine.clock(engine.lastThird(selected))),
            ),
            if (Platform.isWindows)
              OutlinedButton.icon(
                onPressed: exporting ? null : () => exportMonth(save: true),
                icon: const Icon(Icons.download_outlined),
                label: const Text('حفظ جدول الشهر في التنزيلات (CSV)'),
              ),
          ],
        ),
      ),
    );
  }
}

class _Converter extends StatefulWidget {
  const _Converter(this.initial);
  final DateTime initial;
  @override
  State<_Converter> createState() => _ConverterState();
}

class _ConverterState extends State<_Converter> {
  bool hijri = true;
  late final year = TextEditingController(),
      month = TextEditingController(),
      day = TextEditingController();
  late DateTime? result = widget.initial;
  @override
  void initState() {
    super.initState();
    fill(widget.initial);
  }

  void fill(DateTime d) {
    final h = hijriDate(d);
    year.text = (hijri ? h.year : d.year).toString();
    month.text = (hijri ? h.month : d.month).toString();
    day.text = (hijri ? h.day : d.day).toString();
    result = d;
  }

  @override
  void dispose() {
    year.dispose();
    month.dispose();
    day.dispose();
    super.dispose();
  }

  int read(String text) =>
      int.tryParse(
        text.trim().replaceAllMapped(
          RegExp('[٠-٩۰-۹]'),
          (m) => (m[0]!.codeUnitAt(0) & 15).toString(),
        ),
      ) ??
      0;
  void update() {
    final y = read(year.text), m = read(month.text), d = read(day.text);
    DateTime? date;
    if (hijri) {
      date = gregorianDate(y, m, d);
    } else if (y >= 1883 &&
        y <= 2076 &&
        m > 0 &&
        m < 13 &&
        d > 0 &&
        d <= DateTime.utc(y, m + 1, 0).day) {
      date = DateTime.utc(y, m, d);
    }
    setState(
      () => result = date != null && date.year >= 1883 && date.year <= 2076
          ? date
          : null,
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('تحويل التاريخ'),
    scrollable: true,
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: true, label: Text('هجري')),
            ButtonSegment(value: false, label: Text('ميلادي')),
          ],
          selected: {hijri},
          onSelectionChanged: (v) => setState(() {
            hijri = v.single;
            fill(result ?? widget.initial);
          }),
        ),
        Row(
          children: [
            for (final entry in [
              (day, 'اليوم'),
              (month, 'الشهر'),
              (year, 'السنة'),
            ])
              Expanded(
                flex: entry.$1 == year ? 3 : 2,
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: TextField(
                    controller: entry.$1,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => update(),
                    decoration: InputDecoration(labelText: entry.$2),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 16),
        Text(
          result == null
              ? 'تحقق من التاريخ ضمن 1883 إلى 2076 ميلادي'
              : hijri
              ? _dayText(result!)
              : hijriDate(result!).text,
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('إلغاء'),
      ),
      FilledButton(
        onPressed: result == null ? null : () => Navigator.pop(context, result),
        child: const Text('عرض المواقيت'),
      ),
    ],
  );
}
