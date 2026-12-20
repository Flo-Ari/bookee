import 'dart:math';
import '../domain/ledger_store.dart';
import '../domain/models.dart';
import '../domain/asset_totals.dart';
import '../domain/category_rules.dart';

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
  Future<void> create(String name)=>_serial(()async{
    final s=await root.snapshot();name=name.trim();
    if(name.isEmpty||name.length>30||[s.bookName??'默认账本',...(s.books??[]).map((b)=>b.name)].contains(name))throw StateError('账本名称为空或重复');
    final id=newId();
    final data=LedgerSnapshot([],[],s.categories.map((k,v)=>MapEntry(k,List<String>.of(v))),
      annualBudgets:[],assetTotals:AssetTotals.zero,categoryIcons:s.categoryIcons,rules:[]);
    await root.replace(copySnapshot(s,books:[...?s.books,LedgerBook(id,name,data)]));
    await _select(id);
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
  Future<void> _change(LedgerSnapshot Function(LedgerSnapshot) f)=>_serial(()async{
    final rootData=await root.snapshot();
    if(active=='default'){await root.replace(f(rootData));return;}
    await root.replace(copySnapshot(rootData,books:[for(final b in rootData.books??[])
      if(b.id==active)LedgerBook(b.id,b.name,f(b.data))else b]));
  });
  Future<void> replace(LedgerSnapshot s)=>_change((_)=>s);
  Future<void> restoreLibrary(LedgerSnapshot s)=>_serial(()async{
    final old=await root.snapshot();
    var incoming=s;
    if(s.books==null){
      final cats=s.categories.map((k,v)=>MapEntry(k,List<String>.of(v)));
      for(final r in old.rules??<RecurringRule>[]){final list=cats.putIfAbsent(r.type,()=>[]);if(!list.contains(r.category))list.add(r.category);}
      final tags={for(final e in old.entries)e.id:e.tags};
      final entries=s.entries.map((e)=>LedgerEntry(id:e.id,type:e.type,category:e.category,note:e.note,date:e.date,cents:e.cents,tags:tags[e.id]??e.tags)).toList();
      incoming=copySnapshot(s,categories:cats,entries:entries,books:old.books??[],rules:old.rules??[],bookName:old.bookName??'默认账本');
    }
    await root.replace(incoming);await _select('default');
  });
  Future<String?> preference(String key)async {
    if(key==AssetTotals.preferenceKey&&active!='default')return (await snapshot()).assetTotals?.encode();
    return root.preference(key);
  }
  Future<void> setPreference(String key,String value)async{
    if(key==AssetTotals.preferenceKey&&active!='default'){await _change((s)=>copySnapshot(s,assets:AssetTotals.decode(value)));return;}
    await root.setPreference(key,value);
  }
  Future<void> save(LedgerEntry e)async{
    if(active=='default'){await _serial(()=>root.save(e));return;}
    await _change((s){
      final cats=s.categories.map((k,v)=>MapEntry(k,List<String>.of(v)));
      final list=cats.putIfAbsent(e.type,()=>[]);if(!list.contains(e.category))list.add(e.category);
      return copySnapshot(s,entries:[...s.entries.where((x)=>x.id!=e.id),e],categories:cats);
    });
  }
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
  Future<void> saveRule(RecurringRule rule)=>_change((s){
    final rules=[...(s.rules??[]).where((x)=>x.id!=rule.id),rule];validateRules(rules,s.categories);
    return copySnapshot(s,rules:rules);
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
