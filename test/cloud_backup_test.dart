import 'dart:convert';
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
import 'package:bookee/infrastructure/workbook.dart';
import 'package:bookee/domain/models.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _ArchiveFixture implements CloudArchive {
  final items=<String,({BackupRecord record,Uint8List bytes})>{};
  var creates=0,updates=0;
  bool legacy=false;

  @override
  Future<List<BackupRecord>> list()async{
    if(legacy)throw UnsupportedError('请升级 Cloudflare Worker。旧版快照可通过「恢复旧版最新备份」读取。');
    return items.values.map((item)=>item.record).toList();
  }

  @override
  Future<BackupRecord> save(Uint8List bytes,{BackupRecord? existing})async{
    final id=existing?.id??'fixture-${++creates}';
    if(existing!=null){
      if(items[id]?.record.etag!=existing.etag)throw StateError('备份已变更，请重新打开列表并选择');
      updates++;
    }
    final record=BackupRecord(id,'revision-$creates-$updates',DateTime(2026,12,22,16,updates));
    items[id]=(record:record,bytes:bytes);
    return record;
  }

  @override
  Future<Uint8List> restore(BackupRecord record)async=>items[record.id]!.bytes;
}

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
  // The provider switches exercise Android settings and its cloud app channel.
  testWidgets('Android settings show both enabled cloud providers and persist independent switches',(tester)async{
    FlutterSecureStorage.setMockInitialValues({});
    debugDefaultTargetPlatformOverride=TargetPlatform.android;
    final messenger=TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(DriveBackup.channel,(call)async=>call.method=='cloudAppAvailable'?true:null);
    await tester.binding.setSurfaceSize(const Size(420,1200));
    try{
      final db=LedgerDatabase(seedTransactions:false);await db.open();
      await db.setPreference('cloud','Google Drive');
      await tester.pumpWidget(LedgerApp(db));await tester.pumpAndSettle();
      await tester.tap(find.descendant(of:find.byType(BookeeBottomNav),matching:find.text('设置')));await tester.pumpAndSettle();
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
      expect(find.text('上传新文件'),findsWidgets);
      expect(find.textContaining('本应用可上传新文件'),findsNothing);
      expect(find.byKey(const ValueKey('open-cloud-backup')),findsNothing);
      await tester.ensureVisible(google);await tester.tap(find.descendant(of:google,matching:find.byType(Switch)));await tester.pumpAndSettle();
      expect(CloudSelection.read(await db.preference(CloudSelection.key)).enabled,{BackupProvider.oneDrive});
    }finally{
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.binding.setSurfaceSize(null);
      debugDefaultTargetPlatformOverride=null;
      messenger.setMockMethodCallHandler(DriveBackup.channel,null);
    }
  }, skip: kIsWeb);
  testWidgets('ordinary cloud backup creates once, updates the same slot and restores', (tester) async {
    await tester.binding.setSurfaceSize(const Size(420,1200));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    final store=LedgerDatabase(seedTransactions:false);
    await store.open();
    final archive=_ArchiveFixture();
    await tester.pumpWidget(LedgerApp(store,previewArchive:archive));await tester.pumpAndSettle();
    await tester.tap(find.text('设置'));await tester.pumpAndSettle();
    Future<void> tapText(String label)async{
      await tester.tap(find.text(label));await tester.pumpAndSettle();
    }
    Future<void> open()async{
      final button=find.byKey(const ValueKey('open-cloud-backup'));
      await tester.ensureVisible(button);
      await tester.tap(button);await tester.pumpAndSettle();
    }
    await open();
    expect(find.text('更新最近备份'),findsNothing);
    await tapText('新建备份');await tapText('确认');
    final id=archive.items.keys.single;
    expect(archive.creates,1);
    expect(await store.preference('cloud_last_cloudflare_id'),id);
    expect(await store.preference('cloud_last_cloudflare'),contains('已新建备份'));
    await store.save(LedgerEntry(id:'changed',type:'expense',category:'餐饮',date:dateKey(DateTime.now()),cents:1234,note:''));
    await tester.pumpWidget(const SizedBox.shrink());await tester.pumpAndSettle();
    await tester.pumpWidget(LedgerApp(store,previewArchive:archive));await tester.pumpAndSettle();
    await tapText('设置');
    expect(find.textContaining('已新建备份 ·'),findsOneWidget);
    await open();
    expect(find.text('新建备份'),findsOneWidget);
    await tapText('更新最近备份');
    expect(find.descendant(of:find.byType(AlertDialog),matching:find.textContaining(id.substring(id.length-6))),findsOneWidget);
    await tapText('确认');
    expect(archive.items.keys,[id]);
    expect((archive.creates,archive.updates),(1,1));
    expect(await store.preference('cloud_last_cloudflare'),contains('已更新现有备份'));
    expect(LedgerWorkbook.decode(archive.items[id]!.bytes).entries.single.cents,1234);
    await store.remove('changed');
    final restore=find.text('恢复备份');
    await tester.ensureVisible(restore);await tapText('恢复备份');
    await tester.tap(find.descendant(of:find.byType(SimpleDialog),matching:find.textContaining(id.substring(id.length-6))));await tester.pump();
    await tester.pump(const Duration(milliseconds:350));
    await tapText('确认');
    expect((await store.snapshot()).entries.single.id,'changed');
    expect(archive.items.keys,[id]);
  });

  test('Worker receipt is accepted only for the intended backup id and uploaded byte count',()async{
    FlutterSecureStorage.setMockInitialValues({'backup_url':'https://fixture.invalid','backup_token':'fixture-token'});
    var writes=0;
    var mismatch=false;
    const etag='"0123456789abcdef0123456789abcdef"';
    final client=MockClient((request)async{
      writes++;
      final id=request.url.pathSegments.last;
      expect(request.method,'PUT');
      expect(request.headers['If-None-Match'],'*');
      return http.Response(jsonEncode({'id':mismatch?'another-id':id,'size':3,'etag':etag,'modifiedAt':'2026-12-22T16:00:00Z'}),201);
    });
    await http.runWithClient(()async{
      const archive=WorkerCloudArchive();
      final bytes=Uint8List.fromList([1,2,3]);
      final receipt=await archive.save(bytes);
      expect(receipt.id,startsWith('b-'));
      expect(receipt.etag,etag);
      mismatch=true;
      await expectLater(archive.save(bytes),throwsStateError);
    },()=>client);
    expect(writes,2);
  });

  testWidgets('ambiguous snapshots require a selection and a legacy backend offers guidance', (tester) async {
    await tester.binding.setSurfaceSize(const Size(420,1200));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    final store=LedgerDatabase(seedTransactions:false);
    await store.open();
    final archive=_ArchiveFixture();
    final data=LedgerWorkbook.encode(await store.snapshot());
    await archive.save(data);await archive.save(data);
    await tester.pumpWidget(LedgerApp(store,previewArchive:archive));await tester.pumpAndSettle();
    await tester.tap(find.text('设置'));await tester.pumpAndSettle();
    final button=find.byKey(const ValueKey('open-cloud-backup'));
    await tester.ensureVisible(button);
    await tester.tap(button);await tester.pumpAndSettle();
    expect(find.text('更新最近备份'),findsNothing);
    await tester.tap(find.text('选择要更新的备份'));await tester.pumpAndSettle();
    expect(find.textContaining('ture-1'),findsOneWidget);
    expect(find.textContaining('ture-2'),findsOneWidget);
    Navigator.of(tester.element(find.byType(SimpleDialog))).pop();await tester.pumpAndSettle();
    expect(archive.updates,0);
    archive.legacy=true;
    await tester.tap(button);await tester.pumpAndSettle();
    expect(find.text('云备份服务需要升级'),findsOneWidget);
    expect(find.textContaining('恢复旧版最新备份'),findsOneWidget);
    expect(find.text('新建备份'),findsNothing);
    expect((archive.creates,archive.updates),(2,0));
  });

  test('old Worker read and stale update have no create fallback',()async{
    FlutterSecureStorage.setMockInitialValues({'backup_url':'https://fixture.invalid','backup_token':'fixture-token'});
    final requests=<http.Request>[];
    await http.runWithClient(()async{
      const archive=WorkerCloudArchive();
      await expectLater(archive.list(),throwsUnsupportedError);
      final item=BackupRecord('b-example','"revision-1"',DateTime(2026));
      await expectLater(archive.save(Uint8List.fromList([1]),existing:item),throwsStateError);
    },()=>MockClient((request)async{
      requests.add(request);
      return http.Response('',request.method=='GET'?404:412);
    }));
    expect(requests.map((request)=>request.method),['GET','PUT']);
    expect(requests.map((request)=>request.url.path),['/backups','/backups/b-example']);
    expect(requests.last.headers['If-Match'],'"revision-1"');
    expect(requests.last.headers['If-None-Match'],isNull);
  });
  test('bounded restore rejects missing, truncated and oversized input',()async{
    expect(await CloudBackup.readBackupBytes(Stream.value([1,2,3]),contentLength:3),[1,2,3]);
    await expectLater(CloudBackup.readBackupBytes(Stream.value([1]),contentLength:2),throwsStateError);
    await expectLater(CloudBackup.readBackupBytes(Stream.value([])),throwsStateError);
    await expectLater(CloudBackup.readBackupBytes(Stream.value([1]),contentLength:20*1024*1024+1),throwsStateError);
    await expectLater(CloudBackup.readBackupBytes(Stream.value(Uint8List(20*1024*1024+1))),throwsStateError);
  });
}
