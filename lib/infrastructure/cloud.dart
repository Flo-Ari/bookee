import 'dart:async';
import 'dart:convert';
import 'dart:math';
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
  static Future<Uint8List> readBackupBytes(Stream<List<int>> stream,{int? contentLength,int limit=_maxSize})async{
    if((contentLength??0)>limit)throw StateError('备份响应过大');
    final bytes=BytesBuilder(copy:false);
    await for(final chunk in stream.timeout(const Duration(seconds:45))){
      if(bytes.length+chunk.length>limit)throw StateError('备份响应过大');
      bytes.add(chunk);
    }
    if(bytes.length==0||(contentLength!=null&&bytes.length!=contentLength))throw StateError('备份不完整');
    return bytes.takeBytes();
  }
}

class BackupRecord {
  const BackupRecord(this.id,this.etag,this.modifiedAt);
  final String id,etag;
  final DateTime modifiedAt;

  factory BackupRecord.fromJson(Map<String,dynamic> value)=>BackupRecord(
    value['id'] as String,value['etag'] as String,DateTime.parse(value['modifiedAt'] as String),
  );
}

abstract interface class CloudArchive {
  Future<List<BackupRecord>> list();
  Future<BackupRecord> save(Uint8List bytes,{BackupRecord? existing});
  Future<Uint8List> restore(BackupRecord record);
}

class WorkerCloudArchive implements CloudArchive {
  const WorkerCloudArchive();

  static String _operationId(){
    final random=Random.secure();
    return List.generate(16,(_)=>random.nextInt(256).toRadixString(16).padLeft(2,'0')).join();
  }

  Future<T> _withConnection<T>(Future<T> Function(http.Client,Uri,String) run)async{
    final (url,token)=await CloudBackup.config();
    if(url.isEmpty||token.isEmpty)throw StateError('请先配置云端备份');
    final client=http.Client();
    try{return await run(client,Uri.parse('$url/backups'),token);}
    finally{client.close();}
  }

  Future<http.StreamedResponse> _send(http.Client client,String method,Uri uri,String token,
      {Map<String,String> headers=const {},Uint8List? bytes}){
    final request=http.Request(method,uri)..followRedirects=false
      ..headers.addAll({'Authorization':'Bearer $token',...headers});
    if(bytes!=null)request.bodyBytes=bytes;
    return client.send(request).timeout(const Duration(seconds:45));
  }

  @override
  Future<List<BackupRecord>> list()=>_withConnection((client,uri,token)async{
    final result=<BackupRecord>[];
    final cursors=<String>{};
    String? cursor;
    do{
      final page=await _send(client,'GET',cursor==null?uri:uri.replace(queryParameters:{'cursor':cursor}),token);
      if(page.statusCode==404||page.statusCode==405)throw UnsupportedError(
        '当前连接未提供备份列表，无法更新已有备份。请核对连接地址并升级 Cloudflare Worker。已有旧版快照可通过「恢复旧版最新备份」读取。',
      );
      if(page.statusCode==401||page.statusCode==403)throw StateError('云备份连接未授权，请在「配置连接」中核对地址和令牌');
      if(page.statusCode!=200)throw StateError('读取备份列表失败（HTTP ${page.statusCode}）');
      final bytes=await CloudBackup.readBackupBytes(page.stream,contentLength:page.contentLength);
      final body=jsonDecode(utf8.decode(bytes)) as Map<String,dynamic>;
      result.addAll((body['items'] as List).map((item)=>BackupRecord.fromJson(item as Map<String,dynamic>)));
      cursor=body['cursor'] as String?;
      if(cursor!=null&&!cursors.add(cursor))throw const FormatException('备份列表分页无效');
    }while(cursor!=null);
    return result..sort((a,b)=>b.modifiedAt.compareTo(a.modifiedAt));
  });

  @override
  Future<BackupRecord> save(Uint8List bytes,{BackupRecord? existing})=>_withConnection((client,uri,token)async{
    if(bytes.isEmpty||bytes.length>CloudBackup._maxSize)throw StateError('备份文件为空或超过20 MB');
    final operation=_operationId();
    final id=existing?.id??'b-$operation';
    final item=uri.replace(pathSegments:[...uri.pathSegments,id]);
    final headers={
      'Content-Type':'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      'X-Backup-Operation':operation,
      if(existing==null)'If-None-Match':'*' else 'If-Match':existing.etag,
    };
    for(var attempt=0;;attempt++){
      try{
        final response=await _send(client,'PUT',item,token,headers:headers,bytes:bytes);
        if(response.statusCode==412)throw StateError('备份已变更，请重新打开列表并选择');
        if(response.statusCode==404||response.statusCode==405)throw StateError('找不到备份或当前 Worker 不支持此操作，请重新打开备份列表并检查连接');
        if(response.statusCode!=(existing==null?201:200))throw StateError('保存备份失败（HTTP ${response.statusCode}）');
        return await _readReceipt(response,id,bytes.length);
      }on TimeoutException{if(attempt!=0)rethrow;}
      on http.ClientException{if(attempt!=0)rethrow;}
    }
  });

  Future<BackupRecord> _readReceipt(http.StreamedResponse response,String expectedId,int size)async{
    try{
      final body=await CloudBackup.readBackupBytes(response.stream,contentLength:response.contentLength,limit:32768);
      final value=jsonDecode(utf8.decode(body)) as Map<String,dynamic>;
      final record=BackupRecord.fromJson(value);
      if(record.id!=expectedId||value['size']!=size||!RegExp(r'^"[0-9a-f]{32}"$',caseSensitive:false).hasMatch(record.etag)){
        throw const FormatException();
      }
      return record;
    }on TimeoutException{
      rethrow;
    }on http.ClientException{
      rethrow;
    }catch(_){
      final suffix=expectedId.substring(max(0,expectedId.length-6));
      throw StateError('服务响应无法确认备份 $suffix，请重新打开备份列表核对后再操作');
    }
  }

  @override
  Future<Uint8List> restore(BackupRecord record)=>_withConnection((client,uri,token)async{
    final response=await _send(client,'GET',uri.replace(pathSegments:[...uri.pathSegments,record.id]),token);
    if(response.statusCode!=200)throw StateError('下载失败（HTTP ${response.statusCode}）');
    if(response.headers['etag']!=record.etag)throw StateError('备份已变更，请重新打开列表并选择');
    return CloudBackup.readBackupBytes(response.stream,contentLength:response.contentLength);
  });
}
