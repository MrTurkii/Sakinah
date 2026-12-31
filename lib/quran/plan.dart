part of 'quran.dart';

class KhatmaPage extends StatelessWidget {
  final SakinahStore store;
  final VoidCallback openReader, openReminders;
  const KhatmaPage({
    super.key,
    required this.store,
    required this.openReader,
    required this.openReminders,
  });
  Future<void> configure(BuildContext context, DateTime day, Wird w) async {
    final b = await _book();
    if (!context.mounted) return;
    int value = w.value,
        juz = b.part(b.pages[w.origin]),
        sessions = bounded(store.data['plan']?['sessions'], 1, 5);
    bool byPages = w.byPages, restart = w.read == 0 || w.read == 604;
    final form = GlobalKey<FormState>();
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          title: const Text('خطة الختمة'),
          content: SingleChildScrollView(
            child: Form(
              key: form,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButton<bool>(
                    isExpanded: true,
                    value: byPages,
                    items: const [
                      DropdownMenuItem(value: false, child: Text('عدد الأيام')),
                      DropdownMenuItem(
                        value: true,
                        child: Text('صفحات كل يوم'),
                      ),
                    ],
                    onChanged: (v) => update(() => byPages = v!),
                  ),
                  TextFormField(
                    initialValue: '$value',
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: byPages
                          ? 'صفحات يوميًّا'
                          : 'مدة الختمة بالأيام',
                    ),
                    validator: (s) {
                      final n = int.tryParse(
                        (s ?? '').replaceAllMapped(
                          RegExp('[٠-٩]'),
                          (m) => '${m[0]!.codeUnitAt(0) - 1632}',
                        ),
                      );
                      if (n == null || n < 1 || n > 604)
                        return 'اختر من 1 إلى 604';
                      value = n;
                      return null;
                    },
                  ),
                  DropdownButton<int>(
                    isExpanded: true,
                    value: sessions,
                    items: [
                      for (int i = 1; i <= 5; i++)
                        DropdownMenuItem(
                          value: i,
                          child: Text('جلسات اليوم  •  $i'),
                        ),
                    ],
                    onChanged: (v) => update(() => sessions = v!),
                  ),
                  if (w.read > 0 && w.read < 604)
                    CheckboxListTile(
                      value: restart,
                      title: const Text('بدء ختمة جديدة وتصفير التقدّم'),
                      onChanged: (v) => update(() => restart = v!),
                    ),
                  if (restart)
                    DropdownButton<int>(
                      isExpanded: true,
                      value: juz,
                      items: [
                        for (int i = 1; i <= 30; i++)
                          DropdownMenuItem(
                            value: i,
                            child: Text('البداية من الجزء $i'),
                          ),
                      ],
                      onChanged: (v) => update(() => juz = v!),
                    ),
                  if (restart && juz > 1)
                    const Text(
                      'بعد الصفحة 604 ستعود إلى أول المصحف لإكمال الختمة.',
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () {
                if (form.currentState!.validate()) Navigator.pop(ctx, true);
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
    if (result != true) return;
    final base = restart ? 0 : w.read;
    await store.patch({
      'plan': {
        'start': iso(day),
        'origin': restart ? b.page(b.parts[juz]) : w.origin,
        'juz': juz,
        'value': value,
        'mode': byPages ? 'pages' : 'days',
        'sessions': sessions,
        'base': base,
      },
      'khatma': base,
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) {
      final day = PrayerEngine(
        PrayerSettings.fromJson(store.data),
      ).local(DateTime.now());
      final w = Wird(store.data, day);
      final active = store.data['plan'] != null;
      return ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Text('ختمتي', style: Theme.of(context).textTheme.headlineMedium),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  SizedBox.square(
                    dimension: 132,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        CircularProgressIndicator(
                          value: w.read / 604,
                          strokeWidth: 9,
                          backgroundColor: Theme.of(
                            context,
                          ).colorScheme.surfaceContainerHighest,
                        ),
                        Center(
                          child: Text(
                            '${(w.read / 6.04).toStringAsFixed(1)}٪',
                            style: Theme.of(context).textTheme.headlineSmall,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text('${w.read} صفحة من 604'),
                  if (active) Text('اليوم ${w.day} من ${w.days}'),
                  const Divider(height: 32),
                  Text(
                    active ? w.title : 'ابدأ ختمتك',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    active ? w.label : 'اختر مدّة الختمة ومقدار الورد اليومي',
                    textAlign: TextAlign.center,
                  ),
                  if (w.read < w.first - 1)
                    Text('مع ${w.first - 1 - w.read} صفحة من الأيام السابقة'),
                  const SizedBox(height: 12),
                  if (active && w.read < 604)
                    FilledButton.icon(
                      icon: const Icon(Icons.menu_book),
                      onPressed: () {
                        store.patch({'readAt': w.next, 'readWord': 0});
                        openReader();
                      },
                      label: Text(w.done ? 'متابعة القراءة' : 'قراءة الورد'),
                    ),
                  TextButton(
                    onPressed: () => configure(context, day, w),
                    child: Text(
                      active && w.read < 604 ? 'تعديل الخطة' : 'ختمة جديدة',
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (active && w.read < 604) ...[
            FutureBuilder<Hafs>(
              future: _book(),
              builder: (context, snapshot) {
                final book = snapshot.data;
                if (book == null) return const SizedBox.shrink();
                final a = book.pages[w.page(w.first)];
                final z = book.pages[w.page(w.through) + 1] - 1;
                return ListTile(
                  title: const Text('حدود ورد اليوم'),
                  subtitle: Text('من ${book.label(a)}   إلى ${book.label(z)}'),
                );
              },
            ),
            for (int i = 1; i <= w.sessions; i++)
              ListTile(
                leading: Icon(
                  w.read >= w.boundary(i)
                      ? Icons.check_circle
                      : Icons.circle_outlined,
                ),
                key: ValueKey('session-$i'),
                onTap: () {
                  final start = w.boundary(i - 1) + 1;
                  final end = w.boundary(i);
                  final position = w.read >= start && w.read < end
                      ? w.read + 1 : start;
                  store.patch({'readAt': w.page(position), 'readWord': 0});
                  openReader();
                },
                title: Text('الجلسة $i'),
                subtitle: Text(w.range(w.boundary(i - 1) + 1, w.boundary(i))),
                trailing: IconButton(
                  tooltip: 'مشاركة الجلسة',
                  onPressed: () => _share(
                    context,
                    'ورد اليوم • ${w.range(w.boundary(i - 1) + 1, w.boundary(i))}',
                  ),
                  icon: const Icon(Icons.share_outlined),
                ),
              ),
            if (!w.done)
              OutlinedButton(
                onPressed: () {
                  final before = w.read;
                  store.patch({'khatma': w.through});
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      persist: false,
                      content: const Text('سُجّل إتمام الورد'),
                      action: SnackBarAction(
                        label: 'تراجع',
                        onPressed: () {
                          if (store.data['khatma'] == w.through)
                            store.patch({'khatma': before});
                        },
                      ),
                    ),
                  );
                },
                child: const Text('أتممت الورد كاملًا'),
              ),
          ],
          ListTile(
            onTap: openReminders,
            leading: const Icon(Icons.notifications_outlined),
            title: const Text('تذكير الورد اليومي'),
            trailing: const Icon(Icons.chevron_left),
          ),
        ],
      );
    },
  );
}
