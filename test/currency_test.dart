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
    testWidgets('inline currency keypad selects before amount, updates live and saves base units in ${brightness.name}',(tester)async{
      await tester.binding.setSurfaceSize(const Size(360,640));
      addTearDown(()=>tester.binding.setSurfaceSize(null));
      final store=LedgerDatabase(seedTransactions:false);await store.open();
      final snapshot=await store.snapshot();
      LedgerEntry? saved;
      final requests=<String>[];
      await tester.pumpWidget(MaterialApp(theme:bookeeTheme(brightness),home:Builder(builder:(context)=>Scaffold(body:TextButton(
        onPressed:()async{saved=await Navigator.of(context).push<LedgerEntry>(MaterialPageRoute(builder:(_)=>Editor(snapshot,LedgerService(store),
          fetchQuote:(from,to)async{requests.add(from);return ExchangeQuote.fromUsd(quoteData,from,to,DateTime(2026,12,21));})));},
        child:const Text('open'))))));
      await tester.tap(find.text('open'));await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('choose-category-餐饮')));await tester.pumpAndSettle();
      final convert=find.byKey(const ValueKey('amount-key-convert'));
      await tester.tap(convert);await tester.pumpAndSettle();
      expect(find.byType(AlertDialog),findsNothing);
      expect(requests,isEmpty);
      final source=find.byKey(const ValueKey('currency-option-USDT'));
      await tester.ensureVisible(source);await tester.pumpAndSettle();
      await tester.tap(source);await tester.pumpAndSettle();
      expect(requests,['USDT']);
      expect(find.byKey(const ValueKey('foreign-amount-display')),findsOneWidget);
      for(final key in ['1','0','0']){
        await tester.tap(find.byKey(ValueKey('amount-key-$key')));await tester.pump();
      }
      expect(find.text('¥734.69'),findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('choose-source-currency')));await tester.pumpAndSettle();
      final yen=find.byKey(const ValueKey('currency-option-JPY'));
      final list=find.byKey(const ValueKey('inline-currency-list'));
      for(var i=0;i<10&&yen.hitTestable().evaluate().isEmpty;i++){
        await tester.drag(list,const Offset(0,-160));await tester.pumpAndSettle();
      }
      expect(yen.hitTestable(),findsOneWidget);
      await tester.tap(yen.hitTestable());await tester.pumpAndSettle();
      expect(requests,['USDT','JPY']);
      expect(find.text('¥4.80'),findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('amount-key-done')));await tester.pumpAndSettle();
      expect(saved?.cents,480);expect(tester.takeException(),isNull);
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
