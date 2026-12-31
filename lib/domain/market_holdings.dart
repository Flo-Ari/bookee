import 'dart:convert';

import 'asset_totals.dart';
import 'currency.dart';

enum CryptoQuotes { coinMetrics, coinbase }

class MdpSettings {
  static const preferenceKey = 'mdp_settings_v1';
  static const defaults = MdpSettings();

  final CryptoQuotes cryptoProvider;
  const MdpSettings({this.cryptoProvider = CryptoQuotes.coinMetrics});

  Map<String, dynamic> toMap() => {'cryptoProvider': cryptoProvider.name};
  String encode() => jsonEncode(toMap());

  factory MdpSettings.fromMap(Map<String, dynamic> map) {
    final provider = map['cryptoProvider'];
    if (map.length != 1 || provider is! String) {
      throw const FormatException('MDP 配置无效');
    }
    try {
      return MdpSettings(cryptoProvider: CryptoQuotes.values.byName(provider));
    } on ArgumentError {
      throw const FormatException('MDP 配置无效');
    }
  }

  static MdpSettings? decode(String? raw) {
    if (raw == null) return null;
    try {
      final map = jsonDecode(raw);
      if (map is Map<String, dynamic>) return MdpSettings.fromMap(map);
    } on FormatException {
      throw const FormatException('MDP 配置无效');
    }
    throw const FormatException('MDP 配置无效');
  }

  @override
  bool operator ==(Object other) =>
      other is MdpSettings && other.cryptoProvider == cryptoProvider;

  @override
  int get hashCode => cryptoProvider.hashCode;
}

enum MarketSymbol {
  btc('BTC', 'Bitcoin'),
  spy('SPY', 'S&P 500 ETF'),
  qqq('QQQ', 'Nasdaq-100 ETF'),
  usdt('USDT', 'Tether'),
  nvda('NVDA', 'NVIDIA'),
  tsla('TSLA', 'Tesla'),
  spcx('SPCX', 'SpaceX');

  const MarketSymbol(this.ticker, this.label);
  final String ticker, label;
  String get title => '$ticker · $label';
  bool get isEtf => this == spy || this == qqq;
  bool get isStock => this == nvda || this == tsla || this == spcx;
  bool get usesEodhd => isEtf || isStock;
}

enum MarketSource { coinMetrics, eodhd, manual, preview, coinbase, eodhdClose }

/// Positive decimal quantities and USD unit prices keep full precision until
/// the final valuation is rounded to the ledger's integer hundredths.
(BigInt, BigInt) marketDecimal(String value) {
  final match =
      RegExp(r'^(\d{1,12})(?:\.(\d{1,12}))?$').firstMatch(value.trim());
  if (match == null) throw const FormatException('请输入正数，最多 12 位小数');
  final fraction = match[2] ?? '';
  final numerator = BigInt.parse(match[1]! + fraction);
  if (numerator <= BigInt.zero) throw const FormatException('数量和报价必须大于零');
  return (numerator, BigInt.from(10).pow(fraction.length));
}

class MarketQuote {
  MarketQuote(this.usdPrice, this.asOf, this.source) {
    marketDecimal(usdPrice);
  }
  final String usdPrice;
  final DateTime asOf;
  final MarketSource source;
}

class MarketMark {
  MarketMark(this.quote, this.currency, this.fxNumerator, this.fxDenominator,
      this.fxTime) {
    validCurrency(currency);
    if (fxNumerator <= BigInt.zero ||
        fxDenominator <= BigInt.zero ||
        fxNumerator.bitLength > 320 ||
        fxDenominator.bitLength > 320 ||
        (currency == 'USD' && fxNumerator != fxDenominator))
      throw const FormatException('持仓汇率无效');
  }
  final MarketQuote quote;
  final String currency;
  final BigInt fxNumerator, fxDenominator;
  final DateTime fxTime;

  int? value(String quantity, String base) {
    if (base != currency) return null;
    final (units, unitScale) = marketDecimal(quantity);
    final (price, priceScale) = marketDecimal(quote.usdPrice);
    final numerator = units * price * fxNumerator * BigInt.from(100);
    final denominator = unitScale * priceScale * fxDenominator;
    final cents =
        (numerator * BigInt.two + denominator) ~/ (denominator * BigInt.two);
    return cents <= BigInt.from(AssetTotals.maxCents) ? cents.toInt() : null;
  }

  bool staleAt(DateTime now) {
    final maxAge = switch (quote.source) {
      MarketSource.coinMetrics || MarketSource.coinbase => const Duration(minutes: 10),
      MarketSource.eodhd => const Duration(minutes: 45),
      MarketSource.eodhdClose => const Duration(days: 1),
      MarketSource.manual || MarketSource.preview => const Duration(days: 1),
    };
    return now.difference(quote.asOf) > maxAge ||
        (currency != 'USD' && now.difference(fxTime) > const Duration(days: 1));
  }

  Map<String, String> toMap() => {
        'price': quote.usdPrice,
        'asOf': quote.asOf.toUtc().toIso8601String(),
        'source': quote.source.name,
        'currency': currency,
        'fxNumerator': fxNumerator.toString(),
        'fxDenominator': fxDenominator.toString(),
        'fxTime': fxTime.toUtc().toIso8601String(),
      };
  factory MarketMark.fromMap(Map<String, dynamic> map) => MarketMark(
        MarketQuote(
            map['price'] as String,
            DateTime.parse(map['asOf'] as String),
            MarketSource.values.byName(map['source'] as String)),
        map['currency'] as String,
        BigInt.parse(map['fxNumerator'] as String),
        BigInt.parse(map['fxDenominator'] as String),
        DateTime.parse(map['fxTime'] as String),
      );
}

class MarketHolding {
  MarketHolding(this.symbol, this.quantity, {this.mark}) {
    marketDecimal(quantity);
  }
  final MarketSymbol symbol;
  final String quantity;
  final MarketMark? mark;

  static List<MarketHolding> decode(Object? items) {
    if (items is! List || items.length > MarketSymbol.values.length)
      throw const FormatException('持仓数据无效');
    final holdings = <MarketHolding>[];
    for (final item in items) {
      if (item is! Map<String, dynamic>) throw const FormatException('持仓记录无效');
      final symbol = MarketSymbol.values.byName(item['symbol'] as String);
      if (holdings.any((entry) => entry.symbol == symbol))
        throw const FormatException('持仓代码重复');
      holdings.add(MarketHolding(symbol, item['quantity'] as String,
          mark: item['mark'] == null
              ? null
              : MarketMark.fromMap(item['mark'] as Map<String, dynamic>)));
    }
    return holdings;
  }

  Map<String, dynamic> toMap() => {
        'symbol': symbol.name,
        'quantity': quantity,
        if (mark != null) 'mark': mark!.toMap()
      };
}
