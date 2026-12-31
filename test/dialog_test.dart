import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:sakinah/main.dart';
import 'package:sakinah/storage/store.dart';

class FakeRequest extends Fake implements HttpClientRequest {
  final headers = FakeHeaders();
  @override
  bool followRedirects = true;
  @override
  Future<HttpClientResponse> close() async => FakeResponse();
}
class FakeHeaders extends Fake implements HttpHeaders {
  @override
  void set(String name,Object value,{bool preserveHeaderCase=false}) {}
}
class FakeResponse extends Stream<List<int>> implements HttpClientResponse {
  @override
  int get statusCode => 200;
  @override
  StreamSubscription<List<int>> listen(void Function(List<int>)? f,
      {Function? onError,void Function()? onDone,bool? cancelOnError}) =>
      Stream.value(utf8.encode(File('metadata/releases.json').readAsStringSync())).listen(f,onDone:onDone);
  @override
  dynamic noSuchMethod(Invocation i)=>super.noSuchMethod(i);
}
class FakeClient extends Fake implements HttpClient {
  @override
  Duration? connectionTimeout;
  @override
  Future<HttpClientRequest> getUrl(Uri uri) async {
    if (uri.toString() != releaseFeed) throw StateError("Unexpected URL");
    return FakeRequest();
  }
  @override
  void close({bool force=false}) {}
}
void main(){
  testWidgets('Automatic update, snooze, manual override and retained preferences',(t) async {
    PackageInfo.setMockInitialValues(appName:'Sakinah',packageName:'app.privateathkar.daily',
       version:'1.6.1',buildNumber:'8',buildSignature:'');
    final s=SakinahStore.memory({'readAt':40});
    await t.pumpWidget(const MaterialApp(home:Scaffold(body:Text('home'))));
    final ctx=t.element(find.text('home'));
    await HttpOverrides.runZoned(() async {
      expect(Platform.operatingSystem,"windows");
      expect(ModalRoute.of(ctx)?.isCurrent,true);
      expect((await PackageInfo.fromPlatform()).version,"1.6.1");
      expect((await fetchRelease("windows"))?.version,"1.6.3");
      Future<void> open(bool auto) async {
        checkUpdate(ctx,s,automatic:auto);
        for(int i=0;i<8;i++){await t.pump(const Duration(milliseconds:100));}
        await t.pump();
        await t.pumpAndSettle();
      }
      await open(true);
      expect(find.text('تحميل التحديث'),findsOneWidget);
      await t.tap(find.text('ذكّرني لاحقًا'));
      await t.pumpAndSettle();
      await open(true);
      expect(find.text('تحميل التحديث'),findsNothing);
      await open(false);
      expect(find.text('تحميل التحديث'),findsOneWidget);
      await t.tap(find.text('ذكّرني لاحقًا'));
      await t.pumpAndSettle();
      expect(s.data['readAt'],40);
    },createHttpClient:(_)=>FakeClient());
    s.dispose();
  }, skip: !Platform.isWindows);
}
