import 'dart:typed_data';

import 'package:bookee/application/book_store.dart';
import 'package:bookee/database_preview.dart';
import 'package:bookee/domain/asset_totals.dart';
import 'package:bookee/domain/market_holdings.dart';
import 'package:bookee/domain/models.dart';
import 'package:bookee/infrastructure/exchange_rates.dart';
import 'package:bookee/infrastructure/market_prices.dart';
import 'package:bookee/main.dart';
import 'package:bookee/workbook.dart';
import 'package:excel/excel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

final asOf = DateTime.utc(2026, 12, 21, 10, 20);

void main() {
  test('USDT uses a trade quote and free ETF close has its own source',()async{
    final calls=<String>[];
    final client=MockClient((request)async{
      calls.add(request.url.path);
      if(request.url.host=='api.exchange.coinbase.com')return http.Response('{"price":"0.9985","time":"2026-12-21T10:20:00Z"}',200);
      if(request.url.path.startsWith('/api/real-time/'))return http.Response('',403);
      return http.Response('[{"date":"2026-12-21","close":450.25}]',200);
    });
    final tether=await MarketPrices.refresh(MarketSymbol.usdt,'USD',client:client,crypto:CryptoQuotes.coinbase);
    expect(tether.quote.source,MarketSource.coinbase);
    expect(tether.value('1000','USD'),99850);
    final etf=await MarketPrices.refresh(MarketSymbol.qqq,'USD',client:client,readEodhdKey:()async=>'fixture-key');
    expect(etf.quote.source,MarketSource.eodhdClose);
    expect(etf.quote.asOf,DateTime.utc(2026,12,21));
    expect(calls,['/products/USDT-USD/ticker','/api/real-time/QQQ.US','/api/eod/QQQ.US']);
  });

  test('legacy assets migrate without creating token units and XLSX v9 preserves item balances',()async{
    final db=LedgerDatabase(seedTransactions:false);await db.open();
    final legacy=const AssetTotals(32500,4500);
    final old=LedgerWorkbook.decode(LedgerWorkbook.encode(copySnapshot(await db.snapshot(),assets:legacy)));
    expect(old.assetTotals!.balances,{ManualAsset.otherAsset:32500,ManualAsset.otherDebt:4500});
    expect(old.holdings,isNull);
    final totals=AssetTotals.fromItems({...old.assetTotals!.balances,ManualAsset.liquid:1000});
    final mark=MarketMark(MarketQuote('0.9985',asOf,MarketSource.coinbase),'CNY',BigInt.from(7),BigInt.one,asOf);
    final upgraded=LedgerWorkbook.decode(LedgerWorkbook.encode(copySnapshot(old,assets:totals,holdings:[MarketHolding(MarketSymbol.usdt,'75.25',mark:mark)])));
    await db.replace(upgraded);
    final restored=await db.snapshot();
    expect(restored.assetTotals!.items,totals.items);
    expect(restored.assetTotals!.netCents,29000);
    expect(restored.holdings!.single.symbol,MarketSymbol.usdt);
    expect(restored.holdings!.single.mark!.value('75.25','CNY'),52596);
    expect(()=>AssetTotals.decode('{"assets":500,"liabilities":0,"items":{"liquid":100}}'),throwsFormatException);
  });

  test(
      'fractional market and FX value round once, and tiny values are known zero',
      () async {
    final client = MockClient((request) async {
      expect(request.url.host, 'community-api.coinmetrics.io');
      expect(request.url.queryParameters['assets'], 'btc');
      return http.Response(
          '''{"data":[{"asset":"btc","time":"2026-12-21T10:20:00.000Z","ReferenceRateUSD":"45555.19"}]}''',
          200);
    });
    final mark = await MarketPrices.refresh(MarketSymbol.btc, 'CNY',
        client: client, crypto:CryptoQuotes.coinMetrics,fetchFx: (from, to) async {
      expect((from, to), ('USD', 'CNY'));
      return ExchangeQuote.fromUsd({
        'data': {
          'currency': 'USD',
          'rates': {'CNY': '7.2'}
        }
      }, from, to, asOf);
    });
    expect(mark.value('0.00001', 'CNY'), 328);
    expect(mark.value('0.000000000001', 'CNY'), 0);
    expect(mark.value('0.00001', 'USD'), isNull);
    expect(mark.quote.asOf, asOf);
    expect(mark.staleAt(asOf.add(const Duration(minutes: 11))), isTrue);
  });

  test('ETF uses the delayed quote timestamp and does not fetch without a key',
      () async {
    var calls = 0;
    final client = MockClient((request) async {
      calls++;
      expect(request.url.host, 'eodhd.com');
      expect(request.url.path, '/api/real-time/QQQ.US');
      expect(request.url.queryParameters['api_token'], 'fixture-key');
      return http.Response(
          '{"code":"QQQ.US","close":450.25,"timestamp":${asOf.millisecondsSinceEpoch ~/ 1000}}',
          200);
    });
    await expectLater(
        MarketPrices.refresh(MarketSymbol.qqq, 'USD',
            client: client, readEodhdKey: () async => null),
        throwsStateError);
    expect(calls, 0);
    final mark = await MarketPrices.refresh(MarketSymbol.qqq, 'USD',
        client: client, readEodhdKey: () async => 'fixture-key');
    expect(mark.quote.source, MarketSource.eodhd);
    expect(mark.quote.asOf, asOf);
    expect(mark.value('0.125', 'USD'), 5628);
  });

  test('Nasdaq shares use their own USD quote and the ledger FX rate', () async {
    final paths=<String>[];
    final client=MockClient((request) async {
      expect(request.url.host,'eodhd.com');
      paths.add(request.url.path);
      final ticker=request.url.pathSegments.last;
      if(ticker=='SPCX.US'&&request.url.path.contains('/real-time/')) {
        return http.Response('{"code":"SPCX.US","close":"NA","timestamp":"NA"}',200);
      }
      if(ticker=='SPCX.US') {
        return http.Response('[{"date":"2026-12-21","close":160}]',200);
      }
      return http.Response('{"code":"$ticker","close":200,"timestamp":${asOf.millisecondsSinceEpoch ~/ 1000}}',200);
    });
    for(final symbol in [MarketSymbol.nvda,MarketSymbol.tsla,MarketSymbol.spcx]) {
      final mark=await MarketPrices.refresh(symbol,'CNY',
        client:client, readEodhdKey:() async => 'fixture-key', crypto:CryptoQuotes.coinbase,
        fetchFx:(from,to) async => ExchangeQuote.fromUsd({
          'data': {'currency':'USD','rates':{'CNY':'7.2'}}
        },from,to,asOf));
      final spcx=symbol==MarketSymbol.spcx;
      expect(mark.quote.source,spcx?MarketSource.eodhdClose:MarketSource.eodhd);
      expect(mark.value('0.125','CNY'),spcx?14400:18000);
    }
    expect(paths,[
      '/api/real-time/NVDA.US','/api/real-time/TSLA.US',
      '/api/real-time/SPCX.US','/api/eod/SPCX.US',
    ]);
  });

  test('SPCX never takes a different ticker and provides a manual option when missing', () async {
    final wrongTicker=MockClient((_) async => http.Response(
      '{"code":"TSLA.US","close":200,"timestamp":${asOf.millisecondsSinceEpoch ~/ 1000}}',200));
    await expectLater(MarketPrices.refresh(MarketSymbol.spcx,'USD',client:wrongTicker,
      readEodhdKey:() async => 'fixture-key'),throwsFormatException);
    final unavailable=MockClient((_) async => http.Response('',404));
    await expectLater(MarketPrices.refresh(MarketSymbol.spcx,'USD',client:unavailable,
      readEodhdKey:() async => 'fixture-key'),throwsA(isA<StateError>().having(
        (error)=>error.message,'message',contains('手动录入参考价'))));
  });

  test('stock holdings and USD marks restore across ledgers without relabeling older exports', () async {
    final db=LedgerDatabase(seedTransactions:false);
    await db.open();
    final books=BookStore(db);
    await books.initialize();
    await books.saveHoldings([MarketHolding(MarketSymbol.usdt,'2.5')]);
    final before=LedgerWorkbook.encode(await books.fullSnapshot());
    String version(List<int> bytes)=>Excel.decodeBytes(bytes)['Meta'].rows[1][1]!.value.toString();
    expect(version(before),'9');
    final mark=MarketMark(MarketQuote('160',asOf,MarketSource.manual),
      'USD',BigInt.one,BigInt.one,asOf);
    await books.create('股票账本');
    await books.setBaseCurrency('USD');
    await books.saveHoldings([
      MarketHolding(MarketSymbol.nvda,'0.125'),MarketHolding(MarketSymbol.tsla,'0.75'),
      MarketHolding(MarketSymbol.spcx,'0.375',mark:mark),
    ]);
    final after=LedgerWorkbook.encode(await books.fullSnapshot());
    expect(version(after),'10');
    final mislabeled=Excel.decodeBytes(after);
    mislabeled['Meta'].cell(CellIndex.indexByString('B2')).value=IntCellValue(9);
    expect(()=>LedgerWorkbook.decode(Uint8List.fromList(mislabeled.encode()!)),throwsFormatException);
    await books.restoreLibrary(LedgerWorkbook.decode(before));
    expect((await books.snapshot()).holdings!.single.symbol,MarketSymbol.usdt);
    await books.restoreLibrary(LedgerWorkbook.decode(after));
    final snapshot=await books.fullSnapshot();
    final holdings=snapshot.books!.single.data.holdings!;
    expect(holdings.map((holding)=>holding.symbol),[MarketSymbol.nvda,MarketSymbol.tsla,MarketSymbol.spcx]);
    expect(holdings.last.mark!.quote.source,MarketSource.manual);
    expect(holdings.last.mark!.value(holdings.last.quantity,'USD'),6000);
    expect(snapshot.holdings!.single.quantity,'2.5');
  });

  test(
      'versioned workbook restores holdings once and preserves them on older restores',
      () async {
    final db = LedgerDatabase(seedTransactions: false);
    await db.open();
    final books = BookStore(db);
    await books.initialize();
    final old = LedgerWorkbook.decode(
        LedgerWorkbook.encode(await books.fullSnapshot()));
    final mark = MarketMark(MarketQuote('500', asOf, MarketSource.manual),
        'CNY', BigInt.from(7), BigInt.one, asOf);
    await books
        .saveHoldings([MarketHolding(MarketSymbol.spy, '0.25', mark: mark)]);
    await books.create('单独账本');
    await books.saveHoldings([MarketHolding(MarketSymbol.qqq, '0.125')]);
    final workbook = LedgerWorkbook.decode(
        LedgerWorkbook.encode(await books.fullSnapshot()));
    expect(workbook.holdings!.single.mark!.value('0.25', 'CNY'), 87500);
    expect(
        workbook.books!.single.data.holdings!.single.symbol, MarketSymbol.qqq);
    await books.restoreLibrary(old);
    expect((await books.snapshot()).holdings!.single.symbol, MarketSymbol.spy);
    await books.saveHoldings([]);
    await books.restoreLibrary(workbook);
    expect((await books.snapshot()).holdings!.single.quantity, '0.25');
    expect((await books.snapshot()).assetTotals?.assetCents ?? 0, 0);
  });

  testWidgets(
      'Assets summary counts local holdings once, and a failed refresh preserves the cached mark',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = LedgerDatabase(seedTransactions: false);
    await db.open();
    await db.replace(copySnapshot(await db.snapshot(),
        assets: const AssetTotals(2000, 500),
        holdings: [
          MarketHolding(MarketSymbol.btc, '0.001',
              mark: MarketMark(
                  MarketQuote('50000', asOf, MarketSource.coinMetrics),
                  'CNY',
                  BigInt.from(7),
                  BigInt.one,
                  asOf)),
          MarketHolding(MarketSymbol.spy, '0.1'),
        ]));
    await tester.pumpWidget(LedgerApp(db,
        previewMarket: (_, __) async => throw StateError('报价服务暂不可用')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('其他').last);
    await tester.pumpAndSettle();
    expect(find.text('—'), findsNWidgets(2));
    expect(find.text('估值不可用'), findsOneWidget);
    expect(find.textContaining('合计仅含'),findsNothing);
    final refresh=find.byKey(const ValueKey('refresh-market-quotes'));
    final providers=find.byKey(const ValueKey('market-data-providers'));
    final entry=find.byKey(const ValueKey('open-asset-entry'));
    expect(tester.getCenter(providers).dx,lessThan(tester.getCenter(entry).dx));
    expect(tester.getCenter(entry).dx,lessThan(tester.getCenter(refresh).dx));
    await tester.tap(providers);await tester.pumpAndSettle();
    expect(find.text('MDP · 行情来源'),findsOneWidget);
    expect(find.textContaining('自动报价'),findsNothing);
    await tester.tap(find.text('完成'));await tester.pumpAndSettle();
    await tester.tap(refresh);await tester.pumpAndSettle();
    expect(find.textContaining('最近尝试'),findsOneWidget);
    expect(find.textContaining('已保留先前报价'),findsOneWidget);
    await tester.tap(find.text(MarketSymbol.btc.title));
    await tester.pumpAndSettle();
    await tester.tap(find.text('刷新 BTC 报价'));
    await tester.pumpAndSettle();
    expect(find.text('报价服务暂不可用'), findsOneWidget);
    expect(find.text('估值 ¥350.00'), findsOneWidget);
    await tester.tap(find.text('保存资产'));
    await tester.pumpAndSettle();
    final holding = (await db.snapshot()).holdings!.singleWhere((item)=>item.symbol==MarketSymbol.btc);
    expect(holding.mark!.quote.usdPrice, '50000');
    expect(find.text('¥350.00'), findsOneWidget);
  });

  testWidgets('compact asset entry selects and values a fractional ETF', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360,640));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    final db=LedgerDatabase(seedTransactions:false);
    await db.open();
    await db.replace(copySnapshot(await db.snapshot(),assets:const AssetTotals(2000,500)));
    await tester.pumpWidget(LedgerApp(db,previewMarket:(symbol,base) async {
      expect(symbol,MarketSymbol.qqq);
      expect(base,'CNY');
      return MarketMark(MarketQuote('400',asOf,MarketSource.preview),base,BigInt.from(7),BigInt.one,asOf);
    }));
    await tester.pumpAndSettle();
    await tester.tap(find.text('其他').last);await tester.pumpAndSettle();
    final open=find.byKey(const ValueKey('open-asset-entry'));
    await tester.ensureVisible(open);
    await tester.tap(open);await tester.pumpAndSettle();
    expect(find.text('选择资产项目'),findsOneWidget);
    final qqq=find.byKey(const ValueKey('asset-project-QQQ'));
    await tester.ensureVisible(qqq);
    await tester.tap(qqq);await tester.pumpAndSettle();
    expect(find.byIcon(Icons.stacked_line_chart),findsOneWidget);
    expect(find.byKey(const ValueKey('asset-input')),findsNothing);
    await tester.enterText(find.byKey(const ValueKey('holding-quantity-QQQ')),'0.125');
    await tester.tap(find.text('刷新 QQQ 报价'));await tester.pumpAndSettle();
    expect(find.text('估值 ¥350.00'),findsOneWidget);
    expect(find.textContaining('ETF 延迟报价或收盘价'),findsOneWidget);
    await tester.tap(find.text('保存资产'));await tester.pumpAndSettle();
    final snapshot=await db.snapshot();
    expect(snapshot.holdings!.single.quantity,'0.125');
    expect(snapshot.assetTotals!.assetCents,2000);
    expect(find.byType(Celebration,skipOffstage:false),findsNothing);
    expect(find.text('¥365.00'),findsOneWidget);
  });

  testWidgets('compact picker scrolls to all three equities and saves a fractional SPCX position', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360,640));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    final db=LedgerDatabase(seedTransactions:false);
    await db.open();
    await tester.pumpWidget(LedgerApp(db,previewMarket:(symbol,base) async {
      expect((symbol,base),(MarketSymbol.spcx,'CNY'));
      return MarketMark(MarketQuote('160',asOf,MarketSource.preview),base,BigInt.from(72),BigInt.from(10),asOf);
    }));
    await tester.pumpAndSettle();
    await tester.tap(find.text('其他').last);
    await tester.pumpAndSettle();
    final open=find.byKey(const ValueKey('open-asset-entry'));
    await tester.ensureVisible(open);
    await tester.tap(open);
    await tester.pumpAndSettle();
    for(final (symbol,icon) in [(MarketSymbol.nvda,Icons.memory),(MarketSymbol.tsla,Icons.electric_car),
      (MarketSymbol.spcx,Icons.rocket_launch)]) {
      final option=find.byKey(ValueKey('asset-project-${symbol.ticker}'));
      await tester.ensureVisible(option);
      expect(find.descendant(of:option,matching:find.byIcon(icon)),findsOneWidget);
      expect(find.descendant(of:option,matching:find.text(symbol.title)),findsOneWidget);
    }
    await tester.tap(find.byKey(const ValueKey('asset-project-SPCX')));
    await tester.pumpAndSettle();
    expect(find.text('录入参考价'),findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('holding-quantity-SPCX')),'0.125');
    await tester.tap(find.text('刷新 SPCX 报价'));
    await tester.pumpAndSettle();
    expect(find.text('估值 ¥144.00'),findsOneWidget);
    await tester.tap(find.text('保存资产'));
    await tester.pumpAndSettle();
    final holding=(await db.snapshot()).holdings!.single;
    expect(holding.symbol,MarketSymbol.spcx);
    expect(holding.quantity,'0.125');
  });
}
