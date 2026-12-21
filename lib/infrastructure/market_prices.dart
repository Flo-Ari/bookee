import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import '../domain/market_holdings.dart';
import 'exchange_rates.dart';

typedef MarketRefresh = Future<MarketMark> Function(
    MarketSymbol symbol, String base);
typedef MarketFx = Future<ExchangeQuote> Function(String from, String to);

class MarketPrices {
  static const _storage = FlutterSecureStorage();
  static const _key = 'personal_eodhd_key';

  static Future<void> setEtfKey(String token) async {
    if (token.trim().isEmpty) {
      await _storage.delete(key: _key);
      return;
    }
    if (!RegExp(r'^[A-Za-z0-9._-]{8,128}$').hasMatch(token.trim()))
      throw const FormatException('API 密钥格式无效');
    await _storage.write(key: _key, value: token.trim());
  }

  static Future<MarketMark> refresh(MarketSymbol symbol, String base,
      {http.Client? client,
      Future<String?> Function()? readEtfKey,
      MarketFx fetchFx = ExchangeRates.fetch}) async {
    final c = client ?? http.Client();
    try {
      final MarketQuote quote;
      if (symbol == MarketSymbol.btc) {
        final data = await _get(
            c,
            Uri.https('community-api.coinmetrics.io',
                '/v4/timeseries/asset-metrics', {
              'assets': 'btc',
              'metrics': 'ReferenceRateUSD',
              'frequency': '1m',
              'limit_per_asset': '1',
            }));
        final item = (data['data'] as List).single as Map<String, dynamic>;
        if (item['asset'] != 'btc') throw const FormatException('报价代码不匹配');
        quote = MarketQuote(item['ReferenceRateUSD'] as String,
            DateTime.parse(item['time'] as String), MarketSource.coinMetrics);
      } else {
        final key = await (readEtfKey?.call() ?? _storage.read(key: _key));
        if (key == null) throw StateError('请配置个人 EODHD 密钥或手动录入收盘价');
        final ticker = '${symbol.ticker}.US';
        final item = await _get(
            c,
            Uri.https('eodhd.com', '/api/real-time/$ticker',
                {'api_token': key, 'fmt': 'json'}));
        if (item['code'] != ticker || item['timestamp'] is! int)
          throw const FormatException('报价代码或时间无效');
        quote = MarketQuote(
            item['close'].toString(),
            DateTime.fromMillisecondsSinceEpoch(
                (item['timestamp'] as int) * 1000,
                isUtc: true),
            MarketSource.eodhd);
      }
      return await value(quote, base, fetchFx: fetchFx);
    } finally {
      if (client == null) c.close();
    }
  }

  static Future<MarketMark> value(MarketQuote quote, String base,
      {MarketFx fetchFx = ExchangeRates.fetch}) async {
    if (base == 'USD')
      return MarketMark(quote, base, BigInt.one, BigInt.one, quote.asOf);
    final fx = await fetchFx('USD', base);
    if (fx.from != 'USD' || fx.to != base)
      throw const FormatException('汇率币种不匹配');
    return MarketMark(quote, base, fx.numerator, fx.denominator, fx.fetchedAt);
  }

  static Future<Map<String, dynamic>> _get(http.Client client, Uri uri) async {
    // HTTP failures can include request URIs. Keep provider credentials out of
    // the UI and logs even when a client's transport exception includes a URL.
    try {
      final request = http.Request('GET', uri)..followRedirects = false;
      final response =
          await client.send(request).timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) throw const FormatException();
      final buffer = <int>[];
      await for (final chunk
          in response.stream.timeout(const Duration(seconds: 10))) {
        if (buffer.length + chunk.length > 32768) throw const FormatException();
        buffer.addAll(chunk);
      }
      return jsonDecode(utf8.decode(buffer)) as Map<String, dynamic>;
    } catch (_) {
      throw StateError('报价服务暂不可用');
    }
  }
}
