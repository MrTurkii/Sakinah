import 'package:package_info_plus/package_info_plus.dart';
import 'palette.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show AppExitResponse;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:home_widget/home_widget.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'storage/store.dart';
import 'storage/sync_panel.dart';
import 'prayer/prayer.dart';
import 'prayer/pages.dart';
import 'services/alerts.dart';
import 'quran/quran.dart';
import 'adhkar.dart';
part 'settings.dart';
part 'updates.dart';
part 'daily.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  initializePrayerTimeZones();
  final store = await SakinahStore.open();
  final alerts = Alerts(store);
  runApp(Sakinah(store: store, alerts: alerts));
  await alerts.start();
}

const ink = Color(0xff103937);

class Sakinah extends StatelessWidget {
  final SakinahStore store;
  final Alerts alerts;
  const Sakinah({required this.store, required this.alerts, super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (_, child) {
      final d = store.data;
      final selected = Palette.resolve(d['theme'] ?? 'black');
      ThemeData theme(bool dark) {
        final palette = dark == selected.darkMode
            ? selected
            : (dark ? Palette.dark : Palette.light);
        final scheme =
            ColorScheme.fromSeed(
              seedColor: Color(palette.accent),
              brightness: dark ? Brightness.dark : Brightness.light,
            ).copyWith(
              primary: Color(palette.accent),
              surface: Color(palette.surface),
            );
        return ThemeData(
          colorScheme: scheme,
          fontFamily: d['optionFont'] == 'ui' ? 'Readex' : 'Kufi',
          fontFamilyFallback: const ['Readex', 'Latin', 'Amiri'],
          scaffoldBackgroundColor: Color(palette.canvas),
          appBarTheme: AppBarTheme(
            centerTitle: true,
            backgroundColor: scheme.surface,
            scrolledUnderElevation: 0,
            titleTextStyle: TextStyle(
              color: scheme.onSurface,
              fontFamily: 'Kufi',
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
          listTileTheme: const ListTileThemeData(
            contentPadding: EdgeInsets.symmetric(horizontal: 18, vertical: 2),
          ),
          cardTheme: CardThemeData(
            margin: const EdgeInsets.symmetric(vertical: 6),
            color: scheme.surface,
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(22),
            ),
          ),
          inputDecorationTheme: const InputDecorationTheme(
            border: OutlineInputBorder(
              borderRadius: BorderRadius.all(Radius.circular(16)),
            ),
          ),
        );
      }

      return MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'سَكِينة',
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: theme(false),
        darkTheme: theme(true),
        themeMode: d['theme'] == 'system'
            ? ThemeMode.system
            : (selected.darkMode ? ThemeMode.dark : ThemeMode.light),
        home: Shell(store, alerts),
        onUnknownRoute: (_) =>
            MaterialPageRoute(builder: (_) => Shell(store, alerts)),
      );
    },
  );
}

void push(BuildContext c, Widget page) =>
    Navigator.of(c).push(MaterialPageRoute(builder: (_) => page));

class Shell extends StatefulWidget {
  final SakinahStore store;
  final Alerts alerts;
  const Shell(this.store, this.alerts, {super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with WidgetsBindingObserver {
  int tab = 0;
  bool resume = false;
  StreamSubscription<Uri?>? taps;
  Timer? renewal;
  void go(int i, {bool read = false}) {
    if (mounted)
      setState(() {
        tab = i;
        resume = read;
      });
  }

  void fromWidget(Uri? u) {
    if (u?.scheme == 'sakinah') go(u?.host == 'wird' ? 2 : 0);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.store.data["autoUpdates"] != false) {
        unawaited(checkUpdate(context, widget.store, automatic: true));
      }
    });
    if (Platform.isIOS || Platform.isAndroid) {
      HomeWidget.initiallyLaunchedFromHomeWidget()
          .then(fromWidget)
          .catchError((_) {});
      taps = HomeWidget.widgetClicked.listen(fromWidget, onError: (_) {});
    }
    renewal = Timer.periodic(
      const Duration(minutes: 1),
      (_) => widget.alerts.apply(),
    );
  }

