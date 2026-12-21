import 'dart:async';
import 'dart:io';
import 'dart:ui';
import 'package:share_plus/share_plus.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;
import 'package:bookee/infrastructure/github_update.dart';
import 'package:bookee/infrastructure/update_manifest.dart';
import 'update_cache.dart';

class AppUpdater {
  static bool get isIOS=>Platform.isIOS;
  static const channel=MethodChannel('pocket_ledger/installer');
  static Future<int> installedCode() async=>int.tryParse((await PackageInfo.fromPlatform()).buildNumber)??0;
  static Future<String> installedVersion() async=>(await PackageInfo.fromPlatform()).version;
  static Future<UpdateManifest?> check() async {
    if(!Platform.isAndroid&&!Platform.isIOS)throw UnsupportedError('当前平台不支持更新');
    final client=http.Client();
    try{
      final result=await GithubUpdate(client).latest(ios:isIOS);
      return result?.$1;
    }on TimeoutException{throw StateError('连接更新源超时，请重试');}
    on http.ClientException{throw StateError('无法连接更新源，请检查网络');}
    on SocketException{throw StateError('无法连接更新源，请检查网络');}
    finally{client.close();}
  }
  static bool get supported=>Platform.isAndroid||Platform.isIOS;
  static Future<UpdateCache> _cache()async=>UpdateCache(
    Directory(p.join((await getApplicationSupportDirectory()).path,'updates')),ios:isIOS);
  static Future<UpdateManifest?> cached()async{
    if(!supported)return null;
    return (await _cache()).read(await installedCode());
  }
  static Future<void> clearCache()async{if(supported)await (await _cache()).clear();}
  static Future<void> cacheUpdate(UpdateManifest manifest,{void Function(double)? onProgress})async{
    if(!supported)throw UnsupportedError('当前平台不支持更新');
    final cache=await _cache(),client=http.Client();
    try{
      await cache.save(manifest,installedCode:await installedCode(),onProgress:onProgress,download:()async{
        final response=await GithubUpdate(client).asset(manifest.tag,manifest.asset);
        if(response.statusCode!=200)throw StateError('下载失败（HTTP ${response.statusCode}）');
        if(response.contentLength!=null&&response.contentLength!=manifest.size)throw StateError('安装包长度不匹配');
        return response.stream;
      });
    }finally{client.close();}
  }
  static Future<String> installCached({Rect? shareOrigin})async{
    if(!supported)throw UnsupportedError('当前平台不支持安装');
    final cache=await _cache(),manifest=await cache.read(await installedCode());
    if(manifest==null)throw StateError('缓存不存在、已过期或校验失败，请重新检查更新');
    final file=cache.package(manifest);
    if(isIOS){
      final result=await Share.shareXFiles([XFile(file.path,mimeType:'application/octet-stream')],sharePositionOrigin:shareOrigin);
      return result.status==ShareResultStatus.dismissed?'cancelled':'ios_shared';
    }
    final status=await channel.invokeMethod<String>('installApk',{'path':file.path});
    return status??'unknown';
  }
}
