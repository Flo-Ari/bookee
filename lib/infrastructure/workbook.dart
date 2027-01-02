import 'dart:typed_data';
import 'dart:convert';
import 'package:excel/excel.dart';
import 'package:bookee/domain/models.dart';
import 'package:bookee/domain/asset_totals.dart';
import 'package:bookee/domain/currency.dart';
import 'package:bookee/domain/market_holdings.dart';

class LedgerWorkbook {
  static const headers = {
    'Meta':['key','value'],
    'History':['year','category','amount_yuan'],
    'Transactions':['id','type','category','amount_yuan','date','note'],
    'Categories':['type','category'],
    'Budgets':['month','category','amount_yuan'],
    'CategoryIcons':['type','category','icon'],
    'Assets':['assets_yuan','liabilities_yuan'],
    'AnnualBudgets':['year','category','amount_yuan'],
  };
  static List<String> columns(List<String> legacy,bool foreign)=>foreign?legacy.map((v)=>v.replaceFirst('_yuan','_base')).toList():legacy;

  static List<String> _sheetColumns(String name,List<String> legacy,bool base,bool hasTime)=>[
    ...columns(legacy,base),
    if(name=='Transactions'&&hasTime)'time',
  ];

  static Uint8List encode(LedgerSnapshot snapshot) {
    final foreign=validCurrency(snapshot.baseCurrency)!='CNY'||(snapshot.books??[]).any((b)=>validCurrency(b.data.baseCurrency)!='CNY');
    final ledgers=[snapshot,for(final ledger in snapshot.books??<LedgerBook>[])ledger.data];
    final hasV11=snapshot.mdpSettings!=null||ledgers.any((ledger)=>ledger.entries.any((e)=>e.time!=null));
    final includesStocks=ledgers.any((ledger)=>ledger.holdings?.any((holding)=>holding.symbol.isStock)??false);
    final detailed=hasV11||includesStocks||ledgers.any((ledger)=>ledger.assetTotals?.items!=null||(ledger.holdings??[]).any((holding)=>
      holding.symbol==MarketSymbol.usdt||holding.mark?.quote.source==MarketSource.coinbase||holding.mark?.quote.source==MarketSource.eodhdClose));
    final market=detailed||ledgers.any((ledger)=>ledger.holdings!=null);
    final baseColumns=foreign||market;
    final book=Excel.createExcel();
    for(final e in headers.entries) {
      book[e.key].appendRow(_sheetColumns(e.key,e.value,baseColumns,hasV11).map((v)=>TextCellValue(v)).toList());
    }
    final extended=baseColumns||snapshot.books!=null||snapshot.rules!=null||snapshot.bookName!=null||snapshot.entries.any((e)=>e.tags.isNotEmpty);
    book['Meta'].appendRow([TextCellValue('format_version'),IntCellValue(hasV11?11:includesStocks?10:detailed?9:market?8:foreign?7:extended?6:5)]);
    if(extended){
      book['Tags'].appendRow([TextCellValue('id'),TextCellValue('tag')]);
      for(final e in snapshot.entries){for(final tag in normalizedTags(e.tags)){book['Tags'].appendRow([TextCellValue(e.id),TextCellValue(tag)]);}}
      book['Library'].appendRow([TextCellValue('book_id'),TextCellValue('kind'),TextCellValue('value')]);
      void add(String id,String kind,Object value)=>book['Library'].appendRow([TextCellValue(id),TextCellValue(kind),TextCellValue(jsonEncode(value))]);
      add('default','name',snapshot.bookName??'日常账本');
      if(baseColumns)add('default','currency',snapshot.baseCurrency);
      if(market)add('default','holdings',(snapshot.holdings??[]).map((item)=>item.toMap()).toList());
      if(detailed)add('default','assets',(snapshot.assetTotals??AssetTotals.zero).encode());
      if(snapshot.mdpSettings case final settings?)add('default','mdp',settings.toMap());
      for(final r in snapshot.rules??<RecurringRule>[])add('default','rules',r.toMap());
      for(final b in snapshot.books??<LedgerBook>[]){
        add(b.id,'name',b.name);
        final data=bookSnapshotMap(b.data);
        for(final k in ['categories','icons','assets',if(baseColumns)'currency'])add(b.id,k,data[k]);
        if(market)add(b.id,'holdings',data['holdings']??[]);
        for(final k in ['entries','history','budgets','annual','rules']){
          for(final row in data[k] as List){
            if(k=='entries'&&!hasV11)(row as Map).remove('time');
            add(b.id,k,row);
          }
        }
      }
    }
    for(final h in snapshot.history) {
      book['History'].appendRow([IntCellValue(h.year),TextCellValue(h.category),DoubleCellValue(h.cents / 100)]);
    }
    for(final e in snapshot.entries) {
      book['Transactions'].appendRow([TextCellValue(e.id),TextCellValue(e.type),TextCellValue(e.category),DoubleCellValue(e.cents / 100),TextCellValue(e.date),TextCellValue(e.note),if(hasV11)TextCellValue(e.time??'')]);
    }
    for(final kv in snapshot.categories.entries) {
      for(final c in kv.value) { book['Categories'].appendRow([TextCellValue(kv.key),TextCellValue(c)]); }
    }
    for(final b in snapshot.budgets){
      book['Budgets'].appendRow([TextCellValue(b.month),TextCellValue(b.category),DoubleCellValue(b.cents/100)]);
    }
    for(final b in snapshot.annualBudgets??<AnnualBudget>[]){
      if(!b.valid)throw ArgumentError('Invalid annual budget');
      book['AnnualBudgets'].appendRow([IntCellValue(b.year),TextCellValue(b.category),DoubleCellValue(b.cents/100)]);
    }
    for(final t in snapshot.categoryIcons.entries){for(final e in t.value.entries){book['CategoryIcons'].appendRow([TextCellValue(t.key),TextCellValue(e.key),TextCellValue(e.value)]);}}
    final assets=snapshot.assetTotals??AssetTotals.zero;
    assets.encode(); // validate before exporting
    book['Assets'].appendRow([DoubleCellValue(assets.assetCents/100),DoubleCellValue(assets.liabilityCents/100)]);
    book.setDefaultSheet('History');
    book.delete('Sheet1');
    return Uint8List.fromList(book.encode()!);
  }

