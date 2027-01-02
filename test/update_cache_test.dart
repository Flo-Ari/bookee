@TestOn('vm')
library;

import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bookee/infrastructure/update_manifest.dart';
import 'package:bookee/infrastructure/update_cache.dart';

UpdateManifest manifest(int code,List<int> bytes)=>UpdateManifest(tag:'v0.1.$code',version:'0.1.$code',versionCode:code,
  asset:'bookee.apk',sha256:sha256.convert(bytes).toString(),size:bytes.length,notes:'');

void main(){
  test('persist verified package, reuse without network, reject corrupted replacement and stale versions',()async{
    final dir=await Directory.systemTemp.createTemp('bookee-cache-test');
    final data=[1,2,3,4],m=manifest(2,data);
    try{
      final cache=UpdateCache(Directory('${dir.path}/updates'),ios:false);
      var downloads=0;
      Future<Stream<List<int>>> fetch()async{downloads++;return Stream.value(data);}
      await cache.save(m,installedCode:1,download:fetch);
      final reopened=UpdateCache(cache.folder,ios:false);
      expect((await reopened.read(1))?.versionCode,2);
      await reopened.save(m,installedCode:1,download:fetch);
      expect(downloads,1);
      final bad=manifest(3,[1,2,3,5]);
      await expectLater(reopened.save(bad,installedCode:1,download:fetch),throwsStateError);
      expect((await reopened.read(1))?.versionCode,2);
      expect(await reopened.package(m).readAsBytes(),data);
      expect(await reopened.read(2),isNull);
      expect(await reopened.folder.exists(),false);
    }finally{await dir.delete(recursive:true);}
  });
  test('tampered package is not returned as installable',()async{
    final dir=await Directory.systemTemp.createTemp('bookee-cache-tamper');
    try{
      final cache=UpdateCache(Directory('${dir.path}/updates'),ios:false);
      final m=manifest(2,[1,2]);
      await cache.save(m,installedCode:1,download:()async=>Stream.value([1,2]));
      await cache.package(m).writeAsBytes([2,1]);
      expect(await cache.read(1),isNull);
    }finally{await dir.delete(recursive:true);}
  });
}
