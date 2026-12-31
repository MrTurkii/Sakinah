part of 'quran.dart';

/// Only app-owned, atomically completed MP3s are eligible for offline playback.
class RecitationFiles {
  final Directory base;
  RecitationFiles(this.base);
  final _files = <(QuranReciter,int),File>{};
  File? lookup(QuranReciter r, int n) => _files[(r,n)];
  Directory folder(QuranReciter r) => Directory('${base.path}/${r.name}');

  Future<void> index() async {
    for (final r in QuranReciter.values) {
      final dir = folder(r);
      if (!await dir.exists()) continue;
      await for (final entry in dir.list(followLinks:false)) {
        if (entry is! File) continue;
        final match = RegExp(r'^(\d{1,4})\.mp3$').firstMatch(entry.uri.pathSegments.last);
        if (match == null) continue;
        final n = int.parse(match[1]!);
        if (n > 0 && n <= 6236 && await entry.length() >= 1024) {
          _files[(r,n)] = entry;
        }
      }
    }
  }

  Future<void> remove(QuranReciter r,List<int> chapter) async {
    for (final n in chapter) {
      final f = lookup(r,n);
      if (f != null && await f.exists()) await f.delete();
      _files.remove((r,n));
    }
  }

  Future<void> save(QuranReciter r, int n, Stream<List<int>> content,
      int length, bool Function() cancelled) async {
    const limit = 16 * 1024 * 1024;
    if (n < 1 || n > 6236 || length > limit) throw const FormatException();
    final dir = await folder(r).create(recursive: true);
    final staging = await dir.createTemp('partial-');
    final partial = File('${staging.path}/$n.part');
    try {
      final out = await partial.open(mode:FileMode.write);
      var size = 0;
      final head = <int>[];
      try {
        await for (final block in content.timeout(const Duration(seconds:20))) {
          if (cancelled()) return;
          size += block.length;
          if (size > limit) throw const FormatException();
          if (head.length < 3) head.addAll(block.take(3-head.length));
          await out.writeFrom(block);
        }
      } finally {
        await out.close();
      }
      if (cancelled()) return;
      if (size < 1024 || (length >= 0 && length != size) ||
          !(head[0] == 0xff && (head[1] & 0xe0) == 0xe0 ||
            head[0] == 73 && head[1] == 68 && head[2] == 51)) {
        throw const FormatException('Incomplete MP3');
      }
      _files[(r,n)] = await partial.rename('${dir.path}/$n.mp3');
    } finally {
      await staging.delete(recursive:true);
    }
  }
}

class _DownloadPanel extends StatefulWidget {
  final RecitationFiles files;
  final QuranReciter voice;
  final Hafs book;
  final List<int> chapter;
  final VoidCallback stop;
  const _DownloadPanel(this.files,this.voice,this.book,this.chapter,this.stop,{super.key});
  @override
  State<_DownloadPanel> createState() => _Transfer();
}

class _Transfer extends State<_DownloadPanel> {
  HttpClient? client;
  bool busy = false, cancelled = false;
  String message = '';
  bool has(int n) => widget.files.lookup(widget.voice,n) != null;
  bool ready(int n) => has(n) || widget.voice.isLocal(widget.book,n);

  void cancel() {
    cancelled = true;
    client?.close(force:true);
  }

  @override
  void dispose() {
    cancel();
    super.dispose();
  }

  Future<void> download() async {
    if (busy) return;
    final http = HttpClient()..connectionTimeout = const Duration(seconds:15);
    client = http;
    setState(() {busy = true; cancelled = false; message='';});
    try {
      for (final n in widget.chapter) {
        if (!mounted || cancelled) break;
        if (ready(n)) continue;
        final url = widget.voice.sources(widget.book,n).whereType<UrlSource>().first.url;
        final req = await http.getUrl(Uri.parse(url)).timeout(const Duration(seconds:20));
        req.followRedirects = false;
        final res = await req.close().timeout(const Duration(seconds:20));
        if (res.statusCode != 200) throw const FormatException();
        await widget.files.save(widget.voice,n,res,res.contentLength,()=>cancelled);
        if (!mounted || cancelled) break;
        setState(() {});
      }
    } catch (_) {
      if (!cancelled) message = 'تعذّر الإكمال. تحقق من الاتصال والمساحة ثم استأنف.';
    } finally {
      http.close(force:true);
      client = null;
      if (mounted) setState(() {
        busy = false;
        if (cancelled) message='توقف التنزيل. الآيات المكتملة محفوظة.';
      });
    }
  }

  Future<void> remove() async {
    final ok = await showDialog<bool>(
      context:context,
      builder:(c)=>AlertDialog(
        title:const Text('حذف تلاوة السورة من الجهاز؟'),
        content:Text('${widget.voice.label} • ${widget.book.name(widget.chapter.first)}'),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(c),child:const Text('إلغاء')),
          TextButton(onPressed:()=>Navigator.pop(c,true),child:const Text('حذف')),
        ],
      ),
    );
    if (!mounted || ok != true) return;
    widget.stop();
    setState(() {busy=true;message='';});
    try {
      await widget.files.remove(widget.voice, widget.chapter);
    } catch (_) {
      message='تعذّر حذف بعض الملفات. أوقف الصوت وأعد المحاولة.';
    } finally {
      if (mounted) setState(() => busy=false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final done = widget.chapter.where(ready).length;
    final count = widget.chapter.length;
    final saved = widget.chapter.any(has);
    return Column(
      crossAxisAlignment:CrossAxisAlignment.stretch,
      children:[
        const SizedBox(height:14),
        LinearProgressIndicator(value:done/count),
        Text('متاح بلا إنترنت • $done من $count آية'),
        if (message.isNotEmpty) Text(message),
        Wrap(children:[
          if (client != null)
            TextButton(onPressed:cancel,child:const Text('إيقاف التنزيل'))
          else if (done < count)
            TextButton.icon(onPressed:busy?null:download,
              icon:const Icon(Icons.download_outlined),
              label:Text(saved?'استئناف تنزيل السورة':'تنزيل السورة')),
          if (saved && !busy)
            TextButton(onPressed:remove,child:const Text('حذف التنزيل')),
        ]),
        if (busy) const Text('أبقِ هذه النافذة مفتوحة حتى يكتمل التنزيل.'),
      ],
    );
  }
}
