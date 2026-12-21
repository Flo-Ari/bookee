import 'dart:typed_data';
import 'package:flutter/services.dart';
import '../domain/cloud_selection.dart';

/// Native Android handoff. It is not an OAuth API and cannot attest to remote upload.
class DriveBackup {
  static const channel=MethodChannel('pocket_ledger/installer');
  static const maxSize=20*1024*1024;
  static Future<bool> available(BackupProvider provider)async=>
      await channel.invokeMethod<bool>('cloudAppAvailable',{'provider':provider.name})??false;
  static Future<void> open(BackupProvider provider)async{
    await channel.invokeMethod<void>('openCloudApp',{'provider':provider.name});
  }
  static Future<void> send(BackupProvider provider,Uint8List bytes,String name)async{
    if(bytes.isEmpty||bytes.length>maxSize)throw StateError('备份文件为空或超过20 MB');
    await channel.invokeMethod<void>('sendCloudWorkbook',{'provider':provider.name,'bytes':bytes,'name':name});
  }
  static Future<Uint8List?> read(BackupProvider provider)=>channel.invokeMethod<Uint8List>('readCloudWorkbook',{'provider':provider.name});
}
