import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:home_widget/home_widget.dart';
import '../windows/host.dart';
import '../storage/store.dart';
import '../prayer/prayer.dart';
import '../quran/quran.dart';

typedef Json = Map<String, dynamic>;

class Alerts extends ChangeNotifier {
  Alerts(this.store);
  final SakinahStore store;
  final plugin = FlutterLocalNotificationsPlugin();
  bool get apple => Platform.isIOS || Platform.isMacOS;
  bool get windows => Platform.isWindows;
  Map<String, Json> get prayerAlerts =>
      WindowsHost.prayerAlerts(store.data['windowsPrayerAlerts']);
  Json get mediaOptions => WindowsHost.mediaOptions(store.data['windowsMedia']);

  Future<void> changeMedia(Json delta) async {
    await store.patch({'windowsMedia': {...mediaOptions, ...delta}});
    await apply();
  }

  bool get supported => apple || Platform.isAndroid || Platform.isWindows;
  Json status = {};
  String feedback = '';
  String widgetMessage = '';
  bool busy = false;
  bool initialized = false;
  Timer? timer;
  Future<void> queue = Future.value();
  String previous = '', widgetPrevious = '';
  Future<Json> call(String method, [Object? payload]) async {
    if (Platform.isWindows) return WindowsHost().call(method, payload);
    if (!supported) throw UnsupportedError('platform');
    final value = await MethodChannel('sakinah/${apple ? "apple" : "android"}')
        .invokeMethod<dynamic>(
          method,
          payload == null ? null : jsonEncode(payload),
        );
    if (value == null || value == '') return {};
    final v = value is String ? jsonDecode(value) : value;
    return v is Map ? Json.from(v) : {'saved': v == true};
  }

  Future<void> start() async {
    if (!supported || store.locked) return;
    // Catch user edits even if the native legacy lookup is still in flight.
    if (windows) store.addListener(changed);
    if (apple) {
      try {
        await init();
      } catch (_) {
        feedback = 'تعذّر تهيئة إشعارات النظام';
      }
    }
    if (!store.migratedLegacy) {
      try {
        final legacy = await call(
          'legacy',
        ).timeout(const Duration(seconds: 20));
        if (legacy.isNotEmpty) await store.migrateLegacy(jsonEncode(legacy));
      } catch (_) {
        feedback = 'تعذّر استيراد الإعدادات القديمة. لم نغيّر جدول الجهاز.';
        notifyListeners();
      }
    }
    if (!windows) store.addListener(changed);
    changed();
  }

