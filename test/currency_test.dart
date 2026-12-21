import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:bookee/application/book_store.dart';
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
  testWidgets('conversion dialog applies the fetched quote only on confirmation',(tester)async{
    int? applied;
    await tester.pumpWidget(MaterialApp(home:Builder(builder:(context)=>Scaffold(body:TextButton(
      onPressed:()async{applied=await showDialog<int>(context:context,builder:(_)=>CurrencyConversionDialog(target:'CNY',cents:10000,
        fetchQuote:(from,to)async=>ExchangeQuote.fromUsd(quoteData,from,to,DateTime(2026,12,21))));},
      child:const Text('open'))))));
    await tester.tap(find.text('open'));await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(find.byKey(const ValueKey('apply-conversion'))).onPressed,isNull);
    await tester.tap(find.text('获取最新汇率'));await tester.pumpAndSettle();
    expect(find.text('¥720.00'),findsOneWidget);
    expect(applied,isNull);
    await tester.tap(find.text('应用金额'));await tester.pumpAndSettle();
    expect(applied,72000);
  });
  for(final brightness in Brightness.values){
    testWidgets('source currency picker is actionable and clears stale quote in ${brightness.name}',(tester)async{
      await tester.binding.setSurfaceSize(const Size(360,640));
      addTearDown(()=>tester.binding.setSurfaceSize(null));
      int? applied;
      final requested=<String>[];
      await tester.pumpWidget(MaterialApp(theme:bookeeTheme(brightness),home:Builder(builder:(context)=>Scaffold(body:TextButton(
        onPressed:()async{applied=await showGlassDialog<int>(context:context,builder:(_)=>CurrencyConversionDialog(target:'CNY',cents:10000,
          fetchQuote:(from,to)async{requested.add(from);return ExchangeQuote.fromUsd(quoteData,from,to,DateTime(2026,12,21));}));},
        child:const Text('open'))))));
      await tester.tap(find.text('open'));await tester.pumpAndSettle();
      await tester.tap(find.text('获取最新汇率'));await tester.pumpAndSettle();
      expect(requested,['USD']);
      await tester.tap(find.byKey(const ValueKey('choose-source-currency')));await tester.pumpAndSettle();
      expect(find.text('选择原币种'),findsOneWidget);
      expect(find.byKey(const ValueKey('currency-option-CNY')),findsNothing);
      final list=find.byKey(const ValueKey('currency-picker-list'));
      final distant=find.byKey(const ValueKey('currency-option-AED'));
      for(var i=0;i<12&&distant.hitTestable().evaluate().isEmpty;i++){
        await tester.drag(list,const Offset(0,-180));await tester.pumpAndSettle();
      }
      expect(distant.hitTestable(),findsOneWidget);
      await tester.tap(distant.hitTestable());await tester.pumpAndSettle();
      expect(find.text('AED · 阿联酋迪拉姆'),findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('choose-source-currency')));await tester.pumpAndSettle();
      final option=find.byKey(const ValueKey('currency-option-USDT')).hitTestable();
      expect(option,findsOneWidget);
      await tester.tap(option);await tester.pumpAndSettle();
      expect(find.text('USDT · 泰达币'),findsOneWidget);
      expect(find.text('¥720.00'),findsNothing);
      expect(tester.widget<FilledButton>(find.byKey(const ValueKey('apply-conversion'))).onPressed,isNull);
      await tester.tap(find.text('获取最新汇率'));await tester.pumpAndSettle();
      expect(requested,['USD','USDT']);
      expect(find.text('¥734.69'),findsOneWidget);
      await tester.tap(find.text('应用金额'));await tester.pumpAndSettle();
      expect(applied,73469);expect(tester.takeException(),isNull);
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
