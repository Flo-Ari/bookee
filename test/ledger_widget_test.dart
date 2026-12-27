import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bookee/database_preview.dart';
import 'package:bookee/main.dart';
import 'package:bookee/domain/models.dart';
import 'package:bookee/application/entry_feedback.dart';

void main() {
  testWidgets('horizontal tab swipes preserve child gestures and selected tabs', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360,640));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    final store=LedgerDatabase(seedTransactions:false);await store.open();
    for(var i=0;i<8;i++){
      await store.save(LedgerEntry(id:'note-$i',type:'expense',category:'餐饮',note:'很长的示例速记备注 $i',date:dateKey(DateTime.now()),cents:100));
    }
    await tester.pumpWidget(LedgerApp(store));await tester.pumpAndSettle();
    int selected()=>tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex;
    final entry=find.byKey(const ValueKey('entry-tab-content'));
    await tester.dragFrom(tester.getCenter(entry),const Offset(150,0));await tester.pumpAndSettle();
    expect(selected(),0);
    await tester.tap(find.byKey(const ValueKey('choose-category-餐饮')));await tester.pumpAndSettle();
    final notes=find.byKey(const ValueKey('recent-entry-notes'));
    await tester.drag(notes,const Offset(-200,0));await tester.pumpAndSettle();
    expect(selected(),0);
    final noteScroller=find.descendant(of:notes,matching:find.byType(Scrollable));
    expect(tester.state<ScrollableState>(noteScroller).position.pixels,greaterThan(0));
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

  testWidgets('create and switch ledger and attach tags to an entry',(tester) async {
    await tester.binding.setSurfaceSize(const Size(420,900));
    final store=LedgerDatabase(seedTransactions:false);
    await store.open();
    await store.save(LedgerEntry(id:'old',type:'expense',category:'餐饮',note:'旧账单',date:dateKey(DateTime.now()),cents:100));
    await tester.pumpWidget(LedgerApp(store));await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('book-selector')));await tester.pumpAndSettle();
    await tester.tap(find.text('新建账本'));await tester.pumpAndSettle();
    expect(find.text('选择账本模板'),findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('book-template-custom')));await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField),'出行');await tester.tap(find.text('保存'));await tester.pumpAndSettle();
    expect(find.text('旧账单'),findsNothing);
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
    await tester.tap(find.byKey(const ValueKey('book-selector')));await tester.pumpAndSettle();
    await tester.tap(find.text('默认账本'));await tester.pumpAndSettle();
    expect(find.text('旧账单'),findsOneWidget);
    expect(find.text('#旅行'),findsNothing);
    await tester.binding.setSurfaceSize(null);
  });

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
    expect(find.ancestor(of:find.byType(NavigationBar),matching:find.byType(GlassPanel)),findsOneWidget);
    expect(tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,0);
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
    await tester.scrollUntilVisible(find.text('分类统计'),200,scrollable:find.byType(Scrollable).first);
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
      await tester.tap(find.text('保存资产'));await tester.pumpAndSettle();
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
