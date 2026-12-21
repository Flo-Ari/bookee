import 'package:bookee/application/book_store.dart';
import 'package:bookee/database_preview.dart';
import 'package:bookee/domain/asset_totals.dart';
import 'package:bookee/domain/market_holdings.dart';
import 'package:bookee/domain/models.dart';
import 'package:bookee/infrastructure/exchange_rates.dart';
import 'package:bookee/infrastructure/market_prices.dart';
import 'package:bookee/main.dart';
import 'package:bookee/workbook.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

final asOf = DateTime.utc(2026, 12, 21, 10, 20);

void main() {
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
        client: client, fetchFx: (from, to) async {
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
            client: client, readEtfKey: () async => null),
        throwsStateError);
    expect(calls, 0);
    final mark = await MarketPrices.refresh(MarketSymbol.qqq, 'USD',
        client: client, readEtfKey: () async => 'fixture-key');
    expect(mark.quote.source, MarketSource.eodhd);
    expect(mark.quote.asOf, asOf);
    expect(mark.value('0.125', 'USD'), 5628);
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
    await tester.tap(find.text('其他'));
    await tester.pumpAndSettle();
    expect(find.text('¥365.00'), findsOneWidget);
    expect(find.textContaining('1 项持仓无可用估值'), findsOneWidget);
    await tester.tap(find.text('市场持仓（2）'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('刷新 BTC 报价'));
    await tester.pumpAndSettle();
    expect(find.text('报价服务暂不可用'), findsOneWidget);
    expect(find.text('估值 ¥350.00'), findsOneWidget);
    await tester.tap(find.text('保存持仓'));
    await tester.pumpAndSettle();
    final holding = (await db.snapshot()).holdings!.first;
    expect(holding.mark!.quote.usdPrice, '50000');
    expect(find.text('¥365.00'), findsOneWidget);
  });
}
