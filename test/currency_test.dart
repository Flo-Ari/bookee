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
}
