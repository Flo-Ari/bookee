import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class CloudBackup {
  static const _store=FlutterSecureStorage();
  static const _maxSize=20*1024*1024;
  static Future<(String,String)> config() async => (
    await _store.read(key:'backup_url')??'',
    await _store.read(key:'backup_token')??'',
  );
  static Future<void> configure(String url,String token) async {
    final uri=Uri.tryParse(url.trim());
    if(uri==null||uri.scheme!='https'||uri.host.isEmpty||uri.userInfo.isNotEmpty||uri.hasQuery||uri.hasFragment) {
      throw const FormatException('请输入不含查询参数的 HTTPS Worker 地址');
    }
    if(token.trim().length<32) throw const FormatException('令牌至少32字符');
    await _store.write(key:'backup_url',value:url.trim().replaceFirst(RegExp(r'/+$'),''));
    await _store.write(key:'backup_token',value:token.trim());
  }
  static Future<(Uri,String)> _request() async {
    final (url,token)=await config();
    if(url.isEmpty||token.isEmpty) throw StateError('请先配置云端备份');
    return (Uri.parse('$url/backup'),token);
  }
  static Future<void> upload(Uint8List bytes) async {
    if(bytes.isEmpty||bytes.length>_maxSize)throw StateError('备份文件为空或超过20 MB');
    final (url,token)=await _request();
    final client=http.Client();
    try{
      final request=http.Request('PUT',url)..followRedirects=false
        ..headers.addAll({'Authorization':'Bearer $token','Content-Type':'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'})
        ..bodyBytes=bytes;
      final response=await client.send(request).timeout(const Duration(seconds:45));
      if(response.statusCode!=201)throw StateError('上传失败（HTTP ${response.statusCode}）');
    }finally{client.close();}
  }
  static Future<Uint8List> download() async {
    final (url,token)=await _request();
    final client=http.Client();
    try{
      final request=http.Request('GET',url)..followRedirects=false..headers['Authorization']='Bearer $token';
      final response=await client.send(request).timeout(const Duration(seconds:45));
      if(response.statusCode!=200)throw StateError('下载失败（HTTP ${response.statusCode}）');
      return await readBackupBytes(response.stream,contentLength:response.contentLength);
    }finally{client.close();}
  }
  static Future<Uint8List> readBackupBytes(Stream<List<int>> stream,{int? contentLength})async{
    if((contentLength??0)>_maxSize)throw StateError('备份超过20 MB');
    final bytes=BytesBuilder(copy:false);
    await for(final chunk in stream.timeout(const Duration(seconds:45))){
      if(bytes.length+chunk.length>_maxSize)throw StateError('备份超过20 MB');
      bytes.add(chunk);
    }
    if(bytes.length==0||(contentLength!=null&&bytes.length!=contentLength))throw StateError('备份不完整');
    return bytes.takeBytes();
  }
}
