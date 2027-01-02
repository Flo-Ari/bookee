import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:bookee/domain/models.dart';
import 'package:bookee/domain/asset_totals.dart';
import 'package:bookee/domain/category_rules.dart';
import 'package:bookee/domain/ledger_store.dart';
import 'package:bookee/domain/market_holdings.dart';

const expenseCategories=['旅行','餐饮','娱乐','交通','购物','健身','医疗','对象','零食','AI','居家','服饰','日用','基金','礼','数码','厨房','生理','社交','服务','学习','宠物','发型','住房','摄影','学业','美容','快递','工作','亲友','税','利息','其他'];
const incomeCategories=['工资','奖金','兼职','退款','其他'];

class LedgerDatabase implements LedgerStore {
  final String? databasePath;
  LedgerDatabase({this.databasePath});
  late final Database db;
  static Future<void> createBudgets(DatabaseExecutor d)=>d.execute('CREATE TABLE budgets(month TEXT NOT NULL,category TEXT NOT NULL,cents INTEGER NOT NULL CHECK(cents>0),PRIMARY KEY(month,category))');
  static Future<void> createAnnualBudgets(DatabaseExecutor d)=>d.execute('CREATE TABLE annual_budgets(year INTEGER NOT NULL CHECK(year BETWEEN 1900 AND 2200),category TEXT NOT NULL,cents INTEGER NOT NULL CHECK(cents>0),PRIMARY KEY(year,category))');
  Future<void> open() async {
    db=await openDatabase(databasePath??p.join(await getDatabasesPath(),'pocket_ledger.db'),version:6,onUpgrade:(d,old,_)async{
      if(old<2)await createBudgets(d);
      if(old<3){
        await d.execute("ALTER TABLE categories ADD COLUMN icon TEXT NOT NULL DEFAULT ''");
        await d.execute('CREATE TABLE preferences(key TEXT PRIMARY KEY,value TEXT NOT NULL)');
        await d.execute("INSERT OR IGNORE INTO categories(type,name) SELECT DISTINCT type,category FROM entries");
        await d.execute("INSERT OR IGNORE INTO categories(type,name) SELECT 'expense',category FROM history");
        await d.execute("INSERT OR IGNORE INTO categories(type,name) SELECT 'expense',category FROM budgets WHERE category<>''");
      }
      if(old<4)await createAnnualBudgets(d);
      if(old<5)await d.execute("ALTER TABLE entries ADD COLUMN tags TEXT NOT NULL DEFAULT '[]'");
      if(old<6)await d.execute('ALTER TABLE entries ADD COLUMN time TEXT');
    },onCreate:(d,_) async {
      await createBudgets(d);
      await createAnnualBudgets(d);
      await d.execute('CREATE TABLE preferences(key TEXT PRIMARY KEY,value TEXT NOT NULL)');
      await d.execute("CREATE TABLE entries(id TEXT PRIMARY KEY,type TEXT NOT NULL CHECK(type IN ('expense','income')),category TEXT NOT NULL,cents INTEGER NOT NULL CHECK(cents>0),date TEXT NOT NULL,note TEXT NOT NULL,tags TEXT NOT NULL DEFAULT '[]',time TEXT)");
      await d.execute('CREATE INDEX entries_date ON entries(date DESC)');
      await d.execute('CREATE TABLE history(year INTEGER NOT NULL,category TEXT NOT NULL,cents INTEGER NOT NULL CHECK(cents>0),PRIMARY KEY(year,category))');
      await d.execute("CREATE TABLE categories(type TEXT NOT NULL CHECK(type IN ('expense','income')),name TEXT NOT NULL,icon TEXT NOT NULL DEFAULT '',PRIMARY KEY(type,name))");
      final b=d.batch();
      for(final c in expenseCategories){b.insert('categories',{'type':'expense','name':c});}
      for(final c in incomeCategories){b.insert('categories',{'type':'income','name':c});}
      await b.commit(noResult:true);
    });
  }
  Future<LedgerSnapshot> snapshot()=>db.transaction((txn) async {
    final h=(await txn.query('history',orderBy:'year DESC,cents DESC')).map(HistoricAmount.fromMap).toList();
    final e=(await txn.query('entries',orderBy:"date DESC, COALESCE(time, '') DESC, id DESC")).map(LedgerEntry.fromMap).toList();
    final cats=<String,List<String>>{'expense':[],'income':[]};
    final icons=<String,Map<String,String>>{};
    for(final c in await txn.query('categories',orderBy:'rowid')){
      if((c['icon'] as String).isNotEmpty)icons.putIfAbsent(c['type'] as String,()=>{})[c['name'] as String]=c['icon'] as String;
      cats[c['type']]!.add(c['name'] as String);
    }
    final budgets=(await txn.query('budgets',orderBy:'month DESC,category')).map(LedgerBudget.fromMap).toList();
    final annual=(await txn.query('annual_budgets',orderBy:'year DESC,category')).map(AnnualBudget.fromMap).toList();
    final assets=await txn.query('preferences',where:'key=?',whereArgs:[AssetTotals.preferenceKey]);
    final totals=assets.isEmpty?null:AssetTotals.decode(assets.first['value'] as String);
    final mdp=await txn.query('preferences',where:'key=?',whereArgs:[MdpSettings.preferenceKey]);
    final mdpSettings=MdpSettings.decode(mdp.firstOrNull?['value'] as String?);
    final s=LedgerSnapshot(h,e,cats,budgets:budgets,annualBudgets:annual,categoryIcons:icons,assetTotals:totals,mdpSettings:mdpSettings);
    final library=await txn.query('preferences',where:'key=?',whereArgs:['book_library_v1']);
    return library.isEmpty?s:decodeLibrary(s,library.first['value'] as String);
  });
  Future<String?> preference(String key)async{final rows=await db.query('preferences',where:'key=?',whereArgs:[key]);return rows.isEmpty?null:rows.first['value'] as String;}
  Future<void> setPreference(String key,String value)async{await db.insert('preferences',{'key':key,'value':value},conflictAlgorithm:ConflictAlgorithm.replace);}
  Future<void> save(LedgerEntry e)=>db.transaction((txn) async{
    await txn.insert('categories',{'type':e.type,'name':e.category},conflictAlgorithm:ConflictAlgorithm.ignore);
    await txn.insert('entries',e.toMap(),conflictAlgorithm:ConflictAlgorithm.replace);
  });
  Future<void> remove(String id) async{await db.delete('entries',where:'id=?',whereArgs:[id]);}
  Future<void> saveBudget(LedgerBudget b) async {
    if(!validMonth(b.month)||b.cents<=0)throw ArgumentError('Invalid budget');
    await db.insert('budgets',b.toMap(),conflictAlgorithm:ConflictAlgorithm.replace);
  }
  Future<void> removeBudget(String month,String category) async {
    await db.delete('budgets',where:'month=? AND category=?',whereArgs:[month,category]);
  }
  Future<void> saveAnnualBudget(AnnualBudget b) async {
    if(!b.valid)throw ArgumentError('Invalid annual budget');
    await db.insert('annual_budgets',b.toMap(),conflictAlgorithm:ConflictAlgorithm.replace);
  }
  Future<void> removeAnnualBudget(int year,String category) async {
    await db.delete('annual_budgets',where:'year=? AND category=?',whereArgs:[year,category]);
  }
  /// Existing SQLite v3 stores category order as rowid. Rewrite only the
  /// category rows of this direction in one transaction, never ledger entries.
  Future<void> reorderCategories(String type,List<String> order)=>db.transaction((txn)async{
    final rows=await txn.query('categories',where:'type=?',whereArgs:[type],orderBy:'rowid');
    final byName={for(final row in rows)row['name'] as String:row};
    CategoryRules.validateOrder(byName.keys,order);
    await txn.delete('categories',where:'type=?',whereArgs:[type]);
    for(final name in order){await txn.insert('categories',byName[name]!);}
  });
  Future<void> replace(LedgerSnapshot s)=>db.transaction((txn) async{
    // Legacy files have no asset field: preserve existing local balances.
    if(s.books!=null||s.rules!=null||s.bookName!=null||s.holdings!=null||s.baseCurrency!='CNY'){
      final encoded=encodeLibrary(s);decodeLibrary(s,encoded);
      await txn.insert('preferences',{'key':'book_library_v1','value':encoded},conflictAlgorithm:ConflictAlgorithm.replace);
    }
    if(s.assetTotals!=null)await txn.insert('preferences',{'key':AssetTotals.preferenceKey,'value':s.assetTotals!.encode()},conflictAlgorithm:ConflictAlgorithm.replace);
    if(s.mdpSettings case final settings?){
      await txn.insert('preferences',{'key':MdpSettings.preferenceKey,'value':settings.encode()},conflictAlgorithm:ConflictAlgorithm.replace);
    }
    await txn.delete('entries');await txn.delete('history');await txn.delete('categories');await txn.delete('budgets');
    if(s.annualBudgets!=null){
      await txn.delete('annual_budgets');
      for(final b in s.annualBudgets!){
        if(!b.valid)throw ArgumentError('Invalid annual budget');
        await txn.insert('annual_budgets',b.toMap());
      }
    }
    for(final b in s.budgets){await txn.insert('budgets',b.toMap());}
    for(final h in s.history){await txn.insert('history',h.toMap());}
    for(final e in s.entries){await txn.insert('entries',e.toMap());}
    final cats=<String,Set<String>>{'expense':{...?s.categories['expense']},'income':{...?s.categories['income']}};
    for(final e in s.entries){cats[e.type]!.add(e.category);}
    for(final h in s.history){cats['expense']!.add(h.category);}
    for(final b in s.budgets){if(b.category.isNotEmpty)cats['expense']!.add(b.category);}
    for(final b in await txn.query('annual_budgets')){final category=b['category'] as String;if(category.isNotEmpty)cats['expense']!.add(category);}
    for(final c in cats.entries){for(final name in c.value){await txn.insert('categories',{'type':c.key,'name':name,'icon':s.icon(c.key,name)??''});}}
  });
}
