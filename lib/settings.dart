part of 'main.dart';

class SettingsPage extends StatelessWidget {
  final SakinahStore store;
  final Alerts alerts;
  const SettingsPage(this.store, this.alerts, {super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([store, alerts]),
    builder: (context, _) {
      final data = store.data, s = PrayerSettings.fromJson(data);
      Widget route(IconData icon, String title, Widget page, [String? info]) =>
          ListTile(
            leading: Icon(icon),
            trailing: const Icon(Icons.chevron_left),
            title: Text(title),
            subtitle: info == null ? null : Text(info),
            onTap: () => push(context, page),
          );
      Widget choice(
        String label,
        String key,
        Map<String, String> items,
        String fallback,
      ) => ListTile(
        title: Text(label),
        trailing: DropdownButton<String>(
          value: items.containsKey(data[key]) ? data[key] : fallback,
          items: [
            for (final v in items.entries)
              DropdownMenuItem(value: v.key, child: Text(v.value)),
          ],
          onChanged: (v) => store.patch({key: v}),
        ),
      );
      return Scaffold(
        appBar: AppBar(title: const Text('الإعدادات')),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Center(child: brand()),
                const SizedBox(height: 14),
                Card(
                  child: Column(
                    children: [
                      route(
                        Icons.notifications_active_outlined,
                        'التنبيهات والأصوات',
                        ReminderPage(store, alerts),
                        'الصلاة والإقامة والأذكار والورد',
                      ),
                      route(
                        Icons.location_on_outlined,
                        'الموقع وحساب المواقيت',
                        LocationPage(store: store),
                        s.city.name,
                      ),
                      choice('نظام الوقت', 'hourCycle', {
                        '12': '١٢ ساعة',
                        '24': '٢٤ ساعة',
                      }, '24'),
                      route(
                        Icons.cloud_outlined,
                        'البيانات والمزامنة',
                        SyncPanel(store: store),
                      ),
                    ],
                  ),
                ),
                Card(
                  child: Column(
                    children: [
                      ListTile(
                        key: const ValueKey('theme-picker'),
                        leading: const Icon(Icons.palette_outlined),
                        title: const Text('المظهر'),
                        subtitle: Text(data['theme'] == 'system'
                            ? 'حسب النظام'
                            : Palette.resolve(data['theme'] ?? 'black').label),
                        trailing: const Icon(Icons.chevron_left),
                        onTap: () async {
                          final id = await showDialog<String>(
                            context: context,
                            builder: (_) => _ThemePicker(data['theme'] ?? 'black'),
                          );
                          if (id != null) await store.patch({'theme': id});
                        },
                      ),
                      choice('خط القوائم', 'optionFont', {
                        'kufi': 'كوفي',
                        'ui': 'ريدكس',
                      }, 'kufi'),
                      choice('خلفية الرئيسية', 'homePhoto', {
                        'makkah': 'الحرم المكي',
                        'night': 'ليل',
                        'morning': 'صباح',
                      }, 'makkah'),
                    ],
                  ),
                ),
                Card(
                  child: Column(
                    children: [
                      const ListTile(
                        leading: Icon(Icons.widgets_outlined),
                        title: Text('الودجت'),
                      ),
                      if (Platform.isWindows) ...[
                        SwitchListTile(
                          title: const Text('عرض على سطح المكتب'),
                          value: data['showWidget'] == true,
                          onChanged: (v) => store.patch({'showWidget': v}),
                        ),
                        SwitchListTile(
                          title: const Text('فوق النوافذ'),
                          value: data['alwaysOnTop'] == true,
                          onChanged: (v) => store.patch({'alwaysOnTop': v}),
                        ),
                        ListTile(
                          title: const Text('وضوح الودجت'),
                          subtitle: Slider(
                            value: ((data['opacity'] as num?)?.toDouble() ?? .9)
                                .clamp(.35, 1),
                            min: .35,
                            onChanged: (v) => store.patch({'opacity': v}),
                          ),
                        ),
                      ] else
                        const ListTile(
                          subtitle: Text(
                            'أضف سَكِينة من قائمة الأدوات في جهازك. يعتمد توفر شاشة القفل على النظام.',
                          ),
                        ),
                      if (!Platform.isWindows) SwitchListTile(
                        title: const Text('عرض الورد اليومي'),
                        value: data['showWird'] != false,
                        onChanged: (v) => store.patch({'showWird': v}),
                      ),
                      if (alerts.widgetMessage.isNotEmpty)
                        Text(alerts.widgetMessage),
                    ],
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.system_update_alt),
                  title: const Text('التحقق من التحديثات'),
                  subtitle: Text('الإصدار الحالي 1.7.0 • ${channelLabel()}'),
                  onTap: () => checkUpdate(context, store),
                ),
                SwitchListTile(
                  title: const Text('فحص التحديثات عند التشغيل'),
                  value: data['autoUpdates'] != false,
                  onChanged: (v) => store.patch({'autoUpdates': v}),
                ),
                ListTile(
                  leading: const Icon(Icons.copyright_outlined),
                  title: const Text('المصادر وحقوق المحتوى'),
                  subtitle: const Text('سَكِينة 1.7.0 • نسخة تطويرية'),
                  onTap: () async {
                    final photos = await rootBundle.loadString('assets/photos.txt');
                    final notice = await rootBundle.loadString(
                      'assets/NOTICE.txt',
                    );
                    if (context.mounted)
                      push(
                        context,
                        Scaffold(
                          appBar: AppBar(title: const Text('المصادر')),
                          body: SingleChildScrollView(
                            padding: const EdgeInsets.all(20),
                            child: SelectableText(
                              '$photos\n\n$notice',
                              textDirection: TextDirection.ltr,
                            ),
                          ),
                        ),
                      );
                  },
                ),
                TextButton(
                  onPressed: () => showLicensePage(
                    context: context,
                    applicationName: 'سَكِينة',
                    applicationVersion: '1.7.0',
                  ),
                  child: const Text('تراخيص المكتبات'),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class ReminderPage extends StatelessWidget {
  final SakinahStore store;
  final Alerts alerts;
  const ReminderPage(this.store, this.alerts, {super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([store, alerts]),
    builder: (c, _) {
      final d = store.data, s = PrayerSettings.fromJson(d), a = s.alarms;
      final times = Map<String, dynamic>.from(
        d['alarmTimes'] is Map ? d['alarmTimes'] : {},
      );
      Future<void> change(String key, dynamic value, {bool ask = false}) async {
        final map = Map<String, dynamic>.from(a);
        if (value == null) {
          map.remove(key);
        } else {
          map[key] = value;
        }
        await store.patch({
          'alarms': map,
          'alertsEdited': true,
          'alarmTimes': times,
        });
        await alerts.apply(force: true, ask: ask);
      }

      final status = alerts.status;
      final engine = PrayerEngine(s);
      String stamp(int ms) {
        final at = DateTime.fromMillisecondsSinceEpoch(ms);
        return '${DateFormat('d MMMM', 'ar').format(engine.local(at))} • ${engine.clock(at)}';
      }

      Widget flag(String key) => SwitchListTile(
        key: ValueKey(key),
        value: a[key] == true,
        title: Text(reminderPatterns[key]!),
        onChanged: (v) => change(key, v, ask: v),
      );
      Widget daily(MapEntry<String, List<String>> item) {
        final id = item.key;
        final value = a[id] ?? times[id] ?? item.value.last;
        final raw = RegExp(r'^([01]\d|2[0-3]):[0-5]\d$').hasMatch('$value')
            ? value
            : item.value.last;
        final t = TimeOfDay(
          hour: int.parse(raw.substring(0, 2)),
          minute: int.parse(raw.substring(3)),
        );
        return ListTile(
          title: Text(item.value.first),
          leading: Switch(
            value: a[id] != null,
            onChanged: (v) => change(id, v ? raw : null, ask: v),
          ),
          trailing: TextButton(
            onPressed: () async {
              final picked = await showTimePicker(
                context: c,
                initialTime: t,
                builder: (ctx, w) => MediaQuery(
                  data: MediaQuery.of(
                    ctx,
                  ).copyWith(alwaysUse24HourFormat: s.hourCycle == '24'),
                  child: w!,
                ),
              );
              if (picked == null) return;
              final text =
                  '${picked.hour.toString().padLeft(2, "0")}:${picked.minute.toString().padLeft(2, "0")}';
              times[id] = text;
              await change(id, a[id] != null ? text : null);
            },
            child: Text(
              MaterialLocalizations.of(
                c,
              ).formatTimeOfDay(t, alwaysUse24HourFormat: s.hourCycle == '24'),
            ),
          ),
        );
      }

      return Scaffold(
        appBar: AppBar(title: const Text('التنبيهات والأصوات')),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 710),
            child: ListView(
              padding: const EdgeInsets.all(14),
              children: [
                Card(
                  child: Column(
                    children: [
                      if (a['adhan'] != true && a['beforePrayer'] != true &&
                          a['iqama'] != true)
                        const ListTile(
                          leading: Icon(Icons.notifications_off_outlined),
                          title: Text('تنبيهات الصلوات متوقفة'),
                          subtitle: Text('فعّل الأذان أو التذكير أو الإقامة. اختيار الصلاة والصوت وحده لا يُشغّل التنبيهات.'),
                        ),
                      if (s.selected.isEmpty)
                        const ListTile(title:Text('لم تحدد أي صلاة. اختر الصلوات المشمولة أدناه.')),
                      if (status['next'] is int && status['next'] > 0)
                        ListTile(title: const Text('أقرب تنبيه مجدول'),subtitle: Text(stamp(status['next']))),
                      flag('adhan'),
                      flag('beforePrayer'),
                      ListTile(
                        title: const Text('مدة التذكير المسبق'),
                        trailing: DropdownButton<int>(
                          key: const ValueKey('lead'),
                          value: s.lead,
                          items: [
                            for (var n = 1; n <= 15; n++)
                              DropdownMenuItem(
                                value: n,
                                child: Text(leadText(n)),
                              ),
                          ],
                          onChanged: (v) => change('lead', v),
                        ),
                      ),
                      flag('iqama'),
                      const Divider(),
                      const ListTile(
                        title: Text('الصلوات المشمولة'),
                        subtitle: Text(
                          'ينطبق الاختيار على الأذان والتذكير والإقامة',
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: Wrap(
                          spacing: 6,
                          children: [
                            for (final k in prayerKeys)
                              FilterChip(
                                label: Text(prayerNames[k]!),
                                selected: s.selected.contains(k),
                                onSelected: (v) => change(
                                  'selected',
                                  v
                                      ? [...s.selected, k]
                                      : s.selected
                                            .where((p) => p != k)
                                            .toList(),
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (s.selected.isEmpty)
                        const Text(
                          'لن يصلك تنبيه صلاة حتى تختار صلاة واحدة على الأقل.',
                        ),
                    ],
                  ),
                ),
                Card(
                  child: Column(
                    children: [
                      ListTile(
                        title: const Text('صوت الصلاة'),
                        trailing: DropdownButton<String>(
                          value: s.sound,
                          items: [
                            for (final pair in {
                              'system': 'صوت النظام',
                              'voice': 'حان وقت الصلاة',
                              'adhan': alerts.apple ? 'مقطع أذان' : 'الأذان',
                              'silent': 'صامت',
                            }.entries)
                              DropdownMenuItem(
                                value: pair.key,
                                child: Text(pair.value),
                              ),
                          ],
                          onChanged: (v) => change('sound', v),
                        ),
                      ),
                      SwitchListTile(
                        title: const Text('صوت التذكير المسبق'),
                        value: s.beforeSound != 'silent',
                        onChanged: (v) =>
                            change('beforeSound', v ? 'system' : 'silent'),
                      ),
                      if (alerts.windows) _WindowsAudio(alerts),
                      Wrap(
                        children: [
                          TextButton.icon(
                            onPressed: () =>
                                alerts.action('test', immediate: true),
                            icon: const Icon(Icons.volume_up_outlined),
                            label: const Text('اختبار الآن'),
                          ),
                          ...[
                            TextButton(
                              onPressed: () => alerts.action('test'),
                              child: const Text('اختبار بعد دقيقة ودقيقتين'),
                            ),
                            if (!alerts.apple) TextButton(
                              onPressed: () => alerts.action('stopSound'),
                              child: const Text('إيقاف الصوت'),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
                if (alerts.windows) _PrayerOverrides(store, alerts, s),
                Card(
                  child: Column(
                    children: [
                      const ListTile(
                        title: Text('التذكيرات اليومية'),
                        subtitle: Text('وفق ساعة الجهاز'),
                      ),
                      for (final entry in dailyOptions.entries) daily(entry),
                    ],
                  ),
                ),
                Card(
                  child: Column(
                    children: [
                      for (final k in reminderPatterns.keys.skip(3)) flag(k),
                    ],
                  ),
                ),
                if (alerts.apple)
                  const Text(
                    'يحدّ النظام من عدد الإشعارات المعلّقة. افتح التطبيق لتحديث الجدول قبل انتهائه.',
                  ),
                if (status['next'] is int && status['next'] > 0)
                  Text('أقرب تنبيه  ${stamp(status["next"])}'),
                if (status['testAt'] is int && status['testAt'] > 0)
                  Text('موعد الاختبار  ${stamp(status["testAt"])}'),
                if (status['until'] is int && status['until'] > 0)
                  Text('نهاية الجدول  ${stamp(status["until"])}'),
                if (status['last'] is int && status['last'] > 0)
                  Text('نهاية الجدول  ${stamp(status["last"])}'),
                if (Platform.isAndroid && status['exact'] != true)
                  TextButton(
                    onPressed: () => alerts.action('exactSettings'),
                    child: const Text('السماح بالمنبّهات الدقيقة'),
                  ),
                TextButton(
                  onPressed: () => alerts.action('notificationSettings'),
                  child: const Text('إعدادات إشعارات النظام'),
                ),
              ],
            ),
          ),
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (alerts.feedback.isNotEmpty)
                  Text(alerts.feedback, textAlign: TextAlign.center),
                if (status['message'] is String && status['message'] != '')
                  Text(status['message'], textAlign: TextAlign.center),
                FilledButton.icon(
                  onPressed: alerts.busy
                      ? null
                      : () => alerts.apply(force: true, ask: true),
                  icon: const Icon(Icons.sync),
                  label: Text(
                    alerts.busy ? 'جارٍ التحديث' : 'تحديث جدول الجهاز',
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class _ThemePicker extends StatelessWidget {
  final Object? value;
  const _ThemePicker(this.value);

  @override
  Widget build(BuildContext context) {
    final current = value == 'system' ? 'system' : Palette.resolve(value).name;
    return SimpleDialog(
      title: const Text('اختر المظهر'),
      children: [
        for (final p in <Palette?>[null, ...Palette.values])
          Builder(builder: (context) {
            final id = p?.name ?? 'system';
            return ListTile(
              key: ValueKey('palette-$id'),
              selected: current == id,
              contentPadding: const EdgeInsets.symmetric(horizontal: 24),
              leading: p == null
                  ? const SizedBox(width: 44, child: Icon(Icons.brightness_auto))
                  : Container(
                      width: 44,
                      height: 32,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: Color(p.canvas),
                        border: Border.all(color: Theme.of(context).dividerColor),
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Icon(Icons.circle, size: 16, color: Color(p.accent)),
                    ),
              title: Text(p?.label ?? 'حسب النظام'),
              trailing: current == id ? const Icon(Icons.check_rounded) : null,
              onTap: () => Navigator.pop(context, id),
            );
          }),
      ],
    );
  }
}

class _WindowsAudio extends StatefulWidget {
  const _WindowsAudio(this.alerts);
  final Alerts alerts;

  @override
  State<_WindowsAudio> createState() => _WindowsAudioState();
}

class _WindowsAudioState extends State<_WindowsAudio> {
  double? drag;

  @override
  Widget build(BuildContext context) {
    final alerts = widget.alerts;
    final media = alerts.mediaOptions;
    final short = media['shortAdhan'] == true;
    final level = drag ?? (media['volume'] as int).toDouble();
    Widget listen(String title, String prayer, String sound) => TextButton.icon(
      key: ValueKey('listen-$prayer'),
      onPressed: () => alerts.action(
        'previewAudio',
        previewPrayer: prayer,
        previewSound: sound,
      ),
      icon: const Icon(Icons.play_arrow),
      label: Text(title),
    );
    return Column(
      children: [
        SwitchListTile(
          key: const ValueKey('short-adhan'),
          title: const Text('الأذان المختصر'),
          subtitle: Text(short
              ? '١٤ ثانية للأذان و١٥ ثانية للفجر'
              : 'الأذان الكامل • ٢:٣٨، والفجر ٤:٤٢'),
          value: short,
          onChanged: (value) => alerts.changeMedia({'shortAdhan': value}),
        ),
        ListTile(
          title: Text('مستوى الأذان والتسجيل الصوتي • ${level.round()}٪'),
          subtitle: Slider(
            key: const ValueKey('notification-volume'),
            min: 0,
            max: 100,
            divisions: 100,
            value: level,
            label: '${level.round()}٪',
            onChanged: (value) => setState(() => drag = value),
            onChangeEnd: (value) {
              alerts.changeMedia({'volume': value.round()});
              setState(() => drag = null);
            },
          ),
        ),
        const Text('يُطبّق على التشغيل التالي. يتحكّم ويندوز بصوت النظام.'),
        Wrap(
          alignment: WrapAlignment.center,
          children: [
            listen('الأذان', 'asr', 'adhan'),
            listen('أذان الفجر', 'fajr', 'adhan'),
            listen('حان وقت الصلاة', 'voice', 'voice'),
            TextButton(
              onPressed: () => alerts.action('chooseVoice'),
              child: const Text('اختيار تسجيل الصوت'),
            ),
          ],
        ),
      ],
    );
  }
}

class _PrayerOverrides extends StatelessWidget {
  const _PrayerOverrides(this.store, this.alerts, this.settings);
  final SakinahStore store;
  final Alerts alerts;
  final PrayerSettings settings;

  static const sounds = {
    'system': 'صوت النظام',
    'voice': 'حان وقت الصلاة',
    'adhan': 'الأذان',
    'silent': 'صامت',
  };

  Future<void> edit(BuildContext context, String key) async {
    final draft = <String, dynamic>{...?alerts.prayerAlerts[key]};
    final save = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, redraw) {
          Widget field(String id, String label, Map<String, String> values) =>
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: DropdownButtonFormField<String>(
                  key: ValueKey('override-$key-$id'),
                  initialValue: draft[id]?.toString() ?? '',
                  decoration: InputDecoration(labelText: label),
                  isExpanded: true,
                  items: [
                    for (final v in values.entries)
                      DropdownMenuItem(value: v.key, child: Text(v.value)),
                  ],
                  onChanged: (value) => redraw(() {
                    if (value == null || value.isEmpty) {
                      draft.remove(id);
                    } else {
                      draft[id] = id == 'lead' ? int.parse(value) : value;
                    }
                  }),
                ),
              );
          return AlertDialog(
            title: Text('تنبيهات ${prayerNames[key]}'),
            scrollable: true,
            content: SizedBox(
              width: 360,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  field('lead', 'التذكير قبل الصلاة', {
                    '': 'العام • ${leadText(settings.lead)}',
                    '0': 'بدون تذكير مسبق',
                    for (int i = 1; i <= 15; i++) '$i': leadText(i),
                  }),
                  field('beforeSound', 'صوت التذكير المسبق', {
                    '': 'العام • ${sounds[settings.beforeSound]}',
                    'system': 'صوت النظام',
                    'silent': 'صامت',
                  }),
                  field('sound', 'صوت دخول الوقت', {
                    '': 'العام • ${sounds[settings.sound]}',
                    ...sounds,
                  }),
                  TextButton.icon(
                    icon: const Icon(Icons.volume_up_outlined),
                    label: const Text('تجربة صوت الصلاة الآن'),
                    onPressed: () async {
                      await alerts.action('test', immediate: true,
                          previewPrayer: key,
                          previewSound: draft['sound'] ?? settings.sound);
                      if (ctx.mounted) redraw(() {});
                    },
                  ),
                  if (alerts.feedback.isNotEmpty) Text(alerts.feedback),
                  TextButton(
                    onPressed: () => alerts.action('stopSound'),
                    child: const Text('إيقاف الصوت'),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () {
                  draft.clear();
                  Navigator.pop(ctx, true);
                },
                child: const Text('استعادة العام'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('حفظ'),
              ),
            ],
          );
        },
      ),
    );
    if (save != true) return;
    final next = alerts.prayerAlerts;
    if (draft.isEmpty) {
      next.remove(key);
    } else {
      next[key] = draft;
    }
    await store.patch({'windowsPrayerAlerts': next, 'alertsEdited': true});
  }

  @override
  Widget build(BuildContext context) {
    final custom = alerts.prayerAlerts;
    String summary(String key) {
      if (!settings.selected.contains(key)) return 'غير مشمولة';
      final row = custom[key];
      if (row == null) return 'الإعداد العام';
      final int lead = row['lead'] ?? settings.lead;
      return [
        if (settings.alarms['adhan'] == true)
          'دخول الوقت • ${sounds[row['sound'] ?? settings.sound]}'
        else
          'تنبيه الصلاة متوقف',
        if (settings.alarms['beforePrayer'] == true && lead > 0)
          'قبلها • ${leadText(lead)} • ${sounds[row['beforeSound'] ?? settings.beforeSound]}'
        else
          'بدون تذكير مسبق',
      ].join('\n');
    }
    return Card(
      child: ExpansionTile(
        title: const Text('تخصيص كل صلاة'),
        subtitle: const Text(
          'تسري الخيارات على الصلوات المشمولة عند تفعيل التنبيهات العامة.',
        ),
        children: [
          for (final key in prayerKeys)
            ListTile(
              key: ValueKey('customize-$key'),
              title: Text(prayerNames[key]!),
              subtitle: Text(summary(key)),
              trailing: const Icon(Icons.tune),
              onTap: () => edit(context, key),
            ),
        ],
      ),
    );
  }
}
