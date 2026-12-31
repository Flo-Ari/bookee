part of 'models.dart';

List<String> normalizedTags(Iterable<String> values){
  final tags=values.map((v)=>v.trim()).where((v)=>v.isNotEmpty).toSet().toList();
  if(tags.length>12||tags.any((v)=>v.length>30))throw const FormatException('最多12个标签，每个不超过30字');
  return tags;
}
List<String> decodeTags(Object? value){
  if(value==null)return const [];
  final raw=value is String?jsonDecode(value):value;
  if(raw is! List||raw.any((x)=>x is! String))throw const FormatException('标签格式错误');
  return normalizedTags(raw.cast<String>());
}

bool validBookDate(String s){
  final d=DateTime.tryParse(s);
  return d!=null&&d.year>=1900&&d.year<=2200&&dateKey(d)==s;
}
class RecurringRule {
  final String id,type,category,note,firstDate,nextDate,frequency;
  final int cents;
  final List<String> tags;
  final bool enabled;
  const RecurringRule({required this.id,required this.type,required this.category,required this.note,
    required this.firstDate,required this.nextDate,required this.frequency,required this.cents,this.tags=const [],this.enabled=true});
  bool get valid=>id.isNotEmpty&&['expense','income'].contains(type)&&category.trim().isNotEmpty&&cents>0&&cents<=AssetTotals.maxCents&&
    validBookDate(firstDate)&&validBookDate(nextDate)&&nextDate.compareTo(firstDate)>=0&&['day','week','month','year'].contains(frequency);
  factory RecurringRule.fromMap(Map<String,dynamic> m){
    final rule=RecurringRule(id:m['id'] as String,type:m['type'] as String,category:m['category'] as String,note:m['note'] as String,
      firstDate:m['firstDate'] as String,nextDate:m['nextDate'] as String,frequency:m['frequency'] as String,cents:m['cents'] as int,
      tags:decodeTags(m['tags']),enabled:m['enabled'] as bool);
    if(!rule.valid)throw const FormatException('定时记账规则无效');
    return rule;
  }
  Map<String,dynamic> toMap()=>{'id':id,'type':type,'category':category,'note':note,'firstDate':firstDate,'nextDate':nextDate,
    'frequency':frequency,'cents':cents,'tags':tags,'enabled':enabled};
  RecurringRule copy({String? category,String? nextDate,bool? enabled})=>RecurringRule(id:id,type:type,category:category??this.category,
    note:note,firstDate:firstDate,nextDate:nextDate??this.nextDate,frequency:frequency,cents:cents,tags:tags,enabled:enabled??this.enabled);
  String following(String due){
    final date=DateTime.parse(due),anchor=DateTime.parse(firstDate);
    if(frequency=='day'||frequency=='week')return dateKey(DateTime(date.year,date.month,date.day+(frequency=='day'?1:7)));
    final month=frequency=='year'?DateTime(date.year+1,anchor.month):DateTime(date.year,date.month+1);
    final last=DateTime(month.year,month.month+1,0).day;
    return dateKey(DateTime(month.year,month.month,anchor.day>last?last:anchor.day));
  }
  LedgerEntry entry(String due)=>LedgerEntry(id:'recurring:$id:$due',type:type,category:category,cents:cents,date:due,note:note,tags:tags);
}
class LedgerBook {
  final String id,name;
  final LedgerSnapshot data;
  const LedgerBook(this.id,this.name,this.data);
}
LedgerSnapshot copySnapshot(LedgerSnapshot s,{List<LedgerEntry>? entries,List<HistoricAmount>? history,
  Map<String,List<String>>? categories,Map<String,Map<String,String>>? icons,List<LedgerBudget>? budgets,
  List<AnnualBudget>? annualBudgets,AssetTotals? assets,List<MarketHolding>? holdings,MdpSettings? mdpSettings,List<RecurringRule>? rules,List<LedgerBook>? books,String? bookName,String? baseCurrency})
  =>LedgerSnapshot(history??s.history,entries??s.entries,categories??s.categories,budgets:budgets??s.budgets,
    annualBudgets:annualBudgets??s.annualBudgets,categoryIcons:icons??s.categoryIcons,assetTotals:assets??s.assetTotals,holdings:holdings??s.holdings,
    mdpSettings:mdpSettings??s.mdpSettings,rules:rules??s.rules,books:books??s.books,bookName:bookName??s.bookName,baseCurrency:baseCurrency??s.baseCurrency);
/// Generate all due occurrences in one snapshot, advance the cursor even when
/// the deterministic ID already exists. Deleted occurrences are not recreated.
LedgerSnapshot applyRecurring(LedgerSnapshot s,DateTime now){
  final rules=s.rules??const <RecurringRule>[];
  if(rules.isEmpty)return s;
  final today=dateKey(now),entries=List<LedgerEntry>.of(s.entries),ids=entries.map((e)=>e.id).toSet();
  var changed=false;
  final updated=<RecurringRule>[];
  for(final rule in rules){
    var next=rule.nextDate,count=0;
    if(rule.enabled){
      while(next.compareTo(today)<=0){
        if(++count>10000)throw StateError('定时规则待补记数量过多，请检查起始日期');
        final e=rule.entry(next);
        if(ids.add(e.id))entries.add(e);
        next=rule.following(next);changed=true;
        if(!validBookDate(next))throw StateError('定时记账已超出支持的日期范围');
      }
    }
    updated.add(rule.copy(nextDate:next));
  }
  return changed?copySnapshot(s,entries:entries,rules:updated):s;
}

