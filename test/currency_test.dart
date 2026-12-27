import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:bookee/application/book_store.dart';
import 'package:bookee/application/ledger_service.dart';
import 'package:bookee/domain/models.dart';
import 'package:bookee/domain/category_rules.dart';
import 'package:bookee/infrastructure/database_preview.dart';
import 'package:bookee/infrastructure/workbook.dart';
import 'package:bookee/infrastructure/exchange_rates.dart';
import 'package:bookee/presentation/ledger_app.dart';

Map<String,dynamic> get quoteData=>{'data':{'currency':'USD','rates':{'CNY':'7.2','JPY':'150','USDT':'0.98','USDC':'1.001','EUR':'0.9'}}};
void main(){
  test('stablecoin quote uses actual rates; cross conversion rounds only once',()async{
    final mock=MockClient((request)async{
      expect(request.url.toString(),'https://api.coinbase.com/v2/exchange-rates?currency=USD');
      expect(request.body,isEmpty);
      return http.Response(jsonEncode(quoteData),200);
    });
    final q=await ExchangeRates.fetch('USDT','CNY',client:mock);
    expect(q.convert(10000),73469);
    final yen=ExchangeQuote.fromUsd(quoteData,'JPY','CNY',DateTime(2026));
    expect(yen.convert(10000),480);
    expect(ExchangeQuote.fromUsd(quoteData,'USD','CNY',DateTime(2026)).convert(1),7);
    expect(()=>ExchangeQuote.fromUsd(quoteData,'CAD','CNY',DateTime(2026)),throwsFormatException);
    await expectLater(ExchangeRates.fetch('USD','CNY',client:MockClient((_)async=>http.Response('error',503))),throwsStateError);
    mock.close();
  });
  test('currency persisted independently and survives XLSX; existing amounts never reinterpreted',()async{
    final root=LedgerDatabase(seedTransactions:false);await root.open();
    await root.replace(LedgerSnapshot([],[],{'expense':['餐饮','其他'],'income':['其他']}));
    final store=BookStore(root);await store.initialize();
    expect((await store.snapshot()).baseCurrency,'CNY');
    await store.setBaseCurrency('USD');
    final entry=LedgerEntry(id:'u',type:'expense',category:'餐饮',note:'',date:'2026-12-01',cents:1234);
    await store.save(entry);
    await expectLater(store.setBaseCurrency('CNY'),throwsStateError);
    await store.replace(CategoryRules.edit(await store.snapshot(),'expense','餐饮','吃饭','food'));
    expect((await store.snapshot()).baseCurrency,'USD');
    expect((await store.snapshot()).entries.single.cents,1234);
    await store.create('港币');
    expect((await store.snapshot()).baseCurrency,'CNY');
    await store.setBaseCurrency('HKD');
    final id=store.active;
    final saved=LedgerWorkbook.decode(LedgerWorkbook.encode(await store.fullSnapshot()));
    expect(saved.baseCurrency,'USD');
    expect(saved.entries.single.cents,1234);
    expect(saved.books!.single.data.baseCurrency,'HKD');
    final reopened=BookStore(root);await reopened.initialize();
    expect((await reopened.snapshot()).baseCurrency,'HKD');
    await store.restoreLibrary(saved);await store.select(id);
    expect((await store.snapshot()).baseCurrency,'HKD');
    await store.select('default');expect((await store.snapshot()).baseCurrency,'USD');
  });
  for(final brightness in Brightness.values){
    testWidgets("conversion keeps the editor stable and saves quoted units in ${brightness.name}",(tester)async{
      final size=brightness==Brightness.light?const Size(420,740):const Size(360,640);
      await tester.binding.setSurfaceSize(size);
      addTearDown(()=>tester.binding.setSurfaceSize(null));
      final store=LedgerDatabase(seedTransactions:false);await store.open();
      final snapshot=await store.snapshot();
      final entry=LedgerEntry(id:"fx",type:"expense",category:"餐饮",note:"出差",date:"2026-12-21",cents:1234,tags:["旅行"]);
      LedgerEntry? saved;
      final requests=<String>[];
      await tester.pumpWidget(MaterialApp(theme:bookeeTheme(brightness),home:Builder(builder:(context)=>Scaffold(body:TextButton(
        onPressed:()async{saved=await Navigator.of(context).push<LedgerEntry>(MaterialPageRoute(builder:(_)=>Editor(snapshot,LedgerService(store),
          initial:entry,fetchQuote:(from,to)async{requests.add(from);return ExchangeQuote.fromUsd(quoteData,from,to,DateTime(2026,12,21));})));},
        child:const Text("open"))))));
      await tester.tap(find.text("open"));await tester.pumpAndSettle();

      final convert=find.byKey(const ValueKey("amount-key-convert"));
      final source=find.byKey(const ValueKey("choose-source-currency"));
      final menu=find.byKey(const ValueKey("source-currency-menu"));
      final firstKey=find.byKey(const ValueKey("amount-key-7"));
      final stableControls=[
        convert,find.descendant(of:convert,matching:find.byIcon(Icons.currency_exchange)),
        find.byKey(const ValueKey("entry-date")),find.byKey(const ValueKey("entry-note")),
        find.byKey(const ValueKey("choose-category-餐饮")),find.text("#旅行"),find.byTooltip("编辑标签（1）"),
      ];
      final originalRects=stableControls.map(tester.getRect).toList();
      void expectStable(){
        expect(stableControls.map(tester.getRect),originalRects);
        expect(find.text("出差"),findsOneWidget);
      }

      await tester.tap(convert);await tester.pumpAndSettle();
      expectStable();
      expect(menu,findsNothing);
      expect(find.descendant(of:source,matching:find.text("USD · 美元")),findsOneWidget);
      expect(requests,["USD"]);
      expect(tester.getRect(firstKey).top,greaterThan(tester.getRect(source).bottom));

      await tester.tap(convert);await tester.pumpAndSettle();
      expectStable();
      expect(find.text("¥12.34"),findsOneWidget);
      await tester.tap(convert);await tester.pumpAndSettle();
      for(final key in ["1","0","0"]){
        await tester.tap(find.byKey(ValueKey("amount-key-$key")));await tester.pump();
      }
      expect(find.text("¥720.00"),findsOneWidget);

      final sourceRect=tester.getRect(source);
      final digitRect=tester.getRect(firstKey);
      await tester.tap(source);await tester.pumpAndSettle();
      final menuRect=tester.getRect(menu);
      expect(menuRect.height,greaterThanOrEqualTo(132));
      expect(menuRect.width,sourceRect.width);
      expect((menuRect.top-sourceRect.bottom-4).abs()<.01||(menuRect.bottom-sourceRect.top+4).abs()<.01,isTrue);
      expect(find.byKey(const ValueKey('currency-option-USD')).hitTestable(),findsOneWidget);
      expect(find.byKey(const ValueKey('currency-option-USDT')).hitTestable(),findsOneWidget);
      expect(find.byKey(const ValueKey('currency-option-USDC')).hitTestable(),findsOneWidget);
      expectStable();
      expect(tester.getRect(firstKey),digitRect);

      await tester.tapAt(const Offset(8,90));await tester.pumpAndSettle();
      expect(menu,findsNothing);
      expectStable();
      await tester.tap(source);await tester.pumpAndSettle();
      final yen=find.byKey(const ValueKey("currency-option-JPY"));
      await tester.dragUntilVisible(yen.hitTestable(),menu,const Offset(0,-48));
      await tester.tap(yen.hitTestable());await tester.pumpAndSettle();
      expect(requests,["USD","USD","JPY"]);
      expect(menu,findsNothing);
      expectStable();
      expect(find.text("¥4.80"),findsOneWidget);
      final keypad=find.byKey(const ValueKey('amount-keypad'));
      final category=find.byKey(const ValueKey('amount-category'));
      expect(tester.getCenter(category).dx,closeTo(size.width/2,.01));
      final collapse=find.byKey(const ValueKey('toggle-entry-keypad'));
      expect(tester.widget<Icon>(find.descendant(of:collapse,matching:find.byIcon(Icons.arrow_drop_down))).color,Colors.black);
      await tester.tap(collapse);await tester.pumpAndSettle();
      expect(keypad,findsNothing);
      expect(find.text('#旅行'),findsOneWidget);
      await tester.tap(collapse);await tester.pumpAndSettle();
      expectStable();
      expect(find.text("¥4.80"),findsOneWidget);
      await tester.tap(find.byKey(const ValueKey("amount-key-done")));await tester.pumpAndSettle();
      expect(saved?.cents,480);
      expect(saved?.note,entry.note);
      expect(saved?.tags,entry.tags);
      expect(saved?.date,entry.date);
      expect(saved?.category,entry.category);
      expect(tester.takeException(),isNull);
    });
    testWidgets('regular glass menu is readable and selectable in ${brightness.name}',(tester)async{
      await tester.binding.setSurfaceSize(const Size(360,640));
      addTearDown(()=>tester.binding.setSurfaceSize(null));
      var value='A';
      await tester.pumpWidget(MaterialApp(theme:bookeeTheme(brightness),home:Scaffold(body:StatefulBuilder(builder:(context,setState)=>
        Align(alignment:Alignment.topCenter,child:CompactChoice<String>(value:value,values:const ['A','B','C'],
          label:(v)=>v,onChange:(v)=>setState(()=>value=v)))))));
      await tester.tap(find.text('A'));await tester.pumpAndSettle();
      final menu=find.byKey(const ValueKey('glass-choice-menu'));
      expect(menu,findsOneWidget);
      final panel=tester.widget<GlassPanel>(menu);
      expect(panel.blur,isTrue);expect(panel.elevated,isTrue);
      final text=find.descendant(of:menu,matching:find.text('B'));
      expect(tester.widget<Text>(text).style!.color,Colors.white);
      expect(tester.getSize(menu).width,lessThan(200));
      await tester.tap(text);await tester.pumpAndSettle();
      expect(value,'B');expect(menu,findsNothing);
      expect(tester.takeException(),isNull);
    });
  }

}
