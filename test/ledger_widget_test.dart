import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bookee/database_preview.dart';
import 'package:bookee/main.dart';
import 'package:bookee/domain/asset_totals.dart';
import 'package:bookee/domain/cloud_selection.dart';
import 'package:bookee/domain/models.dart';
import 'package:bookee/application/entry_feedback.dart';
import 'package:bookee/infrastructure/drive_backup.dart';

void main() {
  testWidgets('horizontal tab swipes preserve child gestures and selected tabs', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360,640));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    final store=LedgerDatabase(seedTransactions:false);await store.open();
    for(var i=0;i<8;i++){
      await store.save(LedgerEntry(id:'note-$i',type:'expense',category:'餐饮',note:'很长的示例速记备注 $i',date:dateKey(DateTime.now()),cents:100));
    }
    await tester.pumpWidget(LedgerApp(store));await tester.pumpAndSettle();
    int selected()=>tester.widget<BookeeBottomNav>(find.byType(BookeeBottomNav)).selectedIndex;
    final entry=find.byKey(const ValueKey('entry-tab-content'));
    await tester.dragFrom(tester.getCenter(entry),const Offset(150,0));await tester.pumpAndSettle();
    expect(selected(),0);
    await tester.tap(find.byKey(const ValueKey('choose-category-餐饮')));await tester.pumpAndSettle();
    final notes=find.byKey(const ValueKey('recent-entry-notes'));
    await tester.drag(notes,const Offset(-200,0));await tester.pumpAndSettle();
    expect(selected(),0);
    final noteScroller=find.descendant(of:notes,matching:find.byType(Scrollable));
    expect(tester.state<ScrollableState>(noteScroller).position.pixels,greaterThan(0));
    await tester.dragFrom(tester.getTopLeft(entry)+const Offset(280,70),const Offset(-40,0));await tester.pumpAndSettle();
    expect(selected(),0);
    await tester.dragFrom(tester.getTopLeft(entry)+const Offset(280,70),const Offset(-170,0));await tester.pumpAndSettle();
    expect(selected(),1);
    await tester.dragFrom(const Offset(100,350),const Offset(170,0));await tester.pumpAndSettle();
    expect(selected(),0);
    expect(find.byKey(const ValueKey('amount-keypad')),findsOneWidget);
    await tester.tap(find.text('概览'));await tester.pumpAndSettle();
    expect(selected(),2);
  });

  testWidgets('cold launch honors a muted first open and save', (tester) async {
    await tester.binding.setSurfaceSize(const Size(420,900));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    final store=LedgerDatabase(seedTransactions:false);
    await store.open();
    await store.setPreference('entry_sound','off');
    final played=<EntryCue>[];
    var unlocks=0;
    await tester.pumpWidget(LedgerApp(store,feedback:played.add,unlockAudio:()=>unlocks++));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('choose-category-餐饮')));await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('amount-key-1')));await tester.pump();
    await tester.tap(find.byKey(const ValueKey('amount-key-done')));await tester.pumpAndSettle();
    expect((await store.snapshot()).entries.single.cents,100);
    expect(played,isEmpty);
    expect(unlocks,0);
  });

  testWidgets('confetti moves inward from both display edges', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Celebration(onEnd: () {})));
    final confetti=find.descendant(of:find.byType(Celebration),matching:find.byType(CustomPaint));

    Future<(double,double)> centers() async {
      const width=160,height=200;
      final recorder=ui.PictureRecorder();
      tester.widget<CustomPaint>(confetti).painter!.paint(ui.Canvas(recorder),const Size(160,200));
      final picture=recorder.endRecording();
      final pixels=await tester.runAsync(()async{
        final image=await picture.toImage(width,height);
        final bytes=await image.toByteData();
        image.dispose();
        return bytes;
      });
      picture.dispose();
      final left=<int>[],right=<int>[];
      for(var y=0;y<height;y++){
        for(var x=0;x<width;x++){
          if(pixels!.getUint8((y*width+x)*4+3)>127){
            (x<width/2?left:right).add(x);
          }
        }
      }
      expect(left,isNotEmpty);
      expect(right,isNotEmpty);
      return (left.reduce((a,b)=>a+b)/left.length,right.reduce((a,b)=>a+b)/right.length);
    }

    await tester.pump(const Duration(milliseconds:180));
    final (earlyLeft,earlyRight)=await centers();
    await tester.pump(const Duration(milliseconds:310));
    final (laterLeft,laterRight)=await centers();
    expect(earlyLeft,lessThan(24));
    expect(earlyRight,greaterThan(136));
    expect(laterLeft,greaterThan(earlyLeft+10));
    expect(laterRight,lessThan(earlyRight-10));
    await tester.pumpAndSettle();
  });

  testWidgets('leaving entry during a pending save cancels its confetti', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360,640));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    final store=_SoundTestStore()..gate=Completer<void>();
    await store.open();
    await tester.pumpWidget(LedgerApp(store));await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('choose-category-餐饮')));await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('amount-key-1')));await tester.pump();
    await tester.tap(find.byKey(const ValueKey('amount-key-done')));await tester.pump();
    await tester.tap(find.text('明细'));await tester.pump(const Duration(milliseconds:350));
    await tester.tap(find.text('记账'));await tester.pump(const Duration(milliseconds:350));
    store.gate!.complete();await tester.pump();await tester.pump();
    expect(find.byType(Celebration,skipOffstage:false),findsNothing);
    expect((await store.snapshot()).entries.single.cents,100);
  });

  testWidgets('ledger background follows the saved appearance and live switches', (tester) async {
    await tester.binding.setSurfaceSize(const Size(420,900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final store=LedgerDatabase(seedTransactions:false);
    await store.open();
    await store.setPreference('theme','dark');
    await tester.pumpWidget(LedgerApp(store));
    await tester.pumpAndSettle();

    final backdrop=find.byType(GlassBackdrop);
    void expectBackground(Color color) {
      final theme=Theme.of(tester.element(backdrop));
      expect(theme.scaffoldBackgroundColor,color);
      expect(theme.colorScheme.surface,color);
      expect(tester.widget<ColoredBox>(find.descendant(
        of:backdrop,matching:find.byType(ColoredBox)).first).color,color);
    }

    expectBackground(Colors.black);
    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('深色'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('浅色'));
    await tester.pumpAndSettle();
    expectBackground(Colors.white);
    expect(await store.preference('theme'),'light');
  });

  testWidgets('aggregate privacy persists without modifying individual bills',(tester) async {
    await tester.binding.setSurfaceSize(const Size(420,900));
    final store=LedgerDatabase(seedTransactions:false);
    await store.open();
    await store.save(LedgerEntry(id:'privacy-test',type:'expense',category:'餐饮',note:'午餐',date:dateKey(DateTime.now()),cents:1234));
    await tester.pumpWidget(LedgerApp(store));
    await tester.pumpAndSettle();
    await tester.tap(find.text('明细'));await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('隐藏总金额'));await tester.pumpAndSettle();
    expect(await store.preference('hide_totals'),'on');
    expect(find.text('¥••••'),findsNWidgets(2));
    expect(find.text('-¥12.34'),findsOneWidget);
    expect((await store.snapshot()).entries.single.cents,1234);
    await tester.tap(find.byTooltip('显示总金额'));await tester.pumpAndSettle();
    expect(await store.preference('hide_totals'),'off');
    expect(find.text('¥••••'),findsNothing);
    await tester.binding.setSurfaceSize(null);
  });

  testWidgets('manage ledgers only in Settings and refresh the active ledger',(tester) async {
    await tester.binding.setSurfaceSize(const Size(420,900));
    final store=LedgerDatabase(seedTransactions:false);
    await store.open();
    await store.save(LedgerEntry(id:'old',type:'expense',category:'餐饮',note:'旧账单',date:dateKey(DateTime.now()),cents:100));
    await store.setPreference(AssetTotals.preferenceKey,const AssetTotals(10000,0).encode());
    await tester.pumpWidget(LedgerApp(store));await tester.pumpAndSettle();
    Future<void> tab(String name) async {
      await tester.tap(find.descendant(of:find.byType(BookeeBottomNav),matching:find.text(name)));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('book-selector')),findsNothing);
      expect(find.textContaining('默认账本'),findsNothing);
      expect(find.textContaining('出行'),findsNothing);
    }
    Future<void> manage() async {
      await tab('设置');
      final item=find.text('账本管理');
      await tester.ensureVisible(item);
      await tester.tap(item);
      await tester.pumpAndSettle();
      expect(find.text('默认账本'),findsOneWidget);
    }

    await tab('明细');
    expect(find.text('旧账单'),findsOneWidget);
    await tab('概览');
    expect(find.text('1.00').hitTestable(),findsOneWidget);
    await tab('其他');
    final netAssets=find.byKey(const ValueKey('asset-净资产'));
    expect(tester.widget<Text>(netAssets).data,'¥100.00');
    await manage();
    await tester.tap(find.text('新建账本'));await tester.pumpAndSettle();
    expect(find.text('选择账本模板'),findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('book-template-custom')));await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField),'出行');await tester.tap(find.text('保存'));await tester.pumpAndSettle();
    await tab('概览');
    expect(find.text('暂无账单'),findsOneWidget);
    await tab('其他');
    expect(tester.widget<Text>(netAssets).data,'¥0.00');
    await tab('明细');
    expect(find.text('旧账单'),findsNothing);
    await tab('记账');
    await tester.tap(find.byKey(const ValueKey('choose-category-餐饮')));await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('添加标签'));await tester.pumpAndSettle();
    await tester.enterText(find.descendant(of:find.byType(AlertDialog),matching:find.byType(TextField)),'旅行');
    await tester.tap(find.byTooltip('添加新标签'));await tester.pumpAndSettle();
    await tester.tap(find.descendant(of:find.byType(AlertDialog),matching:find.text('完成')));await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('amount-key-2')));await tester.pump();
    await tester.tap(find.byKey(const ValueKey('amount-key-done')));await tester.pumpAndSettle();
    await tester.tap(find.text('明细'));await tester.pumpAndSettle();
    expect(find.text('#旅行'),findsOneWidget);
    final snapshot=await store.snapshot();
    expect(snapshot.entries.single.id,'old');
    expect(snapshot.books!.single.data.entries.single.tags,['旅行']);
    await manage();
    await tester.tap(find.byTooltip('重命名 出行'));await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField),'旅行账本');
    await tester.tap(find.text('保存'));await tester.pumpAndSettle();
    await manage();
    expect(find.text('旅行账本'),findsOneWidget);
    await tester.tap(find.text('默认账本'));await tester.pumpAndSettle();
    await tab('明细');
    expect(find.text('旧账单'),findsOneWidget);
    expect(find.text('#旅行'),findsNothing);
    await manage();
    await tester.tap(find.byTooltip('删除 旅行账本'));await tester.pumpAndSettle();
    await tester.tap(find.text('确认'));await tester.pumpAndSettle();
    await manage();
    expect(find.text('旅行账本'),findsNothing);
    expect((await store.snapshot()).books,isEmpty);
    await tester.binding.setSurfaceSize(null);
  });

  testWidgets('records summary and filters stay above the scrolling entries', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360,640));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.padding=const FakeViewPadding(top:24);
    addTearDown(tester.view.resetPadding);
    final store=LedgerDatabase(seedTransactions:false);
    await store.open();
    final now=DateTime.now();
    for(var i=0;i<24;i++){
      await store.save(LedgerEntry(id:'long-$i',type:'expense',category:'餐饮',note:'行 $i',
        date:dateKey(DateTime(now.year,now.month,i%3+1)),cents:100+i));
    }
    await tester.pumpWidget(LedgerApp(store));
    await tester.pumpAndSettle();
    await tester.tap(find.text('明细'));
    await tester.pumpAndSettle();
    final summary=find.byKey(const ValueKey('records-summary'));
    final toolbar=find.byKey(const ValueKey('records-toolbar'));
    final list=find.byKey(const ValueKey('records-list'));
    final headerRect=tester.getRect(summary),toolbarRect=tester.getRect(toolbar);
    expect(headerRect.top,greaterThanOrEqualTo(24));
    expect(tester.getTopLeft(list).dy,toolbarRect.bottom);
    expect(tester.getBottomRight(list).dy,lessThanOrEqualTo(tester.getTopLeft(find.byType(BookeeBottomNav)).dy));
    final position=tester.state<ScrollableState>(find.descendant(of:list,matching:find.byType(Scrollable))).position;
    await tester.drag(list,const Offset(0,-350));
    await tester.pumpAndSettle();
    expect(position.pixels,greaterThan(200));
    expect(tester.getRect(summary),headerRect);
    expect(tester.getRect(toolbar),toolbarRect);

    await tester.tap(find.byTooltip('搜索账单'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField),'行 23');
    await tester.pumpAndSettle();
    expect(find.descendant(of:list,matching:find.text('行 23')).hitTestable(),findsOneWidget);
    expect(position.maxScrollExtent,0);
    await tester.enterText(find.byType(TextField),'无匹配记录');
    await tester.pumpAndSettle();
    expect(find.text('没有符合条件的账单').hitTestable(),findsOneWidget);
    expect(tester.getRect(summary),headerRect);
  });

  testWidgets('records date fits tightly beside large totals on a narrow screen', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320,640));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    final date=DateTime(2199,12,28);
    const cents=AssetTotals.maxCents;
    final entries=[
      LedgerEntry(id:'in',type:'income',category:'工资',note:'',date:dateKey(date),cents:cents),
      LedgerEntry(id:'out',type:'expense',category:'餐饮',note:'',date:dateKey(date),cents:cents),
    ];
    final snapshot=LedgerSnapshot([],entries,{'income':['工资'],'expense':['餐饮']});
    final summary=find.byKey(const ValueKey('records-summary'));
    final picker=find.byKey(const ValueKey('records-period-picker'));
    final divider=find.byKey(const ValueKey('records-summary-divider'));
    for(final (period,label) in [
      (LedgerPeriod('月',DateTime(2199,1)),'1月'),
      (LedgerPeriod('月',date),'12月'),
      (LedgerPeriod('日',date),'12月28日'),
      (LedgerPeriod('年',date),'全年'),
      (LedgerPeriod('周',date),LedgerPeriod('周',date).label),
    ]){
      await tester.pumpWidget(MaterialApp(home:Scaffold(body:RecordsPane(snapshot,key:ValueKey(period),
        initialPeriod:period,onEdit:(_){},onDelete:(_){}))));
      await tester.pumpAndSettle();
      final pickerRect=tester.getRect(picker),dividerRect=tester.getRect(divider);
      expect(dividerRect.left-pickerRect.right,4);
      for(final value in ['2199年',label]){
        final text=find.descendant(of:picker,matching:find.text(value));
        final rect=tester.getRect(text);
        expect(tester.widget<Text>(text).maxLines,1);
        expect(rect.left,greaterThanOrEqualTo(pickerRect.left));
        expect(rect.right,lessThanOrEqualTo(pickerRect.right+.01));
      }
      final amounts=find.descendant(of:summary,matching:find.text(label=='1月'?'¥0.00':'¥9999999999.99'));
      expect(amounts,findsNWidgets(2));
      final totals=find.ancestor(of:amounts,matching:find.byType(FittedBox));
      final income=tester.getRect(totals.first),expense=tester.getRect(totals.last);
      expect(income.left,dividerRect.right+10);
      expect(expense.right,tester.getRect(summary).right-18);
      expect(income.width,closeTo(expense.width,.01));
      if(label=='1月')expect(pickerRect.width,lessThan((tester.getSize(summary).width-61)/3));
      expect(tester.getRect(amounts.first).right,lessThanOrEqualTo(income.right+.01));
      expect(tester.getRect(amounts.last).right,lessThanOrEqualTo(expense.right+.01));
      expect(tester.takeException(),isNull);
    }
  });

  testWidgets('overview period row stays fixed across scrolling and period changes', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360,640));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    final store=LedgerDatabase(seedTransactions:false);
    await store.open();
    final year=DateTime.now().year;
    for(var month=1;month<=12;month++){
      await store.save(LedgerEntry(id:'overview-$month',type:'expense',category:'餐饮',note:'',
        date:dateKey(DateTime(year,month,1)),cents:month*100));
    }
    await tester.pumpWidget(LedgerApp(store));
    await tester.pumpAndSettle();
    await tester.tap(find.text('概览'));
    await tester.pumpAndSettle();
    final row=find.byKey(const ValueKey('overview-period-selector'));
    final rowRect=tester.getRect(row);
    for(final (mode,title) in [('month','月账单'),('day','日账单'),('year','年账单')]){
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
      final content=find.byKey(ValueKey('overview-content-$mode'));
      final position=tester.state<ScrollableState>(find.descendant(of:content,matching:find.byType(Scrollable)).first).position;
      expect(position.pixels,0);
      expect(tester.getTopLeft(content).dy,rowRect.bottom);
      await tester.drag(content,const Offset(0,-250));
      await tester.pumpAndSettle();
      expect(position.pixels,greaterThan(100));
      expect(tester.getRect(row),rowRect);
      expect(find.text(title).hitTestable(),findsOneWidget);
    }
  });

  // The cloud backup panel is available only on native builds.
  testWidgets('cloud backup shows controls and activity without account explanations', (tester) async {
    await tester.binding.setSurfaceSize(const Size(420,900));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    final messenger=tester.binding.defaultBinaryMessenger;
    final uploads=<MethodCall>[];
    messenger.setMockMethodCallHandler(DriveBackup.channel,(call) async {
      if(call.method=='sendCloudWorkbook'){
        uploads.add(call);
        return null;
      }
      return call.method=='cloudAppAvailable' && call.arguments['provider']=='googleDrive';
    });
    addTearDown(()=>messenger.setMockMethodCallHandler(DriveBackup.channel,null));
    final store=LedgerDatabase(seedTransactions:false);
    await store.open();
    await store.setPreference(CloudSelection.key,CloudSelection([BackupProvider.googleDrive]).encode());
    final activity=defaultTargetPlatform==TargetPlatform.android
      ?'已交给云盘 · 请在 Google Drive 核对保存结果 · 2026-10-01 12:00'
      :'已转交，上传待确认 · 2026-10-01 12:00';
    await store.setPreference('cloud_last_googleDrive',activity);
    await tester.pumpWidget(LedgerApp(store));
    await tester.pumpAndSettle();
    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();
    final google=find.byKey(const ValueKey('cloud-provider-googleDrive'));
    final settings=find.byKey(const ValueKey('settings-list'));
    await tester.scrollUntilVisible(google,250,scrollable:find.descendant(of:settings,matching:find.byType(Scrollable)));
    await tester.pumpAndSettle();
    expect(find.text('云备份'),findsOneWidget);
    expect(find.text('上传待确认 · 2026-10-01 12:00'),findsOneWidget);
    expect(await store.preference('cloud_last_googleDrive'),activity);
    expect(tester.widget<TextButton>(find.widgetWithText(TextButton,'打开云盘')).onPressed,isNotNull);
    if(defaultTargetPlatform==TargetPlatform.android){
      for(final label in ['上传新文件','恢复']){
        expect(tester.widget<TextButton>(find.widgetWithText(TextButton,label)).onPressed,isNotNull);
      }
      expect(find.text('云盘已安装'),findsOneWidget);
      expect(find.text('未安装云盘应用'),findsOneWidget);
      await tester.ensureVisible(find.text('上传新文件'));
      await tester.tap(find.text('上传新文件'));
      await tester.pumpAndSettle();
      expect(find.text('请在Google Drive中确认账号和上传。'),findsOneWidget);
      await tester.tap(find.text('确认'));
      await tester.pumpAndSettle();
      expect(uploads.single.arguments['provider'],'googleDrive');
      expect(find.textContaining('上传待确认 · '),findsOneWidget);
      expect(find.byType(SnackBar),findsNothing);
    }else{
      expect(tester.widget<SwitchListTile>(google).subtitle,isNull);
    }
    for(final copy in ['已交给云盘','本应用可上传新文件','账号在云盘中选择','账号及授权由云盘管理']){
      expect(find.textContaining(copy),findsNothing);
    }
  },skip:kIsWeb,variant:const TargetPlatformVariant({TargetPlatform.android,TargetPlatform.iOS}));

  testWidgets('entry cues are distinct; complete only after successful persistence, no success toast',(tester) async {
    await tester.binding.setSurfaceSize(const Size(420,900));
    final store=_SoundTestStore();
    await store.open();
    final cues=<EntryCue>[];
    await tester.pumpWidget(LedgerApp(store,feedback:cues.add));
    await tester.pumpAndSettle();
    Future<void> openEntry() async {
      await tester.tap(find.text('记账'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('choose-category-餐饮')));
      await tester.pumpAndSettle();
    }
    final done=find.byKey(const ValueKey('amount-key-done'));
    await openEntry();
    expect(cues,[EntryCue.open,EntryCue.category]);
    await tester.tap(done);await tester.pumpAndSettle();
    expect(cues.contains(EntryCue.complete),false);
    await tester.tap(find.byKey(const ValueKey('amount-key-1')));await tester.pump();
    await tester.enterText(find.byKey(const ValueKey('entry-note')),'备注');
    await tester.testTextInput.receiveAction(TextInputAction.done);await tester.pumpAndSettle();
    expect(cues,containsAllInOrder([EntryCue.open,EntryCue.category,EntryCue.amount,EntryCue.note]));
    store.fail=true;
    await tester.tap(done);await tester.pumpAndSettle();
    expect(cues.contains(EntryCue.complete),false);
    expect((await store.snapshot()).entries,isEmpty);
    store.fail=false;
    await openEntry();
    expect(find.text('¥1'),findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('amount-key-clear')));await tester.pump();
    await tester.tap(find.byKey(const ValueKey('amount-key-2')));await tester.pump();
    await tester.tap(done);await tester.pump();
    for(var i=0;i<20&&find.byType(Celebration).evaluate().isEmpty;i++){
      await tester.pump(const Duration(milliseconds:100));
    }
    expect(find.byType(Celebration),findsOneWidget);
    expect(find.ancestor(of:find.byType(Celebration),matching:find.byKey(const ValueKey('entry-tab-content'))),findsOneWidget);
    expect(find.byKey(const ValueKey('amount-keypad')),findsNothing);
    await tester.tap(find.text('明细'));await tester.pump();
    expect(find.byType(Celebration,skipOffstage:false),findsNothing);
    await tester.tap(find.text('记账'));await tester.pump();
    expect(find.byType(Celebration),findsNothing);
    await tester.pumpAndSettle();
    expect(cues.where((c)=>c==EntryCue.complete).length,1);
    expect(find.byType(Celebration),findsNothing);
    expect((await store.snapshot()).entries.single.cents,200);
    expect(find.text('已保存到本机'),findsNothing);
    await tester.tap(find.text('设置'));await tester.pumpAndSettle();
    await tester.tap(find.text('记账音效'));await tester.pumpAndSettle();
    expect(await store.preference('entry_sound'),'off');
    final count=cues.length;
    await tester.tap(find.text('明细'));await tester.pumpAndSettle();
    await openEntry();
    expect(cues.length,count);
    await tester.binding.setSurfaceSize(null);
  });

  testWidgets('preview stats, period switches, manual entry', (tester) async {
    await tester.binding.setSurfaceSize(const Size(420,900));
    final store=LedgerDatabase(seedTransactions:false);
    await store.open();
    await tester.pumpWidget(LedgerApp(store));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('annual-balance')), findsNothing);
    expect(find.byType(AppBar),findsNothing);
    expect(find.byTooltip('回到今天'),findsNothing);
    final app=tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.theme!.colorScheme.surface,Colors.white);
    expect(app.darkTheme!.colorScheme.surface,Colors.black);
    expect(app.title,'小书账本');
    expect(app.theme!.colorScheme.primary,const Color(0xFF2866A4));
    expect(app.darkTheme!.colorScheme.primary,const Color(0xFF9CD6FF));
    expect(find.byType(GlassBackdrop),findsOneWidget);
    expect(find.ancestor(of:find.byType(BookeeBottomNav),matching:find.byType(GlassPanel)),findsOneWidget);
    expect(tester.widget<BookeeBottomNav>(find.byType(BookeeBottomNav)).selectedIndex,0);
    expect(find.byType(FloatingActionButton),findsNothing);
    expect(find.byType(Editor),findsOneWidget);
    expect(find.byKey(const ValueKey('records-summary')),findsNothing);
    expect(find.text('按月'),findsNothing);
    await tester.tap(find.text('概览'));await tester.pumpAndSettle();
    expect(find.text('月账单'), findsOneWidget);
    expect(find.text('暂无账单'), findsOneWidget);
    expect(find.text('日历'), findsNothing);
    await tester.tap(find.text('日账单'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('daily-bill-calendar')),findsOneWidget);
    expect(find.byKey(const ValueKey('annual-balance')),findsNothing);
    await tester.tap(find.text('年账单'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('annual-balance')),findsOneWidget);
    await tester.scrollUntilVisible(find.text('分类统计'),200,
      scrollable:find.descendant(of:find.byKey(const ValueKey('overview-content-year')),matching:find.byType(Scrollable)));
    await tester.tap(find.text('记账'));
    await tester.pumpAndSettle();
    expect(find.text('今天'), findsOneWidget);
    expect(find.byKey(const ValueKey('amount-keypad')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('entry-date')));
    await tester.pumpAndSettle();
    final dateDialog=find.byType(DatePickerDialog);
    expect(dateDialog,findsOneWidget);
    final ok=MaterialLocalizations.of(tester.element(dateDialog)).okButtonLabel;
    await tester.tap(find.descendant(of:dateDialog,matching:find.text(ok)).last);
    await tester.pumpAndSettle();
    expect(find.text(dateKey(DateTime.now())), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('choose-category-餐饮')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('amount-keypad')), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget); // only the optional note, not the amount
    expect(tester.testTextInput.isVisible,false);
    for(final key in ['1','2','.','3','0']){
      await tester.tap(find.byKey(ValueKey('amount-key-$key')));
      await tester.pump();
    }
    expect(find.text('¥12.30'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('amount-key-done')));
    await tester.pumpAndSettle();
    final stored=await store.snapshot();
    expect(stored.entries.single.cents,1230);
    expect(stored.entries.single.type,'expense');
    await tester.tap(find.text('明细').last);
    await tester.pumpAndSettle();
    expect(find.text('-¥12.30'),findsOneWidget);
    await tester.tap(find.byTooltip('搜索账单'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first,'不存在的账单');
    await tester.pumpAndSettle();
    expect(find.text('没有符合条件的账单'),findsOneWidget);
    await tester.tap(find.text('其他').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('尚未设置总预算'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last,'100');
    await tester.tap(find.text('保存预算'));
    await tester.pumpAndSettle();
    expect((await store.snapshot()).budgets.single.cents,10000);
    expect(find.text('剩余 ¥87.70'),findsOneWidget);
    await tester.tap(find.text('年预算'));await tester.pumpAndSettle();
    await tester.tap(find.text('添加分类预算'));await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('budget-category-filter')));await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('category-grid-choice-交通')));await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last,'1000');
    await tester.tap(find.text('保存预算'));await tester.pumpAndSettle();
    expect((await store.snapshot()).annualBudgets!.single.category,'交通');
    expect((await store.snapshot()).annualBudgets!.single.cents,100000);
    await tester.tap(find.text('月预算'));await tester.pumpAndSettle();
    expect(find.text('剩余 ¥87.70'),findsOneWidget);
    await tester.binding.setSurfaceSize(null);
  });
  testWidgets('annual card changes year independently and detail menu scrolls within a compact height',(tester) async {
    await tester.binding.setSurfaceSize(const Size(420,900));
    final store=LedgerDatabase(seedTransactions:false);
    await store.open();
    final now=DateTime.now(),last=DateTime(DateTime.now().year-1,6,1);
    await store.save(LedgerEntry(id:'prior-income',type:'income',category:'工资',note:'',date:dateKey(last),cents:10000));
    await store.save(LedgerEntry(id:'prior-expense',type:'expense',category:'餐饮',note:'',date:dateKey(last),cents:3000));
    for(var i=0;i<25;i++){
      await store.save(LedgerEntry(id:'cat-$i',type:'expense',category:'分类$i',note:'',date:dateKey(now),cents:100));
    }
    await tester.pumpWidget(LedgerApp(store));
    await tester.pumpAndSettle();
    await tester.tap(find.text('概览'));await tester.pumpAndSettle();
    await tester.tap(find.text('年账单'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('annual-year-previous')));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const ValueKey('annual-balance'))).data,'¥70.00');
    expect(find.byKey(ValueKey('bill-年-${now.year}-01-01')),findsOneWidget);
    expect(find.byKey(ValueKey('bill-年-${last.year}-01-01')),findsOneWidget);
    await tester.tap(find.text('明细').last);
    await tester.pumpAndSettle();
    expect(find.byType(AppBar),findsNothing);
    await tester.tap(find.byKey(const ValueKey('records-category-filter')));
    await tester.pumpAndSettle();
    final grid=find.byKey(const ValueKey('category-choice-grid'));
    final viewport=find.descendant(of:grid,matching:find.byType(Scrollable));
    expect(tester.getSize(grid).height,lessThanOrEqualTo(531));
    final item=find.byKey(const ValueKey('category-grid-choice-分类24'));
    await tester.scrollUntilVisible(item,120,scrollable:viewport);
    await tester.tap(item);
    await tester.pumpAndSettle();
    expect(find.text('账单 · 1 笔'),findsOneWidget);
    await tester.binding.setSurfaceSize(null);
  });
  testWidgets('other tab asset management records balances and computes net assets', (tester) async {
    await tester.binding.setSurfaceSize(const Size(420,900));
    final store=LedgerDatabase(seedTransactions:false);
    await store.open();
    await tester.pumpWidget(LedgerApp(store));
    await tester.pumpAndSettle();
    await tester.tap(find.text('其他').last);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('asset-净资产')),findsOneWidget);
    expect(find.byTooltip('回到本月'),findsNothing);
    expect(tester.getTopLeft(find.text('添加分类预算')).dy,lessThan(tester.getTopLeft(find.byKey(const ValueKey('asset-净资产'))).dy));
    expect(find.byType(AppBar),findsNothing);
    expect(find.text('收入'),findsNothing);
    expect(find.text('结余'),findsNothing);
    Future<void> enter(String project,String field,String amount)async{
      await tester.tap(find.byKey(const ValueKey('open-asset-entry')));await tester.pumpAndSettle();
      expect(find.text('选择资产项目'),findsOneWidget);
      expect(find.text('其他投资'),findsNothing);
      expect(find.text('自定义 / 其他'),findsNothing);
      await tester.tap(find.byKey(ValueKey('asset-project-$project')));await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('holding-quantity-BTC')),findsNothing);
      await tester.enterText(find.byKey(ValueKey(field)),amount);
      await tester.tap(find.byKey(const ValueKey('asset-save')));await tester.pumpAndSettle();
      expect(find.byType(Celebration,skipOffstage:false),findsNothing);
    }
    await enter('其他资产','asset-input','1800.50');
    await enter('流动资金','asset-input','200');
    await enter('其他负债','liability-input','350.25');
    final count=find.byKey(const ValueKey('asset-项目数量'));
    expect(tester.getCenter(count).dx,lessThan(tester.getCenter(find.byKey(const ValueKey('asset-净资产'))).dx));
    expect(tester.widget<Text>(count).data,'3');
    expect(tester.widget<Text>(find.byKey(const ValueKey('asset-净资产'))).data,'¥1650.25');
    expect(tester.widget<Text>(find.byKey(const ValueKey('asset-资产'))).data,'¥2000.50');
    expect(tester.widget<Text>(find.byKey(const ValueKey('asset-负债'))).data,'¥350.25');
    await tester.binding.setSurfaceSize(null);
  });
  testWidgets('daily calendar opens only the selected date', (tester) async {
    await tester.binding.setSurfaceSize(const Size(420,900));
    final store=LedgerDatabase(seedTransactions:false);
    await store.open();
    final now=DateTime.now(),day=dateKey(DateTime.now());
    await store.save(LedgerEntry(id:'daily',type:'expense',category:'餐饮',note:'当天',date:day,cents:543));
    await store.save(LedgerEntry(id:'other',type:'expense',category:'交通',note:'另一天',
      date:dateKey(DateTime(now.year,now.month,now.day-1)),cents:987));
    await tester.pumpWidget(LedgerApp(store));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('annual-balance')),findsNothing);
    await tester.tap(find.text('概览'));await tester.pumpAndSettle();
    expect(find.text('月收入'),findsOneWidget);
    await tester.tap(find.text('日账单'));
    await tester.pumpAndSettle();
    final cell=find.byKey(ValueKey('daily-bill-$day'));
    await tester.ensureVisible(cell);
    await tester.tap(cell);
    await tester.pumpAndSettle();
    expect(find.text('-¥5.43'),findsOneWidget);
    expect(find.textContaining('星期'),findsOneWidget);
    expect(find.byKey(const ValueKey('records-summary')),findsOneWidget);
    expect(find.text('-¥9.87'),findsNothing);
    await tester.binding.setSurfaceSize(null);
  });
  testWidgets('records monthly picker selects date and flat row keeps edit and delete actions',(tester) async {
    await tester.binding.setSurfaceSize(const Size(420,900));
    final store=LedgerDatabase(seedTransactions:false);
    await store.open();
    final now=DateTime.now(),previous=DateTime(DateTime.now().year,DateTime.now().month-1,15);
    await store.save(LedgerEntry(id:'current',type:'expense',category:'餐饮',note:'',date:dateKey(now),cents:100));
    await store.save(LedgerEntry(id:'previous',type:'income',category:'工资',note:'备注',date:dateKey(previous),cents:30000));
    await tester.pumpWidget(LedgerApp(store));
    await tester.pumpAndSettle();
    await tester.tap(find.text('明细').last);
    await tester.pumpAndSettle();
    expect(find.text('-¥1.00'),findsOneWidget);
    expect(find.text('+¥300.00'),findsNothing);
    await tester.tap(find.byKey(const ValueKey('records-period-picker')));
    await tester.pumpAndSettle();
    if(previous.year<now.year){await tester.tap(find.byTooltip('上一年'));await tester.pumpAndSettle();}
    await tester.tap(find.descendant(of:find.byType(AlertDialog),matching:find.text('${previous.month}月')));
    await tester.pumpAndSettle();
    expect(find.text('+¥300.00'),findsOneWidget);
    expect(find.text('-¥1.00'),findsNothing);
    await tester.longPress(find.text('+¥300.00'));
    await tester.pumpAndSettle();
    expect(find.text('删除账单'),findsOneWidget);
    expect(find.text('编辑账单'),findsOneWidget);
    await tester.tap(find.text('编辑账单'));
    await tester.pumpAndSettle();
    expect(find.text('编辑账单'),findsOneWidget);
    // An unmodified amount is preserved when saving.
    expect(find.text('¥300.00'),findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('amount-key-done')));
    await tester.pumpAndSettle();
    expect((await store.snapshot()).entries.firstWhere((e)=>e.id=='previous').cents,30000);
    await tester.longPress(find.text('+¥300.00'));await tester.pumpAndSettle();
    await tester.tap(find.text('编辑账单'));await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('amount-key-2')));await tester.pump();
    expect(find.text('¥2'),findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('amount-key-5')));await tester.pump();
    expect(find.text('¥25'),findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('amount-key-done')));await tester.pumpAndSettle();
    final edited=(await store.snapshot()).entries.firstWhere((e)=>e.id=='previous');
    expect(edited.cents,2500);expect(edited.note,'备注');
    await tester.longPress(find.text('+¥25.00'));await tester.pumpAndSettle();
    await tester.tap(find.text('删除账单'));await tester.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
    expect((await store.snapshot()).entries.map((e)=>e.id),['current']);
    await tester.binding.setSurfaceSize(null);
  });
  testWidgets('custom category dialog closes cleanly and persists icon', (tester) async {
    await tester.binding.setSurfaceSize(const Size(420,900));
    final store=LedgerDatabase(seedTransactions:false);
    await store.open();
    await tester.pumpWidget(LedgerApp(store));
    await tester.pumpAndSettle();
    await tester.tap(find.text('自定义'));await tester.pumpAndSettle();
    await tester.enterText(find.descendant(of:find.byType(AlertDialog),matching:find.byType(TextField)),'新分类');
    await tester.tap(find.text('保存').last);await tester.pumpAndSettle();
    expect(tester.takeException(),isNull);
    final data=await store.snapshot();
    expect(data.categories['expense'],contains('新分类'));
    expect(data.icon('expense','新分类'),'category');
    await tester.tap(find.text('分类设置'));await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('category-grid')),findsOneWidget);
    final cats=(await store.snapshot()).categories['expense']!;
    final first=cats.first,second=cats[1];
    final source=find.byKey(ValueKey('drag-category-$first'));
    final target=find.byKey(ValueKey('drag-category-$second'));
    final destination=tester.getCenter(target),originalSource=tester.getCenter(source);
    final gesture=await tester.startGesture(tester.getCenter(source));
    await tester.pump(const Duration(milliseconds:650));
    await gesture.moveTo(destination);
    await tester.pump();
    await tester.pump(const Duration(milliseconds:200));
    expect(tester.getCenter(target).dx,closeTo(originalSource.dx,1));
    // Data order remains unchanged until lifting the finger.
    expect((await store.snapshot()).categories['expense']!.first,first);
    await gesture.up();
    await tester.pumpAndSettle();
    expect((await store.snapshot()).categories['expense']!.first,second);
    await tester.tap(find.byKey(ValueKey('choose-category-$second')));
    await tester.pumpAndSettle();
    expect(find.descendant(of:find.byType(AlertDialog),matching:find.text('删除')),findsOneWidget);
    await tester.tap(find.text('取消').last);
    await tester.pumpAndSettle();
    await tester.binding.setSurfaceSize(null);
  });

  testWidgets('overview links bill tabs directly to stats and renders 24-hour trend chart', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320,740));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    final store=LedgerDatabase(seedTransactions:false);
    await store.open();
    final now=DateTime.now();
    final today=DateTime(now.year,now.month,now.day);
    final yesterday=DateTime(today.year,today.month,today.day-1);
    await store.save(LedgerEntry(id:'today-am',type:'expense',category:'餐饮',note:'早饭',date:dateKey(today),cents:1500,time:'08:30:00'));
    await store.save(LedgerEntry(id:'today-pm',type:'expense',category:'交通',note:'打车',date:dateKey(today),cents:3500,time:'19:45:00'));
    await store.save(LedgerEntry(id:'yday-legacy',type:'expense',category:'购物',note:'旧记录',date:dateKey(yesterday),cents:2000));
    await tester.pumpWidget(LedgerApp(store));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('bottom-nav-tab-overview')));
    await tester.pumpAndSettle();
    expect(find.text('周'),findsNothing);
    expect(tester.widget<Text>(find.byKey(const ValueKey('overview-active-period'))).data,
      LedgerPeriod('月',DateTime(now.year,now.month,1)).label);

    await tester.tap(find.text('年账单'));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const ValueKey('overview-active-period'))).data,'${now.year} 年');

    await tester.tap(find.text('日账单'));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const ValueKey('overview-active-period'))).data,
      LedgerPeriod('日',today).label);
    final dayScroll=find.descendant(of:find.byKey(const ValueKey('overview-content-day')),matching:find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(find.byKey(const ValueKey('trend-bar-00:00')),200,scrollable:dayScroll);
    await tester.pumpAndSettle();
    for(var h=0;h<24;h++){
      expect(find.byKey(ValueKey('trend-bar-${h.toString().padLeft(2,'0')}:00')),findsOneWidget);
    }
    final tickKeys=['00:00','06:00','12:00','18:00','23:00'];
    Rect? prevRect;
    for(final label in tickKeys){
      final tick=find.byKey(ValueKey('trend-tick-$label'));
      expect(tick,findsOneWidget);
      final rect=tester.getRect(tick);
      if(prevRect!=null)expect(rect.left,greaterThanOrEqualTo(prevRect.right-0.5));
      prevRect=rect;
    }

    await tester.tap(find.byTooltip('上一周期'));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const ValueKey('overview-active-period'))).data,
      LedgerPeriod('日',yesterday).label);
    expect(find.text('该日历史记录无整点时间'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });

  testWidgets('records pins daily expense flush right and displays whole-hour time beside amount', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320,760));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    final base=DateTime(2026,12,20);
    final d1=dateKey(DateTime(2026,12,20));
    final d2=dateKey(DateTime(2026,12,19));
    final d3=dateKey(DateTime(2026,12,18));
    final d4=dateKey(DateTime(2026,12,17));
    final entries=[
      LedgerEntry(id:'inc-only',type:'income',category:'工资',note:'',date:d1,cents:5000,time:'09:42:15'),
      LedgerEntry(id:'exp-only',type:'expense',category:'餐饮',note:'',date:d2,cents:2500),
      LedgerEntry(id:'both-short',type:'income',category:'工资',note:'',date:d3,cents:1000,time:'14:15:00'),
      LedgerEntry(id:'both-short-exp',type:'expense',category:'餐饮',note:'',date:d3,cents:1200,time:'18:05:00'),
      LedgerEntry(id:'huge-inc',type:'income',category:'工资',note:'',date:d4,cents:AssetTotals.maxCents,time:'22:59:59'),
      LedgerEntry(id:'huge-exp',type:'expense',category:'餐饮',note:'',date:d4,cents:AssetTotals.maxCents,time:'23:01:00'),
    ];
    final snapshot=LedgerSnapshot([],entries,{'income':['工资'],'expense':['餐饮']});
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:RecordsPane(snapshot,
      initialPeriod:LedgerPeriod('月',base),onEdit:(_){},onDelete:(_){}))));
    await tester.pumpAndSettle();

    final rights=<double>[];
    final listScroll=find.descendant(of:find.byKey(const ValueKey('records-list')),matching:find.byType(Scrollable));
    for(final day in [d1,d2,d3,d4]){
      final exp=find.byKey(ValueKey('records-day-expense-$day'));
      await tester.scrollUntilVisible(exp,120,scrollable:listScroll);
      await tester.pumpAndSettle();
      rights.add(tester.getRect(exp).right);
    }
    for(final r in rights){
      expect(r,closeTo(rights.first,0.5));
    }
    expect(find.byKey(const ValueKey('records-day-income-2026-12-19')),findsNothing);

    await tester.drag(listScroll,const Offset(0,400));
    await tester.pumpAndSettle();
    final hourFinder=find.byKey(const ValueKey('entry-hour-inc-only'));
    expect(hourFinder,findsOneWidget);
    expect(tester.widget<Text>(hourFinder).data,'09:00');
    final amountFinder=find.text('+¥50.00');
    expect(tester.getRect(hourFinder).left,greaterThanOrEqualTo(tester.getRect(amountFinder).right));
    expect(find.byKey(const ValueKey('entry-hour-exp-only')),findsNothing);
    expect(tester.takeException(),isNull);
  });

  testWidgets('bottom nav full-button highlight encloses icon and label and tracks finger swipe', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360,640));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    final store=LedgerDatabase(seedTransactions:false);
    await store.open();
    await tester.pumpWidget(LedgerApp(store));
    await tester.pumpAndSettle();

    void expectIndicatorEncloses(String tabName,String label) {
      final indicatorRect=tester.getRect(find.byKey(const ValueKey('bottom-nav-indicator')));
      final tabFinder=find.byKey(ValueKey('bottom-nav-tab-$tabName'));
      final iconRect=tester.getRect(find.descendant(of:tabFinder,matching:find.byType(Icon)));
      final textRect=tester.getRect(find.descendant(of:tabFinder,matching:find.text(label)));
      expect(indicatorRect.left,lessThanOrEqualTo(iconRect.left));
      expect(indicatorRect.right,greaterThanOrEqualTo(iconRect.right));
      expect(indicatorRect.top,lessThanOrEqualTo(iconRect.top));
      expect(indicatorRect.bottom,greaterThanOrEqualTo(textRect.bottom));
      expect(indicatorRect.left,lessThanOrEqualTo(textRect.left));
      expect(indicatorRect.right,greaterThanOrEqualTo(textRect.right));
    }

    expectIndicatorEncloses('entry','记账');

    // Select category to verify child state survives swipe away and back.
    await tester.tap(find.byKey(const ValueKey('choose-category-餐饮')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('amount-keypad')),findsOneWidget);

    final startLeft=tester.getRect(find.byKey(const ValueKey('bottom-nav-indicator'))).left;
    final gesture=await tester.startGesture(const Offset(300,120));
    for(var i=0;i<4;i++){
      await gesture.moveBy(const Offset(-25,0));
      await tester.pump();
    }
    final midLeft=tester.getRect(find.byKey(const ValueKey('bottom-nav-indicator'))).left;
    expect(midLeft,greaterThan(startLeft+5));

    // Release below 30% threshold -> snaps back to page 0.
    await gesture.up();
    await tester.pumpAndSettle();
    expect(tester.widget<BookeeBottomNav>(find.byType(BookeeBottomNav)).selectedIndex,0);
    expect(tester.getRect(find.byKey(const ValueKey('bottom-nav-indicator'))).left,closeTo(startLeft,0.5));

    // Drag beyond 30% threshold -> commits to page 1.
    final commitGesture=await tester.startGesture(const Offset(300,120));
    for(var i=0;i<6;i++){
      await commitGesture.moveBy(const Offset(-25,0));
      await tester.pump();
    }
    await commitGesture.up();
    await tester.pumpAndSettle();
    expect(tester.widget<BookeeBottomNav>(find.byType(BookeeBottomNav)).selectedIndex,1);
    expectIndicatorEncloses('records','明细');

    // Swipe back to page 0 -> Editor keypad preserved.
    await tester.dragFrom(const Offset(60,300),const Offset(180,0));
    await tester.pumpAndSettle();
    expect(tester.widget<BookeeBottomNav>(find.byType(BookeeBottomNav)).selectedIndex,0);
    expect(find.byKey(const ValueKey('amount-keypad')),findsOneWidget);

    // Tap other tabs and verify enclosure.
    for(final (tabName,label,idx) in [('overview','概览',2),('other','其他',3),('settings','设置',4)]){
      await tester.tap(find.byKey(ValueKey('bottom-nav-tab-$tabName')));
      await tester.pumpAndSettle();
      expect(tester.widget<BookeeBottomNav>(find.byType(BookeeBottomNav)).selectedIndex,idx);
      expectIndicatorEncloses(tabName,label);
    }
  });
}

class _SoundTestStore extends LedgerDatabase {
  _SoundTestStore():super(seedTransactions:false);
  bool fail=false;
  Completer<void>? gate;
  @override Future<void> save(LedgerEntry e) async{
    if(fail)throw StateError('模拟写入失败');
    if(gate case final pending?)await pending.future;
    await super.save(e);
  }
}
