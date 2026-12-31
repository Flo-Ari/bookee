import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import '../domain/ledger_store.dart';
import '../domain/market_holdings.dart';
import 'exchange_rates.dart';

export '../domain/market_holdings.dart' show CryptoQuotes, MdpSettings;

typedef MarketRefresh = Future<MarketMark> Function(
    MarketSymbol symbol, String base);
typedef MarketFx = Future<ExchangeQuote> Function(String from, String to);

abstract interface class MdpSecretStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class SecureMdpSecretStore implements MdpSecretStore {
  const SecureMdpSecretStore();
  static const _storage = FlutterSecureStorage();

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

class MemoryMdpSecretStore implements MdpSecretStore {
  final _values = <String, String>{};

  @override
  Future<String?> read(String key) async => _values[key];

  @override
  Future<void> write(String key, String value) async {
    _values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    _values.remove(key);
  }
}

class _QuoteHttpError implements Exception {
  const _QuoteHttpError(this.status);
  final int status;
}

class MarketPrices {
  static const _defaultSecrets = SecureMdpSecretStore();
  static const _key = 'personal_eodhd_key';
  static const _crypto = 'market_crypto_provider';

  static Future<MdpSettings> loadPersonalSettings(LedgerStore store,
      {MdpSecretStore? secrets}) async {
    final stored = MdpSettings.decode(await store.preference(MdpSettings.preferenceKey));
    if (stored != null) return stored;

    final String? legacy;
    try {
      legacy = await (secrets ?? _defaultSecrets).read(_crypto);
    } catch (_) {
      return MdpSettings.defaults;
    }
    for (final provider in CryptoQuotes.values) {
      if (provider.name == legacy) {
        final settings = MdpSettings(cryptoProvider: provider);
        await store.setPreference(MdpSettings.preferenceKey, settings.encode());
        return settings;
      }
    }
    return MdpSettings.defaults;
  }

  static Future<void> savePersonalSettings(LedgerStore store, MdpSettings settings,
      {MdpSecretStore? secrets}) async {
    await store.setPreference(MdpSettings.preferenceKey, settings.encode());
    try {
      await setCryptoProvider(settings.cryptoProvider, secrets: secrets);
    } catch (_) {
      // The SQLite preference is authoritative.
    }
  }

  static Future<CryptoQuotes> cryptoProvider({MdpSecretStore? secrets}) async =>
      await (secrets ?? _defaultSecrets).read(_crypto)==CryptoQuotes.coinbase.name
          ? CryptoQuotes.coinbase : CryptoQuotes.coinMetrics;
  static Future<void> setCryptoProvider(CryptoQuotes provider,
      {MdpSecretStore? secrets}) =>
      (secrets ?? _defaultSecrets).write(_crypto, provider.name);

  static Future<String?> _readKey(MdpSecretStore? secrets,
      {Future<String?> Function()? readEodhdKey}) async {
    try {
      return await (readEodhdKey?.call() ?? (secrets ?? _defaultSecrets).read(_key));
    } catch (_) {
      throw StateError('无法读取 EODHD 密钥');
    }
  }

  static Future<bool> hasEodhdKey({MdpSecretStore? secrets}) async =>
      (await _readKey(secrets))?.isNotEmpty ?? false;

  static Future<void> setEodhdKey(String token, {MdpSecretStore? secrets}) async {
    final value = token.trim();
    if (value.isEmpty) {
      await clearEodhdKey(secrets: secrets);
      return;
    }
    if (!RegExp(r'^[A-Za-z0-9._-]{8,128}$').hasMatch(value)) {
      throw const FormatException('API 密钥格式无效');
    }
    try {
      await (secrets ?? _defaultSecrets).write(_key, value);
    } catch (_) {
      throw StateError('无法保存 EODHD 密钥');
    }
  }

  static Future<void> clearEodhdKey({MdpSecretStore? secrets}) async {
    try {
      await (secrets ?? _defaultSecrets).delete(_key);
    } catch (_) {
      throw StateError('无法清除 EODHD 密钥');
    }
  }

