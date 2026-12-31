import 'models.dart';

/// Category changes preserve every transaction ID, date, note and cent.
class CategoryRules {
  /// Move the source to the target's original position; other items retain order.
  static List<String> reorder(LedgerSnapshot s,String type,String source,String target){
    final items=List<String>.of(s.categories[type]??[]);
    final from=items.indexOf(source),to=items.indexOf(target);
    if(from<0||to<0)throw ArgumentError('分类不存在');
    if(from==to)return items;
    items.removeAt(from);items.insert(to,source);
    return items;
  }
  static void validateOrder(Iterable<String> current,List<String> order){
    final set=current.toSet();
    if(order.length!=set.length||order.toSet().length!=order.length||!set.containsAll(order)){
      throw StateError('分类已变化，请重新排序');
    }
  }

  static bool used(LedgerSnapshot s,String type,String name) =>
    s.entries.any((e)=>e.type==type&&e.category==name) ||
    (s.rules?.any((r)=>r.type==type&&r.category==name)??false) ||
    (type=='expense'&&(s.history.any((e)=>e.category==name)||s.budgets.any((b)=>b.category==name)||(s.annualBudgets?.any((b)=>b.category==name)??false)));

  static LedgerSnapshot edit(LedgerSnapshot s,String type,String? oldName,String name,String icon) {
    name=name.trim();
    final cats=s.categories[type]??[];
    if(name.isEmpty||name.length>30)throw ArgumentError('请输入 1–30 个字符');
    if(oldName!=null&&!cats.contains(oldName))throw StateError('分类不存在');
    if(name!=oldName&&cats.contains(name))throw ArgumentError('分类名称已存在');
    final changed=oldName==null?s: _remap(s,type,oldName,name);
    final categories=changed.categories.map((k,v)=>MapEntry(k,List<String>.of(v)));
    if(oldName==null)categories.putIfAbsent(type,()=>[]).add(name);
    final icons=changed.categoryIcons.map((k,v)=>MapEntry(k,Map<String,String>.of(v)));
    icons.putIfAbsent(type,()=>{})[name]=icon;
    return copySnapshot(changed,categories:categories,icons:icons);
  }
  static LedgerSnapshot remove(LedgerSnapshot s,String type,String name,{String? target}) {
    final cats=s.categories[type]??[];
    if(!cats.contains(name)||cats.length<=1)throw StateError('至少保留一个分类');
    if(target!=null&&(target==name||!cats.contains(target)))throw ArgumentError('请选择其他分类');
    if(used(s,type,name)&&target==null)throw StateError('请先迁移分类数据');
    if(target!=null)return _remap(s,type,name,target,merge:true);
    final categories=s.categories.map((k,v)=>MapEntry(k,List<String>.of(v)));
    categories[type]!.remove(name);
    final icons=s.categoryIcons.map((k,v)=>MapEntry(k,Map<String,String>.of(v)));
    icons[type]?.remove(name);
    return copySnapshot(s,categories:categories,icons:icons);
  }
  static LedgerSnapshot _remap(LedgerSnapshot s,String type,String old,String next,{bool merge=false}){
    if(old==next)return s;
    String rename(String category)=>category==old?next:category;
    final entries=s.entries.map((e)=>e.type==type&&e.category==old?LedgerEntry(
      id:e.id,type:e.type,category:next,note:e.note,date:e.date,cents:e.cents,tags:e.tags,time:e.time):e).toList();
    final history=<(int,String),int>{};
    for(final h in s.history){
      final key=(h.year,type=='expense'?rename(h.category):h.category);
      history.update(key,(v)=>v+h.cents,ifAbsent:()=>h.cents);
    }
    final budgets=<(String,String),int>{};
    for(final b in s.budgets){
      final key=(b.month,type=='expense'?rename(b.category):b.category);
      budgets.update(key,(v)=>v+b.cents,ifAbsent:()=>b.cents);
    }
    final annual=<(int,String),int>{};
    for(final b in s.annualBudgets??<AnnualBudget>[]){
      final key=(b.year,type=='expense'?rename(b.category):b.category);
      annual.update(key,(v)=>v+b.cents,ifAbsent:()=>b.cents);
    }
    final cats=s.categories.map((k,v)=>MapEntry(k,List<String>.of(v)));
    if(merge){cats[type]!.remove(old);}else{cats[type]![cats[type]!.indexOf(old)]=next;}
    final icons=s.categoryIcons.map((k,v)=>MapEntry(k,Map<String,String>.of(v)));
    final previous=icons[type]?.remove(old);
    if(!merge&&previous!=null)icons[type]![next]=previous;
    return LedgerSnapshot(history.entries.map((e)=>HistoricAmount(e.key.$1,e.key.$2,e.value)).toList(),
      entries,cats,budgets:budgets.entries.map((e)=>LedgerBudget(e.key.$1,e.key.$2,e.value)).toList(),annualBudgets:s.annualBudgets==null?null:annual.entries.map((e)=>AnnualBudget(e.key.$1,e.key.$2,e.value)).toList(),categoryIcons:icons,assetTotals:s.assetTotals,holdings:s.holdings,mdpSettings:s.mdpSettings,rules:s.rules?.map((r)=>r.type==type&&r.category==old?r.copy(category:next):r).toList(),books:s.books,bookName:s.bookName,baseCurrency:s.baseCurrency);
  }
}
