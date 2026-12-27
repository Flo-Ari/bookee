import 'dart:convert';

enum ManualAsset { otherAsset, otherDebt, liquid, bank, property }

/// Independently maintained balances in integer cents, not transaction totals.
class AssetTotals {
  static const preferenceKey='asset_totals_v1';
  static const maxCents=999999999999;
  final int assetCents,liabilityCents;
  final Map<ManualAsset,int>? items;
  const AssetTotals(this.assetCents,this.liabilityCents):items=null;
  AssetTotals._(this.assetCents,this.liabilityCents,this.items);
  factory AssetTotals.fromItems(Map<ManualAsset,int> items){
    final assets=items.entries.where((item)=>item.key!=ManualAsset.otherDebt).fold(0,(sum,item)=>sum+item.value);
    final debts=items[ManualAsset.otherDebt]??0;
    if(!valid(assets)||!valid(debts)||items.values.any((value)=>!valid(value)))throw const FormatException('资产或负债金额无效');
    return AssetTotals._(assets,debts,Map.unmodifiable(items));
  }
  Map<ManualAsset,int> get balances=>items??{
    if(assetCents!=0)ManualAsset.otherAsset:assetCents,
    if(liabilityCents!=0)ManualAsset.otherDebt:liabilityCents,
  };
  static const zero=AssetTotals(0,0);
  int get netCents=>assetCents-liabilityCents;

  static int? parseAmount(String input){
    final m=RegExp(r'^(\d{1,10})(?:\.(\d{1,2}))?$').firstMatch(input.trim());
    if(m==null)return null;
    final cents=int.parse(m[1]!)*100+int.parse((m[2]??'').padRight(2,'0'));
    return cents<=maxCents?cents:null;
  }

  static bool valid(int value)=>value>=0&&value<=maxCents;
  String encode(){
    if(!valid(assetCents)||!valid(liabilityCents))throw ArgumentError('资产或负债金额无效');
    return jsonEncode({'assets':assetCents,'liabilities':liabilityCents,
      if(items!=null)'items':{for(final entry in items!.entries)entry.key.name:entry.value},
    });
  }
  static AssetTotals decode(String? value){
    if(value==null)return zero;
    final json=jsonDecode(value);
    if(json is! Map<String,dynamic>||json['assets'] is! int||json['liabilities'] is! int||
        !valid(json['assets'] as int)||!valid(json['liabilities'] as int)){
      throw const FormatException('资产数据格式无效');
    }
    final items=json['items'];
    if(items==null)return AssetTotals(json['assets'] as int,json['liabilities'] as int);
    if(items is! Map<String,dynamic>)throw const FormatException('资产项目无效');
    final detailed=<ManualAsset,int>{};
    for(final entry in items.entries){
      final item=ManualAsset.values.where((value)=>value.name==entry.key).firstOrNull;
      if(item==null||entry.value is! int)throw const FormatException('资产项目无效');
      detailed[item]=entry.value as int;
    }
    final totals=AssetTotals.fromItems(detailed);
    if(totals.assetCents!=json['assets']||totals.liabilityCents!=json['liabilities'])throw const FormatException('资产项目与合计不符');
    return totals;
  }
}
