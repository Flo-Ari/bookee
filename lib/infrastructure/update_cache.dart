import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart' as crypto;
import 'package:path/path.dart' as p;
import 'update_manifest.dart';

/// Stores one verified package and its manifest under app-private support
/// storage. New downloads are staged before replacing the active pointer.
class UpdateCache {
  final Directory folder;
  final bool ios;
  UpdateCache(this.folder,{required this.ios});
  File get metadata=>File(p.join(folder.path,'manifest.json'));
  File package(UpdateManifest m)=>File(p.join(folder.path,'bookee-${m.versionCode}-${m.sha256}.${ios?'ipa':'apk'}'));
  static Future<bool> validFile(File f,UpdateManifest m)async{
    if(!await f.exists()||await f.length()!=m.size)return false;
    return (await crypto.sha256.bind(f.openRead()).first).toString()==m.sha256;
  }
  Future<UpdateManifest?> read(int installedCode)async{
    if(!await metadata.exists())return null;
    try{
      if(await metadata.length()>32768)return null;
      final m=UpdateManifest.fromJson(jsonDecode(await metadata.readAsString()) as Map<String,dynamic>,ios:ios);
      if(!m.newerThan(installedCode)){await clear();return null;}
      return await validFile(package(m),m)?m:null;
    }on FormatException{return null;}on TypeError{return null;}on FileSystemException{return null;}
  }
  Future<void> clear()async{
    if(await folder.exists())await folder.delete(recursive:true);
  }
  Future<void> save(UpdateManifest manifest,{required int installedCode,
    required Future<Stream<List<int>>> Function() download,void Function(double)? onProgress})async{
    final m=UpdateManifest.fromJson(manifest.toJson(),ios:ios);
    if(!m.newerThan(installedCode))throw StateError('版本号未增加，拒绝缓存');
    await folder.create(recursive:true);
    final file=package(m),staging=File('${file.path}.part'),pointer=File('${metadata.path}.part');
    IOSink? sink;
    try{
      if(!await validFile(file,m)){
        final stream=await download();
        sink=staging.openWrite();var length=0;
        await for(final chunk in stream.timeout(const Duration(seconds:60))){
          length+=chunk.length;
          if(length>m.size)throw StateError('安装包长度超出清单');
          sink.add(chunk);onProgress?.call(length/m.size);
        }
        await sink.close();sink=null;
        if(!await validFile(staging,m))throw StateError('安装包下载不完整或校验失败');
        await staging.rename(file.path);
      }
      await pointer.writeAsString(jsonEncode(m.toJson()),flush:true);
      await pointer.rename(metadata.path);
      onProgress?.call(1);
      // Keep only the selected package, without deleting a previously valid
      // version if downloading the replacement failed.
      try{
        await for(final other in folder.list()){
          if(other is File&&other.path!=file.path&&other.path!=metadata.path&&p.basename(other.path).startsWith('bookee-'))await other.delete();
        }
      }on FileSystemException{/* harmless stale cache; active pointer is valid */}
    }finally{
      if(sink!=null)await sink.close();
      if(await staging.exists())await staging.delete();
      if(await pointer.exists())await pointer.delete();
    }
  }
}
