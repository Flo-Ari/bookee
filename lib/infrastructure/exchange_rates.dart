import 'dart:convert';
import 'package:http/http.dart' as http;
import '../domain/currency.dart';
import '../domain/amount_draft.dart';

/// A decimal fraction, including scientific notation returned by the quote API.
class _Decimal {
  final BigInt numerator,denominator;
  _Decimal(this.numerator,this.denominator);
  factory _Decimal.parse(Object? raw){
    final text=raw?.toString()??'';
    final match=RegExp(r'^(\d{1,24})(?:\.(\d{1,24}))?(?:[eE]([+-]?\d{1,2}))?$').firstMatch(text);
    if(match==null)throw const FormatException('汇率无效');
    final fractional=match[2]??'',exponent=int.parse(match[3]??'0');
    if(exponent.abs()>24)throw const FormatException('汇率超出范围');
    final n=BigInt.parse(match[1]!+fractional);
    if(n<=BigInt.zero)throw const FormatException('汇率必须为正');
    final scale=fractional.length-exponent;
    return scale>=0?_Decimal(n,BigInt.from(10).pow(scale)):_Decimal(n*BigInt.from(10).pow(-scale),BigInt.one);
  }
}

class ExchangeQuote {
  final String from,to;
  final DateTime fetchedAt;
  final BigInt numerator,denominator; // target units per source unit
  ExchangeQuote._(this.from,this.to,this.fetchedAt,this.numerator,this.denominator);
  String get rateText=>(numerator.toDouble()/denominator.toDouble()).toStringAsPrecision(8);
  int convert(int cents){
    if(cents<=0||cents>AmountDraft.maxCents)throw const FormatException('请输入有效金额');
    final product=BigInt.from(cents)*numerator;
    final result=(product*BigInt.from(2)+denominator)~/(denominator*BigInt.from(2));
    if(result<=BigInt.zero||result>BigInt.from(AmountDraft.maxCents))throw const FormatException('换算后金额过小或超出限制');
    return result.toInt();
  }
  factory ExchangeQuote.fromUsd(Map<String,dynamic> json,String from,String to,DateTime fetchedAt){
    validCurrency(from);validCurrency(to);
    final data=json['data'];
    if(data is! Map||data['currency']!='USD'||data['rates'] is! Map)throw const FormatException('汇率数据格式错误');
    final rates=data['rates'] as Map;
    final a=_Decimal.parse(from=='USD'?'1':rates[from]),b=_Decimal.parse(to=='USD'?'1':rates[to]);
    return ExchangeQuote._(from,to,fetchedAt,b.numerator*a.denominator,b.denominator*a.numerator);
  }
}

/// Public indicative rates. No account, ledger data, or entered amounts are sent.
class ExchangeRates {
  static Future<ExchangeQuote> fetch(String from,String to,{http.Client? client})async{
    validCurrency(from);validCurrency(to);
    if(from==to)return ExchangeQuote._(from,to,DateTime.now(),BigInt.one,BigInt.one);
    final c=client??http.Client();
    try{
      final request=http.Request('GET',Uri.https('api.coinbase.com','/v2/exchange-rates',{'currency':'USD'}))..followRedirects=false;
      final res=await c.send(request).timeout(const Duration(seconds:12));
      if(res.statusCode!=200)throw StateError('汇率服务不可用（HTTP ${res.statusCode}）');
      final bytes=<int>[];
      await for(final chunk in res.stream.timeout(const Duration(seconds:12))){
        if(bytes.length+chunk.length>256*1024)throw const FormatException('汇率响应过大');
        bytes.addAll(chunk);
      }
      final data=jsonDecode(utf8.decode(bytes));
      if(data is! Map<String,dynamic>)throw const FormatException('汇率数据无效');
      return ExchangeQuote.fromUsd(data,from,to,DateTime.now());
    }finally{if(client==null)c.close();}
  }
}