/// The default ledger retains its original SQL tables. Additional ledgers and
/// rules are serialized atomically in one SQLite preference, not browser storage.
Map<String,dynamic> bookSnapshotMap(LedgerSnapshot s)=> {
  'currency':validCurrency(s.baseCurrency),
  'entries':s.entries.map((e)=>e.toMap()).toList(),
  'history':s.history.map((e)=>e.toMap()).toList(),
  'categories':s.categories,'icons':s.categoryIcons,
  'budgets':s.budgets.map((e)=>e.toMap()).toList(),
  'annual':(s.annualBudgets??[]).map((e)=>e.toMap()).toList(),
  'assets':(s.assetTotals??AssetTotals.zero).encode(),
  if(s.holdings!=null)'holdings':s.holdings!.map((item)=>item.toMap()).toList(),
  'rules':(s.rules??[]).map((r)=>r.toMap()).toList(),
};
LedgerSnapshot bookSnapshotFromMap(Map<String,dynamic> m){
  final cats=(m['categories'] as Map).map((k,v)=>MapEntry(k as String,(v as List).cast<String>()));
  for(final t in ['expense','income']){
    final list=cats[t];
    if(list==null||list.isEmpty||list.toSet().length!=list.length||list.any((c)=>c.trim().isEmpty))throw const FormatException('账本分类无效');
  }
  final entries=(m['entries'] as List).map((x)=>LedgerEntry.fromMap(Map<String,Object?>.from(x as Map))).toList();
  if(entries.map((e)=>e.id).toSet().length!=entries.length||entries.any((e)=>e.id.isEmpty||!validBookDate(e.date)||e.cents<=0||e.cents>AssetTotals.maxCents||!(cats[e.type]?.contains(e.category)??false)))throw const FormatException('账本明细无效');
  final h=(m['history'] as List).map((x)=>HistoricAmount.fromMap(Map<String,Object?>.from(x as Map))).toList();
  if(h.map((e)=>(e.year,e.category)).toSet().length!=h.length||h.any((e)=>e.year<1900||e.year>2200||e.cents<=0||e.cents>AssetTotals.maxCents||!cats['expense']!.contains(e.category)))throw const FormatException('历史金额无效');
  final budgets=(m['budgets'] as List).map((x)=>LedgerBudget.fromMap(Map<String,Object?>.from(x as Map))).toList();
  if(budgets.map((e)=>(e.month,e.category)).toSet().length!=budgets.length||budgets.any((b)=>!validMonth(b.month)||b.cents<=0||b.cents>AssetTotals.maxCents||(b.category.isNotEmpty&&!cats['expense']!.contains(b.category))))throw const FormatException('预算无效');
  final annual=(m['annual'] as List).map((x)=>AnnualBudget.fromMap(Map<String,Object?>.from(x as Map))).toList();
  if(annual.map((e)=>(e.year,e.category)).toSet().length!=annual.length||annual.any((b)=>!b.valid||(b.category.isNotEmpty&&!cats['expense']!.contains(b.category))))throw const FormatException('年预算无效');
  final rules=(m['rules'] as List).map((x)=>RecurringRule.fromMap(Map<String,dynamic>.from(x as Map))).toList();
  final icons=(m['icons'] as Map).map((k,v)=>MapEntry(k as String,Map<String,String>.from(v as Map)));
  validateRules(rules,cats);
  return LedgerSnapshot(h,entries,cats,budgets:budgets,annualBudgets:annual,assetTotals:AssetTotals.decode(m['assets'] as String),
    holdings:m.containsKey('holdings')?MarketHolding.decode(m['holdings']):null,categoryIcons:icons,rules:rules,baseCurrency:validCurrency(m['currency']));
}
void validateRules(List<RecurringRule> rules,Map<String,List<String>> categories){
  if(rules.map((r)=>r.id).toSet().length!=rules.length||rules.any((r)=>!r.valid||!(categories[r.type]?.contains(r.category)??false)))throw const FormatException('定时规则或分类无效');
}
String encodeLibrary(LedgerSnapshot s)=>jsonEncode({
  'name':s.bookName??'默认账本','currency':validCurrency(s.baseCurrency),'rules':(s.rules??[]).map((r)=>r.toMap()).toList(),
  if(s.holdings!=null)'holdings':s.holdings!.map((item)=>item.toMap()).toList(),
  'books':(s.books??[]).map((b)=>{'id':b.id,'name':b.name,'data':bookSnapshotMap(b.data)}).toList(),
});
LedgerSnapshot decodeLibrary(LedgerSnapshot s,String raw){
  final m=jsonDecode(raw) as Map<String,dynamic>;
  final name=m['name'] as String;
  final rules=(m['rules'] as List).map((r)=>RecurringRule.fromMap(Map<String,dynamic>.from(r as Map))).toList();
  final books=(m['books'] as List).map((r)=>LedgerBook(r['id'] as String,r['name'] as String,bookSnapshotFromMap(Map<String,dynamic>.from(r['data'] as Map)))).toList();
  if(name.trim().isEmpty||name.length>30||books.any((b)=>b.id.isEmpty||b.id=='default'||b.name.trim().isEmpty||b.name.length>30)||books.map((b)=>b.id).toSet().length!=books.length||{name,...books.map((b)=>b.name)}.length!=books.length+1)throw const FormatException('账本信息无效');
  validateRules(rules,s.categories);
  return copySnapshot(s,rules:rules,books:books,bookName:name,baseCurrency:validCurrency(m['currency']),
    holdings:m.containsKey('holdings')?MarketHolding.decode(m['holdings']):null);
}