  Future<void> init() async {
    if (initialized || Platform.isWindows) return;
    const darwin = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestSoundPermission: false,
      requestBadgePermission: false,
    );
    await plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('moon'),
        iOS: darwin,
        macOS: darwin,
      ),
    );
    initialized = true;
  }

  Future<void> permissions() async {
    await init();
    if (Platform.isAndroid)
      await plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.requestNotificationsPermission();
    if (Platform.isIOS)
      await plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >()
          ?.requestPermissions(alert: true, sound: true, badge: true);
    if (Platform.isMacOS)
      await plugin
          .resolvePlatformSpecificImplementation<
            MacOSFlutterLocalNotificationsPlugin
          >()
          ?.requestPermissions(alert: true, sound: true, badge: true);
  }

  void changed() {
    timer?.cancel();
    timer = Timer(const Duration(milliseconds: 450), () => apply());
  }

  /// A Windows close request may arrive before the debounce timer fires.
  /// Drain the existing queue first and retain normal payload deduplication.
  Future<void> prepareExit() async {
    // Start the disk write before waiting on the helper. apply() already
    // serializes itself behind any in-flight changes.
    final saving = store.flush();
    if (timer?.isActive == true) {
      timer!.cancel();
      await apply();
    } else {
      await queue;
    }
    await saving;
    // Applying an updated schedule can itself persist hadAlerts.
    await store.flush();
  }

  Future<void> apply({bool force = false, bool ask = false}) => queue = queue
      .then((_) async {
        // Inaccessible/newer profiles contain no usable settings. Never
        // replace an existing OS schedule or widget with the default values.
        if (!supported || store.locked) return;
        final d = store.data,
            s = PrayerSettings.fromJson(d),
            now = DateTime.now();
        final engine = PrayerEngine(s), rules = s.androidRules();
        final day = engine.timeline(now).day;
        final custom = windows ? prayerAlerts : null;
        final key = jsonEncode([
          rules,
          custom,
          if (windows) mediaOptions,
          day.toIso8601String(),
          now.timeZoneOffset.inMinutes,
        ]);
        final wird = wirdSnapshot(d, day);
        final wk = jsonEncode([
          s.toJson(),
          wird,
          d['showWidget'],
          d['showWird'],
          d['opacity'],
          d['alwaysOnTop'],
          day.toIso8601String(),
        ]);
        if (!ask && !force && previous == key && widgetPrevious == wk) return;
        if (ask || force || previous != key) {
          // If a forced refresh fails, the next pass must retry, even if the
          // previous successful schedule used the exact same options.
          previous = '';
          busy = true;
          notifyListeners();
          try {
            if (ask && rules.isNotEmpty) await permissions();
            // Reading an active old Windows schedule must not silently create
            // a second delivery service. Leave the previous install untouched.
            if (windows && rules.isNotEmpty && d['hadAlerts'] != true) {
              final check = await call('status');
              if (check['legacyActive'] == true) {
                status = check;
                feedback =
                    'ما زالت تنبيهات الإصدار السابق مفعّلة. أوقفها من هناك ثم حدّث الجدول هنا.';
                throw const _LegacyActive();
              }
            }
            // Sending an empty schedule also cancels native test alarms.
            // Clear once on opt-out, not on every resume or cold start.
            final shouldSchedule =
                rules.isNotEmpty ||
                d['hadAlerts'] == true ||
                (d['alertsEdited'] == true && d['hadAlerts'] == null);
            status = shouldSchedule
                ? await call(
                    'schedule',
                    Platform.isAndroid
                        ? rules
                        : apple
                        ? {
                            'zone': s.city.zone,
                            'daily': s.dailyRules(),
                            'events': engine.plan(now),
                          }
                        : {
                            'rules': rules,
                            'settings': s.toJson(),
                            'windowsPrayerAlerts': custom,
                            'windowsMedia': mediaOptions,
                          },
                  )
                : await call('status');
            final noPending = rules.isNotEmpty &&
                (status['count'] == 0 ||
                    (status['count'] == null && status['next'] == 0));
            if (!shouldSchedule || status['saved'] == true) {
              // A permission change is checked on resume. Avoid clearing an
              // intentionally empty selection or prompting every minute.
              if (!noPending || s.selected.isEmpty || status['allowed'] == false) {
                previous = key;
              }
              if (shouldSchedule && d['hadAlerts'] != (rules.isNotEmpty))
                await store.patch({'hadAlerts': rules.isNotEmpty});
            }
            feedback = shouldSchedule
                ? (status['permissionUnknown'] == true
                      ? (status['saved'] == true ? 'تم حفظ المواعيد، وتعذّر التحقق من الإذن' : 'تعذّر التحقق من الإذن والجدولة')
                      : rules.isNotEmpty && status['allowed'] == false
                      ? 'فعّل إذن الإشعارات من النظام'
                      : status['saved'] != true
                      ? 'حُفظ الاختيار في التطبيق ولم يؤكد النظام الجدولة'
                      : rules.isEmpty
                      ? 'أُوقف جدول التنبيهات'
                      : noPending
                      ? 'لم يُسجّل موعد قادم. راجع اختيار الصلوات والموقع.'
                      : 'أكّد النظام حفظ الجدول')
                : ask
                ? 'اختر نوع تنبيه أولًا. تحديد الصلوات وحده لا يفعّل التنبيه.'
                : '';
          } on _LegacyActive {
            previous = key;
          } catch (_) {
            feedback = 'لم يؤكد الجهاز جدولة التنبيهات. أعد المحاولة.';
            previous = '';
          } finally {
            busy = false;
            notifyListeners();
          }
        }
        if (force || wk != widgetPrevious) {
          try {
            final snap = {
              ...engine.widgetData(now, days: apple ? 30 : 3),
              'wird': wird,
              'showWird': d['showWird'] != false,
              'showWidget': d['showWidget'] == true,
              'opacity': d['opacity'] ?? .9,
              'alwaysOnTop': d['alwaysOnTop'] == true,
              if (Platform.isWindows) 'settings': s.toJson(),
              if (Platform.isAndroid)
                'renewal': s.androidRules(includeLocation: true).last,
            };
            if (Platform.isIOS || Platform.isAndroid) {
              if (Platform.isIOS)
                await HomeWidget.setAppGroupId('group.app.privateathkar.daily');
              await HomeWidget.saveWidgetData<String>(
                'widgetSnapshot',
                jsonEncode(snap),
              );
            }
            final reply = await call('widget', snap);
            if (reply['saved'] == false) throw StateError('widget');
            widgetPrevious = wk;
            widgetMessage = '';
          } catch (_) {
            widgetMessage = 'تعذّر تحديث الودجت على هذا الجهاز';
          }
          notifyListeners();
        }
      })
      .catchError((Object e) {
        feedback = 'تعذّر تجهيز الجدول';
        notifyListeners();
      });
  Future<void> action(
    String method, {
    bool immediate = false,
    String? previewPrayer,
    String? previewSound,
  }) async {
    try {
      final s = PrayerSettings.fromJson(store.data);
      if (method == 'test') {
        await permissions();
        if (apple) {
          status = await call('status');
          if (status['allowed'] != true) {
            feedback = 'تعذّر الاختبار. فعّل الإشعارات من إعدادات النظام.';
            notifyListeners();
            return;
          }
          bool voice = false;
          if (s.sound == 'voice')
            voice = (await call('prepareVoice'))['voiceReady'] == true;
          if (!immediate) {
            status = await call('probe', {'sound':s.sound, 'beforeSound':s.beforeSound});
            feedback = status['probeSaved'] == true
                ? 'تأكد تسجيل الموعدين. أغلق التطبيق وانتظر دقيقة ثم دقيقتين.'
                : 'لم يؤكد النظام حفظ الاختبار';
            notifyListeners();
            return;
          }
          final details = DarwinNotificationDetails(
            presentSound: s.sound != 'silent',
            presentBanner: true,
            presentAlert: true,
            sound: s.sound == 'adhan'
                ? 'sakinah_adhan.wav'
                : voice
                ? 'sakinah_voice.caf'
                : null,
          );
          await plugin.show(
            id: 916001,
            title: 'سَكِينة • اختبار',
            body: 'حان الآن وقت صلاة العصر',
            notificationDetails: NotificationDetails(
              iOS: details,
              macOS: details,
            ),
          );
          feedback = s.sound == 'voice' && !voice
              ? 'الصوت العربي غير متاح. طُلب صوت النظام'
              : 'أُرسل طلب الاختبار إلى النظام';
        } else {
          final result = await call('test', {
            'sound': previewSound ?? s.sound,
            if (windows) 'windowsMedia': mediaOptions,
            'prayer': previewPrayer ?? 'asr',
            'settings': s.toJson(),
            'title': 'حان الآن وقت صلاة العصر',
            'clock': PrayerEngine(s).clock(DateTime.now()),
            'delaySeconds': immediate ? 0 : 60,
            'immediate': immediate,
            'pair': !immediate,
          });
          status = {...status, ...result}..remove('message');
          final message = result['message'];
          feedback = message is String && message.trim().isNotEmpty
              ? message
              : result['allowed'] == false
              ? 'إشعارات النظام غير مسموحة'
              : immediate
              ? 'طُلب تشغيل الاختبار'
              : 'طُلب اختبار بعد دقيقة ودقيقتين';
        }
      } else if (windows && method == 'previewAudio') {
        final result = await call(method, {
          'settings': s.toJson(),
          'windowsMedia': mediaOptions,
          'sound': previewSound,
          'prayer': previewPrayer,
        });
        feedback = result['message'] ?? 'تعذّر بدء المعاينة.';
      } else {
        final result = await call(method);
        if (windows && result['saved'] == true &&
            (method == 'chooseVoice' || method == 'resetVoice')) {
          // A missing recording may have fallen back to the system sound.
          await apply(force: true);
        } else {
          feedback = result['message'] ?? result['error'] ?? '';
        }
      }
    } catch (_) {
      feedback = 'تعذّر تنفيذ الطلب. راجع أذونات النظام.';
    }
    notifyListeners();
  }

  @override
  void dispose() {
    timer?.cancel();
    store.removeListener(changed);
    super.dispose();
  }
}

class _LegacyActive implements Exception {
  const _LegacyActive();
}
