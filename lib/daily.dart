part of 'main.dart';

const _cards = {
  'resume': 'متابعة القراءة',
  'wird': 'ورد اليوم',
  'daily': 'أذكار اليوم',
  'track': 'متابعة الصلاة',
};

String _dateKey(DateTime day) => DateTime.utc(day.year, day.month, day.day)
    .toIso8601String().substring(0, 10);

Map<String, dynamic> prayerLog(Map<String, dynamic> data, DateTime day,
    String prayer, bool done) {
  final raw = data['prayerLog'];
  final log = raw is Map ? Map<String, dynamic>.from(raw) : <String,dynamic>{};
  final key = _dateKey(day);
  final items = <String>{if (log[key] is List) ...(log[key] as List).whereType<String>()};
  if (done) {
    items.add(prayer);
  } else {
    items.remove(prayer);
  }
  if (items.isEmpty) {
    log.remove(key);
  } else {
    log[key] = items.toList();
  }
  return log;
}

class _TodayCards extends StatelessWidget {
  const _TodayCards({required this.store, required this.day,
    required this.go, required this.wird});
  final SakinahStore store;
  final DateTime day;
  final void Function(int) go;
  final Map<String, dynamic> wird;

  void customize(BuildContext context) {
    showDialog<void>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('بطاقات الرئيسية'),
      content: SingleChildScrollView(child: ListenableBuilder(
        listenable: store,
        builder: (_, child) => Column(mainAxisSize: MainAxisSize.min,children:[
          for (final item in _cards.entries)
            CheckboxListTile(
              title: Text(item.value),
              value: store.data['home_${item.key}'] ?? (item.key != 'track'),
              onChanged: (v) => store.patch({'home_${item.key}': v}),
            ),
          const Text('متابعة الصلاة اختيارية وتُحفظ على هذا الجهاز فقط.'),
        ]),
      )),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('تم'))],
    ));
  }

  @override
  Widget build(BuildContext context) {
    final data = store.data;
    final progress = ((wird['progress'] as num?) ?? 0).toDouble();
    final tiles = <Widget>[
      if (data['home_resume'] != false)
        Card(child: ListTile(
          leading: const Icon(Icons.menu_book_rounded),
          title: const Text('متابعة القراءة'),
          subtitle: Text('المصحف  •  صفحة ${data['readAt'] ?? 1}'),
          onTap: () => openQuranReader(context,store,()=>go(2)),
        )),
      if (data['home_wird'] != false)
        Card(child: ListTile(
          leading: const Icon(Icons.auto_stories_outlined),
          title: Text(wird['title'] ?? 'ورد اليوم'),
          subtitle: Text(wird['label'] ?? ''),
          trailing: data['plan']==null ? null : Text('${(100*progress).toStringAsFixed(1)}٪'),
          onTap: () => go(2),
        )),
      if (data['home_daily'] != false)
        Card(child: ListTile(
          leading: const Icon(Icons.spa_outlined),
          title: const Text('أذكار اليوم'),
          subtitle: const Text('الأذكار والمفضلة'),
          onTap: () => go(3),
        )),
    ];
    return Column(children:[
      LayoutBuilder(builder:(ctx,c) => c.maxWidth >= 860 && tiles.isNotEmpty
          ? Row(children:[for(final tile in tiles) Expanded(child: Padding(
              padding:const EdgeInsets.symmetric(horizontal:4),child:tile))])
          : Column(children:tiles)),
      if (data['home_track'] == true) _Tracker(store:store, day:day),
      Align(alignment:AlignmentDirectional.centerEnd,child:TextButton.icon(
        icon:const Icon(Icons.dashboard_customize_outlined),
        label:const Text('تخصيص الرئيسية'),
        onPressed:()=>customize(context),
      )),
    ]);
  }
}

class _Tracker extends StatefulWidget {
  const _Tracker({required this.store,required this.day});
  final SakinahStore store;
  final DateTime day;
  @override
  State<_Tracker> createState()=>_TrackerState();
}

class _TrackerState extends State<_Tracker> {
  int ago=0;
  @override
  Widget build(BuildContext context) {
    final store=widget.store, d=widget.day;
    DateTime date(int offset)=>DateTime.utc(d.year,d.month,d.day-offset);
    final log=store.data['prayerLog'];
    List values(int offset){
      final v=log is Map?log[_dateKey(date(offset))]:null;
      return v is List?v:const [];
    }
    return Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(children:[
      Text('متابعة الصلاة  •  ${values(ago).length} من 5'),
      Wrap(alignment:WrapAlignment.center,spacing:6,children:[
        for(int i=6;i>=0;i--)
          ChoiceChip(label:Text(i==0?'اليوم':DateFormat('EEE d','ar').format(date(i))),
            selected:i==ago,onSelected:(_)=>setState(()=>ago=i)),
      ]),
      Wrap(alignment:WrapAlignment.center,spacing:6,children:[
        for(final key in prayerKeys)
          FilterChip(label:Text(prayerNames[key]!),selected:values(ago).contains(key),
            onSelected:(done)=>store.patch({'prayerLog':prayerLog(store.data,date(ago),key,done)})),
      ]),
    ])));
  }
}