  static Future<MarketMark> refresh(MarketSymbol symbol, String base,
      {http.Client? client,
      Future<String?> Function()? readEodhdKey,
      CryptoQuotes? crypto,
      LedgerStore? store,
      MdpSecretStore? secrets,
      MarketFx fetchFx = ExchangeRates.fetch}) async {
    final c = client ?? http.Client();
    try {
      final MarketQuote quote;
      if (symbol.usesEodhd) {
        final key = await _readKey(secrets, readEodhdKey: readEodhdKey);
        if (key == null || key.isEmpty) {
          throw StateError('请在 MDP 配置个人 EODHD 密钥，或手动录入参考价');
        }
        quote = await _usQuote(c, symbol, key);
      } else if ((crypto ?? (store != null
          ? (await loadPersonalSettings(store, secrets: secrets)).cryptoProvider
          : await cryptoProvider(secrets: secrets))) == CryptoQuotes.coinMetrics) {
        final data = await _get(
            c,
            Uri.https('community-api.coinmetrics.io',
                '/v4/timeseries/asset-metrics', {
              'assets': symbol.name,
              'metrics': 'ReferenceRateUSD',
              'frequency': '1m',
              'limit_per_asset': '1',
            })) as Map<String,dynamic>;
        final item = (data['data'] as List).single as Map<String, dynamic>;
        if (item['asset'] != symbol.name) throw const FormatException('报价代码不匹配');
        quote = MarketQuote(item['ReferenceRateUSD'] as String,
            DateTime.parse(item['time'] as String), MarketSource.coinMetrics);
      } else {
        final item=await _get(c,Uri.https('api.exchange.coinbase.com','/products/${symbol.ticker}-USD/ticker')) as Map<String,dynamic>;
        quote=MarketQuote(item['price'] as String,DateTime.parse(item['time'] as String),MarketSource.coinbase);
      }
      return await value(quote, base, fetchFx: fetchFx);
    } on _QuoteHttpError catch(e){
      if(e.status==429)throw StateError('行情请求达到服务商限额');
      if(e.status==401||e.status==403)throw StateError('行情授权失败，请检查 MDP 配置');
      if(e.status==402&&symbol.usesEodhd)throw StateError('当前 EODHD 套餐无此报价权限，可手动录入参考价');
      if(e.status==404&&symbol.usesEodhd)throw StateError('该代码暂无报价，可手动录入参考价');
      throw StateError('报价服务暂不可用');
    } finally {
      if (client == null) c.close();
    }
  }

  static Future<MarketQuote> _usQuote(http.Client client,MarketSymbol symbol,String key)async{
    final ticker='${symbol.ticker}.US';
    try{
      final item=await _get(client,Uri.https('eodhd.com','/api/real-time/$ticker',{'api_token':key,'fmt':'json'})) as Map<String,dynamic>;
      if(item['code']!=ticker)throw const FormatException('报价代码不匹配');
      final close=item['close'],timestamp=item['timestamp'];
      if(close!=null&&close!='NA'&&timestamp!=null&&timestamp!='NA'){
        if(timestamp is! int||timestamp<=0)throw const FormatException('报价时间无效');
        return MarketQuote(close.toString(),DateTime.fromMillisecondsSinceEpoch(timestamp*1000,isUtc:true),MarketSource.eodhd);
      }
    }on _QuoteHttpError catch(e){
      if(![402,403,404].contains(e.status))rethrow;
    }
    final start=DateTime.now().toUtc().subtract(const Duration(days:14)).toIso8601String().substring(0,10);
    final history=await _get(client,Uri.https('eodhd.com','/api/eod/$ticker',{'api_token':key,'fmt':'json','from':start,'order':'d'})) as List;
    if(history.isEmpty)throw StateError('没有可用的收盘价，可手动录入参考价');
    final latest=history.first as Map<String,dynamic>;
    final date=DateTime.tryParse('${latest['date']}T00:00:00Z');
    if(date==null)throw const FormatException('报价时间无效');
    return MarketQuote(latest['close'].toString(),date,MarketSource.eodhdClose);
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

  static Future<Object?> _get(http.Client client, Uri uri) async {
    // HTTP failures can include request URIs. Keep provider credentials out of
    // the UI and logs even when a client's transport exception includes a URL.
    try {
      final request = http.Request('GET', uri)..followRedirects = false;
      final response =
          await client.send(request).timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) throw _QuoteHttpError(response.statusCode);
      final buffer = <int>[];
      await for (final chunk
          in response.stream.timeout(const Duration(seconds: 10))) {
        if (buffer.length + chunk.length > 32768) throw const FormatException();
        buffer.addAll(chunk);
      }
      return jsonDecode(utf8.decode(buffer));
    }on _QuoteHttpError{
      rethrow;
    } catch (_) {
      throw StateError('报价服务暂不可用');
    }
  }
}