  @override
  Future<bool> didPushRouteInformation(RouteInformation info) async {
    if (info.uri.scheme != 'sakinah') return false;
    fromWidget(info.uri);
    return true;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      widget.store.resumeSync();
      widget.alerts.apply(force: true);
    }
    if (state == AppLifecycleState.paused) widget.store.flush();
  }

  @override
  Future<AppExitResponse> didRequestAppExit() async {
    if (widget.alerts.windows) {
      // Desktop close does not pass through AppLifecycleState.paused.
      // Bound the wait if Windows stops responding to the native helper.
      await widget.alerts.prepareExit().timeout(
        const Duration(seconds: 12),
        onTimeout: () {},
      );
    }
    return AppExitResponse.exit;
  }

  @override
  void dispose() {
    renewal?.cancel();
    taps?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.store, a = widget.alerts;
    final wide = MediaQuery.sizeOf(context).width >= 900;
    const menu = ['الرئيسية', 'القرآن الكريم', 'الختمة', 'الأذكار'];
    const icons = [
      Icons.home_rounded,
      Icons.menu_book_rounded,
      Icons.bookmark_rounded,
      Icons.spa_rounded,
    ];
    void alerts() => push(context, ReminderPage(s, a));
    void settings() => push(context, SettingsPage(s, a));
    final body = switch (tab) {
      1 => QuranPage(store: s, openPlan: () => go(2), resume: resume),
      2 => KhatmaPage(
        store: s,
        openReader: () => go(1, read: true),
        openReminders: alerts,
      ),
      3 => AdhkarPage(store: s),
      _ => Home(s, go, alerts, settings),
    };
    return PopScope(
      canPop: tab == 0,
      onPopInvokedWithResult: (popped, result) {
        if (!popped) go(0);
      },
      child: Scaffold(
        appBar: tab == 0
            ? null
            : AppBar(
                title: Text(menu[tab]),
                actions: [
                  IconButton(
                    tooltip: 'الإعدادات',
                    onPressed: settings,
                    icon: const Icon(Icons.settings_outlined),
                  ),
                ],
              ),
        body: SafeArea(
          child: Row(
            children: [
              if (wide && tab != 0)
                NavigationRail(
                  extended: true,
                  minExtendedWidth: 180,
                  leading: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 30),
                    child: brand(),
                  ),
                  trailing: IconButton(
                    onPressed: settings,
                    tooltip: 'الإعدادات',
                    icon: const Icon(Icons.settings_outlined),
                  ),
                  selectedIndex: tab,
                  onDestinationSelected: go,
                  destinations: [
                    for (int i = 0; i < 4; i++)
                      NavigationRailDestination(
                        icon: Icon(icons[i]),
                        label: Text(menu[i]),
                      ),
                  ],
                ),
              Expanded(
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: tab == 0 ? double.infinity : 1050),
                    child: Column(
                      children: [
                        if (s.warning != null) Text(s.warning!),
                        Expanded(child: body),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        bottomNavigationBar: wide
            ? null
            : NavigationBar(
                height: 74,
                selectedIndex: tab,
                onDestinationSelected: go,
                destinations: [
                  for (int i = 0; i < 4; i++)
                    NavigationDestination(icon: Icon(icons[i]), label: menu[i]),
                ],
              ),
      ),
    );
  }
}

Widget brand() => Image.asset('assets/images/word.png',width:116,height:66,
    semanticLabel:'سَكِينة',fit:BoxFit.contain);

class Home extends StatelessWidget {
  final SakinahStore store;
  final void Function(int) go;
  final VoidCallback alerts, settings;
  const Home(this.store, this.go, this.alerts, this.settings, {super.key});
  @override
  Widget build(BuildContext context) {
    final s = PrayerSettings.fromJson(store.data), e = PrayerEngine(s);
    void location() => push(context, LocationPage(store: store));
    final photo = switch (store.data['homePhoto']) {
      'night' => 'night.webp',
      'morning' => 'morning.webp',
      _ => 'makkah.jpg',
    };
    const gold = Color(0xfff3d29a);
    const ivory = Color(0xfffffaf0);
    const names = ['الرئيسية','القرآن الكريم','الختمة','الأذكار'];
    const icons = [Icons.nights_stay_outlined,Icons.wb_sunny_outlined,
      Icons.wb_sunny_outlined,Icons.wb_sunny,Icons.wb_twilight,Icons.dark_mode_outlined];
    void calendar() => push(context, CalendarPage(store: store));
    final photoLayer = RepaintBoundary(child: DecoratedBox(
      decoration: BoxDecoration(color: Colors.black,image:DecorationImage(
        image:AssetImage('assets/images/$photo'),fit:BoxFit.cover)),
      child:const DecoratedBox(decoration:BoxDecoration(
        gradient:RadialGradient(radius:.86,colors:[Color(0xbb000000),Color(0x60000000),Color(0x99000000)])),
        child:DecoratedBox(decoration:BoxDecoration(gradient:LinearGradient(
          begin:Alignment.topCenter,end:Alignment.bottomCenter,
          colors:[Color(0xef030303),Color(0x38000000),Color(0x38000000),Color(0xf7040404)],
          stops:[0,.26,.51,.88]))))));
    return LayoutBuilder(builder:(ctx,box){
      final wide=box.maxWidth>=900;
      final six=box.maxWidth>=750;
      final scale=(box.maxWidth/1440).clamp(.82,1.4).toDouble();
      final pad=wide?box.maxWidth*.055:12.0;
      final header=Row(children:[
        Image.asset('assets/images/word.png',semanticLabel:'سَكِينة',width:wide?112*scale:70,height:wide?68*scale:52),
        if(wide) Expanded(child:Center(child:FittedBox(fit:BoxFit.scaleDown,child:Row(
          children:[for(int i=0;i<names.length;i++)TextButton(
            onPressed:()=>go(i),style:TextButton.styleFrom(foregroundColor:i==0?gold:ivory,
              padding:EdgeInsets.symmetric(horizontal:18*scale)),
            child:Text(names[i],style:TextStyle(fontFamily:'Kufi',fontSize:15*scale,
              fontWeight:i==0?FontWeight.bold:null)))]))))
        else const Spacer(),
        Flexible(flex:wide?0:2,child:TextButton.icon(
          onPressed:location,style:TextButton.styleFrom(foregroundColor:ivory,
            maximumSize:Size(wide?188:175,52),padding:const EdgeInsets.symmetric(horizontal:4)),
          icon:const Icon(Icons.location_on_outlined,size:18),
          label:Text(s.city.name,maxLines:1,overflow:TextOverflow.ellipsis))),
        IconButton(color:ivory,onPressed:alerts,tooltip:'التنبيهات',icon:const Icon(Icons.notifications_none_rounded)),
        IconButton(color:ivory,onPressed:settings,tooltip:'الإعدادات',icon:const Icon(Icons.tune_rounded)),
      ]);
      return Stack(fit:StackFit.expand,children:[photoLayer,
        StreamBuilder<DateTime>(stream:Stream.periodic(const Duration(seconds:1),(_)=>DateTime.now()),
          initialData:DateTime.now(),builder:(c,snap){
          final now=snap.data!, t=e.timeline(now), day=t.day;
          final rows=e.day(day);
          final seconds=(t.remaining.inMicroseconds+999999)~/1000000;
          final count=t.target==null?'—':[seconds~/3600,seconds~/60%60,seconds%60]
              .map((v)=>v.toString().padLeft(2,'0')).join(':');
          final dates=(six?DateFormat('EEEE، d MMMM yyyy','ar').format(day)+'   •   ':DateFormat('EEEE، ','ar').format(day))+hijriDate(day).text;
          Widget cell(int i){
            final p=rows[i];
            final active=t.current?.key==p.key&&!t.tomorrow;
            return Expanded(child:Container(
              padding:EdgeInsets.symmetric(horizontal:3,vertical:10*scale),
              decoration:BoxDecoration(
                border:Border(top:BorderSide(color:active?gold:Colors.white24,width:2)),
                gradient:active?const LinearGradient(begin:Alignment.topCenter,end:Alignment.bottomCenter,
                  colors:[Color(0x38e5c381),Colors.transparent]):null),
              child:Column(mainAxisSize:MainAxisSize.min,children:[
                FittedBox(fit:BoxFit.scaleDown,child:Row(mainAxisSize:MainAxisSize.min,children:[
                  Icon(icons[i],color:gold,size:18*scale),const SizedBox(width:6),
                  Text(p.name,style:TextStyle(fontSize:16*scale,color:active?gold:ivory))])),
                FittedBox(fit:BoxFit.scaleDown,child:Text(p.clock,style:TextStyle(fontFamily:'Readex',
                  fontSize:25*scale,color:active?gold:ivory))),
                FittedBox(fit:BoxFit.scaleDown,child:Text(p.iqama=='—'?'—':'الإقامة  ${p.iqama}',
                  style:TextStyle(fontSize:13*scale,color:Colors.white70))),
              ])));
          }
          final hero=Column(mainAxisSize:MainAxisSize.min,children:[
            Text(t.waiting?'إقامة الصلاة':t.tomorrow?'الصلاة القادمة غدًا':'الصلاة القادمة',
              style:TextStyle(fontSize:16*scale,color:gold)),
            SizedBox(height:16*scale),
            SizedBox(height:138*scale,child:Center(child:FittedBox(fit:BoxFit.scaleDown,
              child:Text(t.current?.name??'—',style:TextStyle(fontFamily:'Thuluth',fontSize:61*scale,
                height:1.75,color:gold))))),
            Text(t.waiting?t.current?.iqama??'—':t.current?.clock??'—',
              style:TextStyle(fontFamily:'Readex',fontSize:58*scale,height:1.22)),
            const SizedBox(height:10),
            FittedBox(fit:BoxFit.scaleDown,child:Row(mainAxisSize:MainAxisSize.min,children:[
              Text(t.waiting?'كم باقي على الإقامة':'الوقت المتبقّي',style:TextStyle(fontSize:15*scale)),
              const SizedBox(width:13),const SizedBox(width:1,height:18,child:ColoredBox(color:Colors.white54)),
              const SizedBox(width:13),Text(count,textDirection:TextDirection.ltr,
                style:TextStyle(fontFamily:'Latin',fontSize:25*scale,color:gold,
                fontFeatures:const [FontFeature.tabularFigures()]))])),
          ]);
          return SingleChildScrollView(child:Padding(padding:EdgeInsets.symmetric(horizontal:pad),
            child:Column(children:[
              ConstrainedBox(constraints:BoxConstraints(minHeight:box.maxHeight),
                child:DefaultTextStyle(style:const TextStyle(fontFamily:'Kufi',
                  fontFamilyFallback:['Readex','Latin','Amiri'],color:ivory,
                  shadows:[Shadow(blurRadius:9,color:Colors.black)]),
                child:Column(mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[
                  Padding(padding:const EdgeInsets.only(top:8),child:header),
                  Padding(padding:const EdgeInsets.symmetric(vertical:16),child:hero),
                  Column(children:[
                    Row(children:[
                      TextButton(onPressed:location,style:TextButton.styleFrom(foregroundColor:ivory),
                        child:const Text('مواقيت اليوم')),
                      Expanded(child:GestureDetector(onTap:calendar,child:Text(dates,textAlign:TextAlign.end,
                        style:TextStyle(fontSize:14*scale,color:gold)))),
                    ]),
                    Row(children:[for(int i=0;i<(six?6:3);i++)cell(i)]),
                    if(!six)Row(children:[for(int i=3;i<6;i++)cell(i)]),
                    const Divider(height:1,color:Colors.white24),
                    Wrap(alignment:WrapAlignment.center,spacing:wide?24:0,children:[
                      for(final item in [
                        (Icons.explore_outlined,'القبلة',()=>push(c,QiblaPage(store:store))),
                        (Icons.calendar_month_outlined,'التقويم',calendar),
                        (Icons.menu_book_outlined,'متابعة القراءة',(){openQuranReader(c,store,()=>go(2));}),
                        (Icons.spa_outlined,'ورد اليوم',()=>go(2)),
                      ])TextButton.icon(onPressed:item.$3,icon:Icon(item.$1,size:18,color:gold),
                        label:Text(item.$2),style:TextButton.styleFrom(foregroundColor:ivory))
                    ]),
                  ])
                ]))),
              _TodayCards(store:store,day:day,go:go,wird:wirdSnapshot(store.data,day)),
              TextButton(onPressed:location,child:Text('${prayerMethods[s.method]} • ${s.custom?"إقامة مخصّصة":"إقامة تقديرية"}',
                style:const TextStyle(color:gold))),
            ])));
        })
      ]);
    });
  }
}