  static LedgerSnapshot decode(Uint8List bytes) {
    if(bytes.length>20*1024*1024) throw const FormatException('文件超过20 MB');
    final book=Excel.decodeBytes(bytes);
    final meta=book.tables['Meta'];
    if(meta==null)throw const FormatException('缺少工作表 Meta');
    final versionRows=meta.rows.skip(1).where((row)=>row.isNotEmpty&&row[0]?.value?.toString()=='format_version').toList();
    final versionText=versionRows.length==1&&versionRows.single.length>=2?versionRows.single[1]?.value?.toString():null;
    final version=int.tryParse(versionText??'');
    if(version==null||version<1||version>11||versionText!=version.toString()){
      throw const FormatException('不支持的备份版本');
    }
    final hasBaseColumns=version>=7;
    final hasTime=version>=11;
    final rows=<String,List<List<String>>>{};
    for(final e in headers.entries) {
      final sheet=book.tables[e.key];
      final names=_sheetColumns(e.key,e.value,hasBaseColumns,hasTime);
      if(sheet==null&&['Budgets','CategoryIcons','Assets','AnnualBudgets'].contains(e.key)) continue; // version 1 files did not contain budgets
      if(sheet==null) throw FormatException('缺少工作表 ${e.key}');
      final data=sheet.rows.map((row)=>row.map((c)=>c?.value?.toString()??'').toList()).toList();
      if(data.isEmpty || data.first.length<names.length) throw FormatException('工作表 ${e.key} 表头无效');
      for(var i=0;i<names.length;i++) {
        if(data.first[i]!=names[i]) throw FormatException('工作表 ${e.key} 表头不匹配');
      }
      if(e.key=='Transactions'&&data.any((r)=>r.skip(names.length).any((v)=>v.trim().isNotEmpty))){
        throw const FormatException('Transactions 工作表包含多余字段');
      }
      rows[e.key]=data.skip(1).where((r)=>r.any((v)=>v.trim().isNotEmpty)).map((r)=>List.generate(names.length,(i)=>i<r.length?r[i]:'')).toList();
    }
    final hasAssetItems=version>=9;
    final hasHoldings=version>=8;
    if(version>=2&&!rows.containsKey('Budgets')) throw const FormatException('缺少 Budgets 工作表');
    int positive(String value) {
      final v=parseMoney(value);
      if(v==null||v>999999999999) throw const FormatException('金额必须为正数（单位：基础货币，最多两位小数）');
      return v;
    }
    String requiredText(String value) {
      if(value.trim().isEmpty) throw const FormatException('必填字段为空');
      return value.trim();
    }
    String type(String value) {
      if(value!='expense'&&value!='income') throw const FormatException('收支类型无效');
      return value;
    }
    final h=<HistoricAmount>[];
    final hKeys=<String>{};
    final transactions=<LedgerEntry>[];
    final ids=<String>{};
    final cats=<String,List<String>>{'expense':[],'income':[]};
    for(final r in rows['History']!) {
      final year=int.tryParse(r[0]);
      if(year==null||year<1900||year>2200) throw const FormatException('年份无效');
      final cat=requiredText(r[1]);
      if(!hKeys.add('$year|$cat')) throw const FormatException('历史汇总分类重复');
      h.add(HistoricAmount(year,cat,positive(r[2])));
    }
    for(final r in rows['Transactions']!) {
      final id=requiredText(r[0]);
      if(!ids.add(id)) throw const FormatException('账单编号重复');
      final date=DateTime.tryParse(r[4]);
      if(date==null||dateKey(date)!=r[4]) throw const FormatException('账单日期格式应为 YYYY-MM-DD');
      transactions.add(LedgerEntry(id:id,type:type(r[1]),category:requiredText(r[2]),cents:positive(r[3]),date:r[4],note:r[5],
        time:hasTime?normalizeEntryTime(r[6]):null));
    }
    for(final r in rows['Categories']!) {
      final list=cats[type(r[0])]!;
      final name=requiredText(r[1]);
      if(!list.contains(name)) list.add(name);
    }
    final budgets=<LedgerBudget>[];
    final budgetKeys=<String>{};
    for(final r in rows['Budgets']??<List<String>>[]){
      if(!validMonth(r[0]))throw const FormatException('预算月份格式应为 YYYY-MM');
      final category=r[1].trim();
      if(!budgetKeys.add('${r[0]}|$category'))throw const FormatException('预算重复');
      budgets.add(LedgerBudget(r[0],category,positive(r[2])));
    }
    List<AnnualBudget>? annual;
    if(version>=5){
      final records=rows['AnnualBudgets'];
      if(records==null)throw const FormatException('缺少 AnnualBudgets 工作表');
      annual=[];
      final keys=<(int,String)>{};
      for(final r in records){
        final year=int.tryParse(r[0]),category=r[1].trim();
        if(year==null||year<1900||year>2200)throw const FormatException('年预算年份无效');
        if(!keys.add((year,category)))throw const FormatException('年预算重复');
        annual.add(AnnualBudget(year,category,positive(r[2])));
        if(category.isNotEmpty&&!cats['expense']!.contains(category))cats['expense']!.add(category);
      }
    }
    for(final e in transactions){if(!cats[e.type]!.contains(e.category))cats[e.type]!.add(e.category);}
    for(final item in h){if(!cats['expense']!.contains(item.category))cats['expense']!.add(item.category);}
    for(final b in budgets){if(b.category.isNotEmpty&&!cats['expense']!.contains(b.category))cats['expense']!.add(b.category);}
    for(final list in cats.values){if(list.isEmpty)list.add('其他');}
    final icons=<String,Map<String,String>>{};
    if(version>=3&&!rows.containsKey('CategoryIcons'))throw const FormatException('缺少 CategoryIcons 工作表');
    for(final r in rows['CategoryIcons']??<List<String>>[]){
      final t=type(r[0]),name=requiredText(r[1]);
      if(!cats[t]!.contains(name))throw const FormatException('图标对应分类不存在');
      icons.putIfAbsent(t,()=>{})[name]=requiredText(r[2]);
    }
    AssetTotals? assets;
    if(version>=4){
      final records=rows['Assets'];
      if(records==null||records.length!=1)throw const FormatException('Assets 工作表必须包含一行资产及负债');
      final a=AssetTotals.parseAmount(records.single[0]),d=AssetTotals.parseAmount(records.single[1]);
      if(a==null||d==null)throw const FormatException('资产及负债必须为非负金额（基础货币，最多两位小数）');
      assets=AssetTotals(a,d);
    }
    var snapshot=LedgerSnapshot(h,transactions,cats,budgets:budgets,annualBudgets:annual,categoryIcons:icons,assetTotals:assets);
    if(version>=6){
      List<List<String>> sheet(String key,List<String> header){
        final source=book.tables[key];if(source==null)throw FormatException('缺少工作表 $key');
        final r=source.rows.map((row)=>row.map((c)=>c?.value?.toString()??'').toList()).toList();
        if(r.isEmpty||r.first.length<header.length||List.generate(header.length,(i)=>r.first[i]).join('|')!=header.join('|'))throw FormatException('工作表 $key 表头无效');
        return r.skip(1).where((row)=>row.any((v)=>v.isNotEmpty)).map((row){
          if(row.length<header.length)throw FormatException('工作表 $key 字段不足');return row;
        }).toList();
      }
      final tags=<String,List<String>>{};
      for(final row in sheet('Tags',['id','tag'])){
        if(!ids.contains(row[0])||row[1].trim().isEmpty)throw const FormatException('标签引用账单无效');
        tags.putIfAbsent(row[0],()=>[]).add(row[1]);
      }
      snapshot=copySnapshot(snapshot,entries:transactions.map((e)=>LedgerEntry(id:e.id,type:e.type,category:e.category,note:e.note,date:e.date,cents:e.cents,tags:normalizedTags(tags[e.id]??[]),time:e.time)).toList());
      final names=<String,String>{},data=<String,Map<String,dynamic>>{};
      MdpSettings? mdpSettings;
      for(final row in sheet('Library',['book_id','kind','value'])){
        final id=row[0],kind=row[1];
        if(id.isEmpty)throw const FormatException('账本编号无效');
        if(kind=='mdp'){
          if(!hasTime||id!='default'||mdpSettings!=null)throw const FormatException('MDP 配置无效');
          mdpSettings=MdpSettings.decode(row[2]);
          continue;
        }
        final value=jsonDecode(row[2]);
        if(kind=='name'){
          if(names.containsKey(id)||value is! String)throw const FormatException('账本名称无效');
          names[id]=value;continue;
        }
        final fields=data.putIfAbsent(id,()=>{'entries':[],'history':[],'budgets':[],'annual':[],'rules':[]});
        if(['entries','history','budgets','annual','rules'].contains(kind)){
          if(id=='default'&&kind!='rules')throw const FormatException('默认账本重复数据');
          if(!hasTime&&kind=='entries')_rejectLegacyTime(value);
          (fields[kind] as List).add(value);
        }else if(hasBaseColumns&&kind=='currency'&&!fields.containsKey(kind)){if(value is! String)throw const FormatException('基础货币无效');fields[kind]=validCurrency(value);}
        else if(hasHoldings&&kind=='holdings'&&!fields.containsKey(kind)){
          final holdings=MarketHolding.decode(value);
          if(version<10&&holdings.any((item)=>item.symbol.isStock)){
            throw const FormatException('美股持仓需要 v10 备份');
          }
          fields[kind]=holdings.map((item)=>item.toMap()).toList();
        }
        else if((id!='default'&&['categories','icons','assets'].contains(kind)||hasAssetItems&&kind=='assets')&&!fields.containsKey(kind)){fields[kind]=value;}
        else{throw const FormatException('账本数据无效');}
      }
      if(!names.containsKey('default')||data.keys.any((k)=>!names.containsKey(k)))throw const FormatException('账本引用无效');
      if(hasBaseColumns&&names.keys.any((id)=>data[id]?['currency']==null))throw const FormatException('缺少账本基础货币');
      if(hasHoldings&&names.keys.any((id)=>data[id]?['holdings']==null))throw const FormatException('缺少账本持仓记录');
      if(hasAssetItems){
        final encoded=data['default']?['assets'];
        if(encoded is! String)throw const FormatException('缺少默认账本资产记录');
        final details=AssetTotals.decode(encoded);
        if(details.assetCents!=assets!.assetCents||details.liabilityCents!=assets.liabilityCents)throw const FormatException('资产项目与 Assets 合计不符');
        snapshot=copySnapshot(snapshot,assets:details);
      }
      final rootRules=(data['default']?['rules']??[]) as List;
      final extra={'name':names['default'],'currency':validCurrency(data['default']?['currency']),'rules':rootRules,
        if(hasHoldings)'holdings':data['default']!['holdings'],'books':[
        for(final name in names.entries)if(name.key!='default'){'id':name.key,'name':name.value,'data':data[name.key]??{}},
      ]};
      snapshot=decodeLibrary(copySnapshot(snapshot,mdpSettings:mdpSettings),jsonEncode(extra));
    } else {
      for(final row in book.tables['Library']?.rows.skip(1)??const <List<Data?>>[]){
        if(row.length<2)continue;
        final kind=row[1]?.value?.toString();
        if(kind=='mdp')throw const FormatException('MDP 配置无效');
        if(kind=='entries'&&row.length>=3&&row[0]?.value?.toString()!='default'){
          _rejectLegacyTime(jsonDecode(row[2]?.value?.toString()??'null'));
        }
      }
    }
    return snapshot;
  }

  static void _rejectLegacyTime(Object? entry){
    if(entry is Map&&(entry['time']?.toString().trim().isNotEmpty??false)){
      throw const FormatException('账单时间需要 v11 备份');
    }
  }
}
