import 'dart:math';
import '../domain/ledger_store.dart';
import '../domain/models.dart';
import '../domain/asset_totals.dart';
import '../domain/category_rules.dart';
import '../domain/book_templates.dart';
import '../domain/tag_pool.dart';
import '../domain/currency.dart';
import '../domain/market_holdings.dart';

/// Routes all existing domain operations to the selected ledger. The default
/// stays in its original SQLite tables; one atomic root snapshot saves extras.
class BookStore implements LedgerStore {
  final LedgerStore root;
  BookStore(this.root);
  String active='default';
  Future<void> _tail=Future.value();
  Future<T> _serial<T>(Future<T> Function() work){
    final result=_tail.then((_)=>work());
    _tail=result.then<void>((_){},onError:(Object _,StackTrace __){});
    return result;
  }
  static String newId()=>List.generate(16,(_)=>Random.secure().nextInt(256).toRadixString(16).padLeft(2,'0')).join();
  Future<void> open()=>root.open();
  Future<void> initialize() async {
    final s=await root.snapshot(),id=await root.preference('active_book');
    if(id!=null&&(id=='default'||(s.books??[]).any((b)=>b.id==id)))active=id;
    try{await _readTags();}catch(_){/* optional recommendation cache */}
  }
  Future<LedgerSnapshot> fullSnapshot()=>root.snapshot();
  LedgerSnapshot current(LedgerSnapshot s)=>active=='default'?s:s.books!.firstWhere((b)=>b.id==active).data;
  Future<LedgerSnapshot> snapshot()async=>current(await root.snapshot());
  Future<List<LedgerBook>> allBooks()async{
    final s=await root.snapshot();return [LedgerBook('default',s.bookName??'默认账本',s),...?s.books];
  }
  Future<void> select(String id)=>_serial(()=>_select(id));
  Future<void> _select(String id)async{
    final all=await allBooks();if(!all.any((b)=>b.id==id))throw StateError('账本不存在');
    await root.setPreference('active_book',id);active=id;
  }
  Future<void> create(String name,{BookTemplate? template})=>_serial(()async{
    final s=await root.snapshot();name=name.trim();
    if(name.isEmpty||name.length>30||[s.bookName??'默认账本',...(s.books??[]).map((b)=>b.name)].contains(name))throw StateError('账本名称为空或重复');
    final id=newId();
    final cats=template?.categories(s.categories)??s.categories.map((k,v)=>MapEntry(k,List<String>.of(v)));
    final icons={for(final t in cats.entries)t.key:{for(final c in t.value)if(s.icon(t.key,c)!=null)c:s.icon(t.key,c)!}};
    final data=LedgerSnapshot([],[],cats,annualBudgets:[],assetTotals:AssetTotals.zero,categoryIcons:icons,rules:[]);
    await root.replace(copySnapshot(s,books:[...?s.books,LedgerBook(id,name,data)]));
    await _select(id);
  });
  Future<void> setBaseCurrency(String code)=>_serial(()async{
    code=validCurrency(code);
    final s=await snapshot();
    if(s.baseCurrency==code)return;
    if(s.hasMoneyData)throw StateError('已有金额数据，不能更改基础货币，请新建账本');
    await _changeNow((current)=>copySnapshot(current,baseCurrency:code,bookName:active=='default'?(current.bookName??'默认账本'):null));
  });
  Future<void> rename(String id,String name)=>_serial(()async{
    name=name.trim();final s=await root.snapshot();
    if(name.isEmpty||name.length>30|| (await allBooks()).any((b)=>b.id!=id&&b.name==name))throw StateError('账本名称为空或重复');
    if(id=='default'){await root.replace(copySnapshot(s,bookName:name));return;}
    await root.replace(copySnapshot(s,books:[for(final b in s.books??[])LedgerBook(b.id,b.id==id?name:b.name,b.data)]));
  });
  Future<void> deleteBook(String id)=>_serial(()async{
    if(id=='default')throw StateError('默认账本不能删除');
    final s=await root.snapshot();
    await root.replace(copySnapshot(s,books:(s.books??[]).where((b)=>b.id!=id).toList()));
    if(active==id)await _select('default');
  });
  Future<void> _change(LedgerSnapshot Function(LedgerSnapshot) f)=>_serial(()=>_changeNow(f));
  Future<void> _changeNow(LedgerSnapshot Function(LedgerSnapshot) f)async{
    final rootData=await root.snapshot();
    if(active=='default'){await root.replace(f(rootData));return;}
    await root.replace(copySnapshot(rootData,books:[for(final b in rootData.books??[])
      if(b.id==active)LedgerBook(b.id,b.name,f(b.data))else b]));
  }
  Future<void> replace(LedgerSnapshot s)=>_change((_)=>s);
  Future<void> saveHoldings(List<MarketHolding> holdings)=>_change((s)=>copySnapshot(s,holdings:holdings));
  Future<void> restoreLibrary(LedgerSnapshot s)=>_serial(()async{
    final old=await root.snapshot();
    var incoming=s;
    if(s.books==null){
      if(old.baseCurrency!=s.baseCurrency)throw StateError('旧版备份为人民币，不能与外币账本混合恢复');
      final cats=s.categories.map((k,v)=>MapEntry(k,List<String>.of(v)));
      for(final r in old.rules??<RecurringRule>[]){final list=cats.putIfAbsent(r.type,()=>[]);if(!list.contains(r.category))list.add(r.category);}
      final tags={for(final e in old.entries)e.id:e.tags};
      final entries=s.entries.map((e)=>LedgerEntry(id:e.id,type:e.type,category:e.category,note:e.note,date:e.date,cents:e.cents,tags:tags[e.id]??e.tags,time:e.time)).toList();
      incoming=copySnapshot(s,categories:cats,entries:entries,books:old.books??[],rules:old.rules??[],bookName:old.bookName??'默认账本');
    }
    final oldHoldings={for(final book in old.books??<LedgerBook>[])book.id:book.data.holdings};
    incoming=copySnapshot(incoming,holdings:incoming.holdings??old.holdings,mdpSettings:incoming.mdpSettings??old.mdpSettings,books:[
      for(final book in incoming.books??<LedgerBook>[])
        LedgerBook(book.id,book.name,copySnapshot(book.data,holdings:book.data.holdings??oldHoldings[book.id])),
    ]);
    await root.replace(incoming);await _select('default');
    try{await root.setPreference(TagPool.preferenceKey,_poolFrom(incoming).encode());}catch(_){/* recommendation cache is not authoritative */}
  });
  Future<String?> preference(String key)async {
    if(key==AssetTotals.preferenceKey&&active!='default')return (await snapshot()).assetTotals?.encode();
    return root.preference(key);
  }
  Future<void> setPreference(String key,String value)async{
    if(key==AssetTotals.preferenceKey&&active!='default'){await _change((s)=>copySnapshot(s,assets:AssetTotals.decode(value)));return;}
    if(key==MdpSettings.preferenceKey){await _serial(()=>root.setPreference(key,value));return;}
    await root.setPreference(key,value);
  }
  TagPool _poolFrom(LedgerSnapshot s)=>TagPool.fromEntries([...s.entries,for(final b in s.books??<LedgerBook>[])...b.data.entries]);
  Future<TagPool> _readTags()async{
    final raw=await root.preference(TagPool.preferenceKey);
    if(raw!=null){try{return TagPool.decode(raw);}catch(_){/* rebuild invalid older cache */}}
    final pool=_poolFrom(await root.snapshot());
    try{await root.setPreference(TagPool.preferenceKey,pool.encode());}catch(_){/* still show recommendations */}return pool;
  }
  Future<List<String>> suggestedTags()=>_serial(()async=>(await _readTags()).names);
  Future<void> _recordTags(List<String> tags)async{
    if(tags.isEmpty)return;
    try{final pool=await _readTags();await root.setPreference(TagPool.preferenceKey,pool.record(tags).encode());}catch(_){/* a cache failure must not report a saved bill as failed */}
  }
  Future<void> save(LedgerEntry e)=>_serial(()async{
    final data=await snapshot();
    final old=data.entries.where((v)=>v.id==e.id).firstOrNull;
    final newTags=e.tags.where((t)=>!(old?.tags.contains(t)??false)).toList();
    if(active=='default'){await root.save(e);}
    else{await _changeNow((s){
      final cats=s.categories.map((k,v)=>MapEntry(k,List<String>.of(v)));
      final list=cats.putIfAbsent(e.type,()=>[]);if(!list.contains(e.category))list.add(e.category);
      return copySnapshot(s,entries:[...s.entries.where((x)=>x.id!=e.id),e],categories:cats);
    });}
    await _recordTags(newTags);
  });
  Future<void> remove(String id)async{
    if(active=='default'){await _serial(()=>root.remove(id));return;}
    await _change((s)=>copySnapshot(s,entries:s.entries.where((e)=>e.id!=id).toList()));
  }
  Future<void> saveBudget(LedgerBudget b)async{
    if(active=='default'){await _serial(()=>root.saveBudget(b));return;}
    if(!validMonth(b.month)||b.cents<=0)throw ArgumentError('预算无效');
    await _change((s)=>copySnapshot(s,budgets:[...s.budgets.where((x)=>x.month!=b.month||x.category!=b.category),b]));
  }
  Future<void> removeBudget(String month,String category)async{
    if(active=='default'){await _serial(()=>root.removeBudget(month,category));return;}
    await _change((s)=>copySnapshot(s,budgets:s.budgets.where((b)=>b.month!=month||b.category!=category).toList()));
  }
  Future<void> saveAnnualBudget(AnnualBudget b)async{
    if(active=='default'){await _serial(()=>root.saveAnnualBudget(b));return;}
    if(!b.valid)throw ArgumentError('年预算无效');
    await _change((s)=>copySnapshot(s,annualBudgets:[...(s.annualBudgets??[]).where((x)=>x.year!=b.year||x.category!=b.category),b]));
  }
  Future<void> removeAnnualBudget(int year,String category)async{
    if(active=='default'){await _serial(()=>root.removeAnnualBudget(year,category));return;}
    await _change((s)=>copySnapshot(s,annualBudgets:(s.annualBudgets??[]).where((b)=>b.year!=year||b.category!=category).toList()));
  }
  Future<void> reorderCategories(String type,List<String> order)async{
    if(active=='default'){await _serial(()=>root.reorderCategories(type,order));return;}
    await _change((s){CategoryRules.validateOrder(s.categories[type]??[],order);return copySnapshot(s,categories:{...s.categories,type:order});});
  }
  Future<void> saveRule(RecurringRule rule)=>_serial(()async{
    final previous=(await snapshot()).rules?.where((r)=>r.id==rule.id).firstOrNull;
    await _changeNow((s){
      final rules=[...(s.rules??[]).where((x)=>x.id!=rule.id),rule];validateRules(rules,s.categories);
      return copySnapshot(s,rules:rules);
    });
    await _recordTags(rule.tags.where((t)=>!(previous?.tags.contains(t)??false)).toList());
  });
  Future<void> removeRule(String id)=>_change((s)=>copySnapshot(s,rules:(s.rules??[]).where((r)=>r.id!=id).toList()));
  Future<void> catchUp(DateTime now)=>_serial(()async{
    final old=await root.snapshot(),next=applyRecurring(old,now);
    bool changed=!identical(old,next);
    final books=<LedgerBook>[];
    for(final b in old.books??<LedgerBook>[]){
      final data=applyRecurring(b.data,now);if(!identical(data,b.data))changed=true;books.add(LedgerBook(b.id,b.name,data));
    }
    if(changed)await root.replace(copySnapshot(next,books:books));
  });
}
