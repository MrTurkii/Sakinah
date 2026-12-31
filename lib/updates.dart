part of 'main.dart';

const releaseChannel = String.fromEnvironment('SAKINAH_CHANNEL', defaultValue: 'beta');
String channelLabel() => releaseChannel == 'stable' ? 'مستقر' : 'تجريبي';

const releaseFeed = 'https://raw.githubusercontent.com/MrTurkii/Sakinah/main/releases.json';
const _downloads = {
  'beta/windows': 'https://sakinah-windows-beta.hospitablelime4.chatgpt.site/download/windows',
  'beta/android': 'https://sakinah-beta-android.hospitablelime4.chatgpt.site/',
  'stable/windows': 'https://sakinah.hospitablelime4.chatgpt.site/download/windows',
  'stable/android': 'https://athkari-android-download-6a0a56.hospitablelime4.chatgpt.site/',
};

bool newer(String version, {required String current}) {
  final valid = RegExp(r'^\d{1,5}\.\d{1,5}\.\d{1,5}$');
  if (!valid.hasMatch(version) || !valid.hasMatch(current)) return false;
  final a = version.split('.'), b = current.split('.');
  for (int i = 0; i < 3; i++) {
    final diff = int.parse(a[i]) - int.parse(b[i]);
    if (diff != 0) return diff > 0;
  }
  return false;
}

typedef Release = ({String version, String notes, Uri url});
Release? readRelease(dynamic feed, String platform, String channel) {
  if (feed is! Map || feed['schema'] != 1 ||
      !const ['beta','stable'].contains(channel) ||
      !const ['ios','android','windows','macos'].contains(platform)) {
    throw const FormatException();
  }
  final entries = feed[channel];
  if (entries is! Map || !entries.containsKey(platform)) throw const FormatException();
  final entry = entries[platform];
  if (entry == null) return null;
  final v = entry['version'] as String;
  final notes = entry['notes'] as String;
  final link = entry['url'] as String;
  final fixed = _downloads['$channel/$platform'];
  final suffix = {'ios':'ipa','android':'apk','windows':'exe','macos':'dmg'}[platform];
  final tag = 'https://github.com/MrTurkii/Sakinah/releases/download/$channel-$v/Sakinah-$v.$suffix';
  final privateIPA = platform == 'ios' && channel == 'beta' &&
      RegExp(r'^https://github\.com/MrTurkii/Sakinah-Flutter/actions/runs/\d+/artifacts/\d+$').hasMatch(link);
  if (!newer(v,current:'0.0.0') || notes.trim().isEmpty || notes.length > 1200 ||
      (link != fixed && link != tag && !privateIPA)) throw const FormatException();
  return (version:v, notes:notes, url:Uri.parse(link));
}

Future<Release?> fetchRelease(String platform) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
  try {
    return await (() async {
      final req = await client.getUrl(Uri.parse(releaseFeed));
      req.followRedirects = false;
      req.headers.set('Cache-Control', 'no-cache');
      final res = await req.close();
      if (res.statusCode != 200) throw const FormatException();
      final bytes = <int>[];
      await for (final part in res) {
        if (bytes.length + part.length > 32768) throw const FormatException();
        bytes.addAll(part);
      }
      return readRelease(jsonDecode(utf8.decode(bytes)), platform, releaseChannel);
    })().timeout(const Duration(seconds: 12));
  } finally {
    client.close(force:true);
  }
}

bool deferred(Map data, String key, int now) =>
    data['laterRelease'] == key && data['laterUntil'] is int && data['laterUntil'] > now;

Future<Release?>? _pendingRelease;
bool _manualCheck = false;

Future<void> checkUpdate(BuildContext context, SakinahStore store,
    {bool automatic = false}) async {
  final os = Platform.operatingSystem;
  if (automatic && !const ['ios','android','windows','macos'].contains(os)) return;
  if (_manualCheck) return;
  if (!automatic) _manualCheck = true;
  try {
    String current = '1.7.1';
    String message;
    Release? offer;
    try {
      final info = await PackageInfo.fromPlatform();
      final match = RegExp(r'^(\d+\.\d+\.\d+)(?:[.+]\d+)?$').firstMatch(info.version);
      if (match == null) throw const FormatException();
      current = match[1]!;
      final request = _pendingRelease ??= fetchRelease(os);
      Release? latest;
      try {
        latest = await request;
      } finally {
        if (identical(request,_pendingRelease)) _pendingRelease = null;
      }
      if (latest == null) {
        message = 'لا يوجد إصدار منشور لهذا الجهاز في هذه القناة.';
      } else {
        message = 'آخر إصدار متاح ${latest.version}\n\n${latest.notes}';
        if (newer(latest.version,current:current)) {
          offer = latest;
          message += Platform.isIOS
              ? '\n\nيتطلب ملف IPA توقيعًا بنفس الحساب والمعرّف قبل التثبيت. قد يتطلب التحميل حساب GitHub.'
              : '\n\nثبّت التحديث فوق النسخة الحالية دون حذفها. إذا رُفض التحديث فلا تحذف التطبيق.';
        } else {
          message = 'لا يوجد تحديث أحدث.\n$message';
        }
      }
    } catch (_) {
      message = 'تعذّر التحقق من التحديثات. تحقق من الاتصال وحاول مجددًا.';
    }
    if (!context.mounted) return;
    final key = '$os/$releaseChannel/${offer?.version}';
    if (automatic && (_manualCheck || offer == null || store.data['autoUpdates'] == false ||
        ModalRoute.of(context)?.isCurrent != true ||
        deferred(store.data,key,DateTime.now().millisecondsSinceEpoch))) return;
    final download = offer?.url;
    final action = await showDialog<String>(
      context:context,
      builder:(c)=>AlertDialog(
        title:Text(download == null ? 'تحديث سَكِينة' : 'يتوفر تحديث جديد'),
        scrollable:true,
        content:Text('الإصدار الحالي $current • ${channelLabel()}\n$message'),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(c,'later'),
            child:Text(download == null ? 'إغلاق' : 'ذكّرني لاحقًا')),
          if(download != null)
            FilledButton(onPressed:()=>Navigator.pop(c,'download'),child:const Text('تحميل التحديث')),
        ],
      ),
    );
    if (download == null || !context.mounted) return;
    if (action != 'download') {
      await store.patch({'laterRelease':key,'laterUntil':DateTime.now()
          .add(const Duration(days:1)).millisecondsSinceEpoch});
      return;
    }
    try {
      if (await launchUrl(download,mode:LaunchMode.externalApplication)) return;
    } catch (_) {}
    if(context.mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content:Text('تعذّر فتح رابط التحميل')));
  } finally {
    if (!automatic) _manualCheck = false;
  }
}
