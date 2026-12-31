import 'dart:io';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:sakinah/main.dart';

void main(){
  final feed = jsonDecode(File('metadata/releases.json').readAsStringSync());
  test('Each OS uses its own published channel',(){
    for(final os in ['android','windows','macos','ios']){
      for(final channel in ['beta','stable']){
        final item = readRelease(feed,os,channel);
        expect(item?.version,feed[channel][os]?['version']);
      }
    }
    expect(readRelease(feed,'windows','beta')!.url.host,contains('windows-beta'));
    expect(readRelease(feed,'windows','stable')!.version,'1.5.4');
    expect(newer('1.10.1',current:'1.9.9'),isTrue);
  });
  test('Untrusted installer links and malformed feeds are rejected',(){
    final copy = jsonDecode(jsonEncode(feed));
    copy['beta']['windows']['url'] = 'https://example.org/app.exe';
    expect(()=>readRelease(copy,'windows','beta'),throwsFormatException);
    expect(()=>readRelease(feed,'windows','test'),throwsFormatException);
    expect(()=>readRelease({},'ios','stable'),throwsFormatException);
  });
  test('Deferral expires and does not hide different updates',(){
    final data = {'laterRelease':'a','laterUntil':1000};
    expect(deferred(data,'a',999),true);
    expect(deferred(data,'b',999),false);
    expect(deferred(data,'a',1000),false);
  });
}
