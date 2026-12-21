/// The ledger stores hundredths of its base unit, including JPY and stablecoins.
const currencies=<String,String>{
  'CNY':'人民币','USD':'美元','EUR':'欧元','HKD':'港币','JPY':'日元','GBP':'英镑',
  'SGD':'新加坡元','AUD':'澳元','CAD':'加拿大元','CHF':'瑞士法郎',
  'KRW':'韩元','PHP':'菲律宾比索','THB':'泰铢','MYR':'马来西亚林吉特',
  'TWD':'新台币','AED':'阿联酋迪拉姆','USDT':'泰达币','USDC':'美元稳定币',
};
String validCurrency(Object? value){
  if(value==null)return 'CNY';
  if(value is! String||!currencies.containsKey(value))throw const FormatException('不支持的基础货币');
  return value;
}
String currencyPrefix(String code)=>code=='CNY'?'¥':'$code ';
String currencyTitle(String code)=>'$code · ${currencies[code]??code}';
