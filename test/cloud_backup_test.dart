import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:bookee/infrastructure/database_preview.dart';
import 'package:bookee/presentation/ledger_app.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:bookee/domain/cloud_selection.dart';
import 'package:bookee/infrastructure/cloud.dart';
import 'package:bookee/infrastructure/drive_backup.dart';

void main(){
  TestWidgetsFlutterBinding.ensureInitialized();
  test('migrate legacy provider, independently enable all three and persist disabled state',(){
    var selection=CloudSelection.read(null,legacy:'Google Drive',configured:true);
    expect(selection.enabled,{BackupProvider.cloudflare,BackupProvider.googleDrive});
    selection=selection.toggle(BackupProvider.oneDrive,true);
    expect(CloudSelection.read(selection.encode()).enabled,BackupProvider.values.toSet());
    selection=selection.toggle(BackupProvider.googleDrive,false);
    expect(CloudSelection.read(selection.encode(),legacy:'Google Drive').enabled,
      {BackupProvider.cloudflare,BackupProvider.oneDrive});
    expect(CloudSelection.read('[]',legacy:'Google Drive',configured:true).enabled,isEmpty);
    expect(CloudSelection.read('invalid',legacy:'OneDrive').enabled,{BackupProvider.oneDrive});
  });
  test('native channel receives the exact target provider rather than a generic save request',()async{
    final calls=<MethodCall>[];
    final messenger=TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(DriveBackup.channel,(call)async{
      calls.add(call);
      if(call.method=='cloudAppAvailable')return true;
      if(call.method=='readCloudWorkbook')return Uint8List.fromList([1,2,3]);
      return null;
    });
    try{
      expect(await DriveBackup.available(BackupProvider.googleDrive),true);
      await DriveBackup.send(BackupProvider.googleDrive,Uint8List.fromList([1]),'bookee-123.xlsx');
      await DriveBackup.open(BackupProvider.oneDrive);
      expect(await DriveBackup.read(BackupProvider.oneDrive),[1,2,3]);
      expect(calls.map((c)=>c.method),['cloudAppAvailable','sendCloudWorkbook','openCloudApp','readCloudWorkbook']);
      expect(calls.map((c)=>(c.arguments as Map)['provider']),['googleDrive','googleDrive','oneDrive','oneDrive']);
      await expectLater(DriveBackup.send(BackupProvider.oneDrive,Uint8List(0),'bookee-123.xlsx'),throwsStateError);
      expect(calls.length,4);
    }finally{messenger.setMockMethodCallHandler(DriveBackup.channel,null);}
  });
  testWidgets('settings show both enabled cloud providers and persist independent switches',(tester)async{
    FlutterSecureStorage.setMockInitialValues({});
    debugDefaultTargetPlatformOverride=TargetPlatform.android;
    final messenger=TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(DriveBackup.channel,(call)async=>call.method=='cloudAppAvailable'?true:null);
    await tester.binding.setSurfaceSize(const Size(420,1200));
    try{
      final db=LedgerDatabase(seedTransactions:false);await db.open();
      await db.setPreference('cloud','Google Drive');
      await tester.pumpWidget(LedgerApp(db));await tester.pumpAndSettle();
      await tester.tap(find.descendant(of:find.byType(NavigationBar),matching:find.text('设置')));await tester.pumpAndSettle();
      final one=find.byKey(const ValueKey('cloud-provider-oneDrive'));
      await tester.scrollUntilVisible(one,200,scrollable:find.descendant(of:find.byKey(const ValueKey('settings-list')),matching:find.byType(Scrollable)));
      final google=find.byKey(const ValueKey('cloud-provider-googleDrive'));
      expect(tester.widget<SwitchListTile>(google).value,true);
      expect(tester.widget<SwitchListTile>(one).value,false);
      expect(tester.widget<SwitchListTile>(one).onChanged,isNotNull);
      await tester.tap(find.descendant(of:one,matching:find.byType(Switch)));await tester.pumpAndSettle();
      expect(CloudSelection.read(await db.preference(CloudSelection.key)).enabled,
        {BackupProvider.googleDrive,BackupProvider.oneDrive});
      expect(tester.widget<SwitchListTile>(google).value,true);
      expect(tester.widget<SwitchListTile>(one).value,true);
      await tester.ensureVisible(google);await tester.tap(find.descendant(of:google,matching:find.byType(Switch)));await tester.pumpAndSettle();
      expect(CloudSelection.read(await db.preference(CloudSelection.key)).enabled,{BackupProvider.oneDrive});
    }finally{
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.binding.setSurfaceSize(null);
      debugDefaultTargetPlatformOverride=null;
      messenger.setMockMethodCallHandler(DriveBackup.channel,null);
    }
  });
  test('bounded restore rejects missing, truncated and oversized input',()async{
    expect(await CloudBackup.readBackupBytes(Stream.value([1,2,3]),contentLength:3),[1,2,3]);
    await expectLater(CloudBackup.readBackupBytes(Stream.value([1]),contentLength:2),throwsStateError);
    await expectLater(CloudBackup.readBackupBytes(Stream.value([])),throwsStateError);
    await expectLater(CloudBackup.readBackupBytes(Stream.value([1]),contentLength:20*1024*1024+1),throwsStateError);
    await expectLater(CloudBackup.readBackupBytes(Stream.value(Uint8List(20*1024*1024+1))),throwsStateError);
  });
}
