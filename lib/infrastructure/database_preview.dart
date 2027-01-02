// Browser QA: deliberately in-memory. Reload resets demo data.
import 'package:bookee/domain/models.dart';
import 'package:bookee/domain/asset_totals.dart';
import 'package:bookee/domain/category_rules.dart';
import 'package:bookee/domain/ledger_store.dart';
import 'package:bookee/domain/market_holdings.dart';

class LedgerDatabase implements LedgerStore {
  final bool seedTransactions;
  Map<String,Map<String,String>> _icons={};
  final _preferences=<String,String>{};
  Future<String?> preference(String key)async=>_preferences[key];
  Future<void> setPreference(String key,String value)async{_preferences[key]=value;}
  LedgerDatabase({this.seedTransactions=true});
  List<HistoricAmount> _history=[];
  final List<LedgerBudget> _budgets=[];
  final List<AnnualBudget> _annualBudgets=[];
  final Map<String,LedgerEntry> _entries={};
  Map<String,List<String>> _cats={'expense':['餐饮','交通','购物','学习','娱乐','居家','健身','AI','其他'],'income':['工资','奖金','其他']};
  Future<void> open() async{
    final year=DateTime.now().year;
    _history=[
      HistoricAmount(year,'餐饮',32000),HistoricAmount(year,'交通',6800),HistoricAmount(year,'购物',15600),
      HistoricAmount(year,'学习',12000),HistoricAmount(year,'娱乐',9700),HistoricAmount(year,'居家',8400),
      HistoricAmount(year,'健身',11000),HistoricAmount(year,'AI',7000),
    ];
    if(seedTransactions){
      final now=DateTime.now();
      final day=dateKey(now);
      final yesterday=dateKey(DateTime(now.year,now.month,now.day-1));
      for(final e in [
        LedgerEntry(id:'demo-1',type:'expense',category:'餐饮',cents:2600,date:day,note:'午餐（示例）',time:'12:00:00'),
        LedgerEntry(id:'demo-2',type:'expense',category:'交通',cents:450,date:day,note:'地铁（示例）',time:'08:00:00'),
        LedgerEntry(id:'demo-3',type:'expense',category:'购物',cents:7800,date:yesterday,note:'日用品（示例）',time:'19:00:00'),
        LedgerEntry(id:'demo-4',type:'income',category:'工资',cents:350000,date:dateKey(DateTime(now.year,now.month,1)),note:'模拟收入',time:'10:00:00'),
      ])_entries[e.id]=e;
      _budgets.addAll([LedgerBudget(monthKey(now),'',200000),LedgerBudget(monthKey(now),'餐饮',60000)]);
    }
  }
  Future<LedgerSnapshot> snapshot() async {
    final list=_entries.values.toList()..sort((a,b){
      final byDate=b.date.compareTo(a.date);
      if(byDate!=0)return byDate;
      final byTime=(b.time??'').compareTo(a.time??'');
      return byTime!=0?byTime:b.id.compareTo(a.id);
    });
    final raw=_preferences[AssetTotals.preferenceKey];
    final mdpSettings=MdpSettings.decode(_preferences[MdpSettings.preferenceKey]);
    final s=LedgerSnapshot(List.of(_history),list,_cats.map((k,v)=>MapEntry(k,List.of(v))),budgets:List.of(_budgets),annualBudgets:List.of(_annualBudgets),categoryIcons:_icons.map((k,v)=>MapEntry(k,Map.of(v))),assetTotals:raw==null?null:AssetTotals.decode(raw),mdpSettings:mdpSettings);
    final library=_preferences['book_library_v1'];return library==null?s:decodeLibrary(s,library);
  }
  Future<void> save(LedgerEntry e) async {
    _entries[e.id]=e;final c=_cats.putIfAbsent(e.type,()=>[]);if(!c.contains(e.category))c.add(e.category);
  }
  Future<void> remove(String id) async{_entries.remove(id);}
  Future<void> saveBudget(LedgerBudget b) async {
    if(!validMonth(b.month)||b.cents<=0) throw ArgumentError('Invalid budget');
    await removeBudget(b.month,b.category);_budgets.add(b);
  }
  Future<void> removeBudget(String month,String category) async {
    _budgets.removeWhere((b)=>b.month==month&&b.category==category);
  }
  Future<void> saveAnnualBudget(AnnualBudget b)async{
    if(!b.valid)throw ArgumentError('Invalid annual budget');
    await removeAnnualBudget(b.year,b.category);_annualBudgets.add(b);
  }
  Future<void> removeAnnualBudget(int year,String category)async{
    _annualBudgets.removeWhere((b)=>b.year==year&&b.category==category);
  }
  Future<void> reorderCategories(String type,List<String> order)async{
    CategoryRules.validateOrder(_cats[type]??[],order);
    _cats[type]=List.of(order);
  }
  Future<void> replace(LedgerSnapshot s) async {
    if(s.books!=null||s.rules!=null||s.bookName!=null||s.holdings!=null||s.baseCurrency!='CNY'){final encoded=encodeLibrary(s);decodeLibrary(s,encoded);_preferences['book_library_v1']=encoded;}
    if(s.assetTotals!=null)_preferences[AssetTotals.preferenceKey]=s.assetTotals!.encode();
    if(s.mdpSettings case final settings?)_preferences[MdpSettings.preferenceKey]=settings.encode();
    _history=List.of(s.history);_entries..clear()..addEntries(s.entries.map((e)=>MapEntry(e.id,e)));
    _icons=s.categoryIcons.map((k,v)=>MapEntry(k,Map.of(v)));
    _cats=s.categories.map((k,v)=>MapEntry(k,List.of(v)));
    _budgets..clear()..addAll(s.budgets);
    if(s.annualBudgets!=null)_annualBudgets..clear()..addAll(s.annualBudgets!);
    final cats=_cats.putIfAbsent('expense',()=>[]);
    for(final b in _annualBudgets){if(b.category.isNotEmpty&&!cats.contains(b.category))cats.add(b.category);}
  }
}
