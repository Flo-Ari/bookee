import 'dart:convert';
import 'asset_totals.dart';
import 'currency.dart';
import 'market_holdings.dart';
part 'book_models.dart';

String money(int cents) => (cents / 100).toStringAsFixed(2);
String dateKey(DateTime t) => '${t.year.toString().padLeft(4,'0')}-${t.month.toString().padLeft(2,'0')}-${t.day.toString().padLeft(2,'0')}';

bool validEntryTime(String value) =>
    RegExp(r'^([01]\d|2[0-3]):[0-5]\d:[0-5]\d$').hasMatch(value);

String timeKey(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}';

String? normalizeEntryTime(Object? value) {
  if (value == null) return null;
  if (value is String) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return null;
    if (validEntryTime(trimmed)) return trimmed;
  }
  throw const FormatException('账单时间格式应为 HH:mm:ss');
}

int? parseMoney(String value) {
  final match = RegExp(r'^(\d{1,10})(?:\.(\d{1,2}))?$').firstMatch(value.trim());
  if (match == null) return null;
  final cents = int.parse(match.group(1)!) * 100 +
      int.parse((match.group(2) ?? '').padRight(2, '0'));
  return cents > 0 ? cents : null;
}

class LedgerEntry {
  final String id, type, category, note, date;
  final String? time;
  final int cents;
  final List<String> tags;
  const LedgerEntry({required this.id, required this.type, required this.category,
    required this.note, required this.date, required this.cents,this.tags=const [],this.time});
  int? get hour => time == null ? null : int.parse(time!.substring(0, 2));
  String? get hourLabel => hour == null ? null : '${hour!.toString().padLeft(2, '0')}:00';
  factory LedgerEntry.fromMap(Map<String, Object?> m) => LedgerEntry(
    id: m['id'] as String, type: m['type'] as String, category: m['category'] as String,
    note: m['note'] as String, date: m['date'] as String, cents: m['cents'] as int,tags:decodeTags(m['tags']),
    time:normalizeEntryTime(m['time']));
  Map<String,Object?> toMap() => {'id':id,'type':type,'category':category,
    'note':note,'date':date,'cents':cents,'tags':jsonEncode(tags),'time':time};
}

class HistoricAmount {
  final int year, cents;
  final String category;
  const HistoricAmount(this.year, this.category, this.cents);
  factory HistoricAmount.fromMap(Map<String,Object?> m) =>
    HistoricAmount(m['year'] as int,m['category'] as String,m['cents'] as int);
  Map<String,Object?> toMap() => {'year':year,'category':category,'cents':cents};
}

class LedgerSnapshot {
  final List<HistoricAmount> history;
  final List<LedgerEntry> entries;
  final Map<String,List<String>> categories;
  final List<LedgerBudget> budgets;
  final List<AnnualBudget>? annualBudgets; // null = legacy backup without annual limits
  final Map<String,Map<String,String>> categoryIcons;
  /// Null indicates an old backup with no asset field, not an explicit zero balance.
  final AssetTotals? assetTotals;
  final List<MarketHolding>? holdings;
  final MdpSettings? mdpSettings;
  final List<RecurringRule>? rules;
  final List<LedgerBook>? books;
  final String? bookName;
  final String baseCurrency;
  const LedgerSnapshot(this.history,this.entries,this.categories,{this.budgets=const [],this.annualBudgets,this.categoryIcons=const {},this.assetTotals,this.holdings,this.mdpSettings,this.rules,this.books,this.bookName,this.baseCurrency='CNY'});
  bool get hasMoneyData=>entries.isNotEmpty||history.isNotEmpty||budgets.isNotEmpty||(annualBudgets?.isNotEmpty??false)||(rules?.isNotEmpty??false)||(holdings?.isNotEmpty??false)||(assetTotals?.assetCents??0)!=0||(assetTotals?.liabilityCents??0)!=0;
  String? icon(String type,String name)=>categoryIcons[type]?[name];
}

class LedgerPeriod {
  final String kind;
  final DateTime anchor;
  const LedgerPeriod(this.kind,this.anchor);
  DateTime get start {
    if (kind == '年') return DateTime(anchor.year);
    if (kind == '月') return DateTime(anchor.year,anchor.month);
    final day = DateTime(anchor.year,anchor.month,anchor.day);
    if (kind == '日') return day;
    return DateTime(day.year,day.month,day.day-(day.weekday-1));
  }
  DateTime get end {
    if (kind == '年') return DateTime(anchor.year+1);
    if (kind == '月') return DateTime(anchor.year,anchor.month+1);
    return DateTime(start.year,start.month,start.day+(kind=='日'?1:7));
  }
  bool contains(String iso) => iso.compareTo(dateKey(start))>=0 && iso.compareTo(dateKey(end))<0;
  LedgerPeriod shift(int n) => LedgerPeriod(kind,kind=='年' ? DateTime(anchor.year+n,1,1) :
    kind=='月' ? DateTime(anchor.year,anchor.month+n,1) : DateTime(anchor.year,anchor.month,anchor.day+(kind=='日'?1:7)*n));
  String get label=>labelAt(DateTime.now());
  String labelAt(DateTime today){
    if(kind=='年')return '${anchor.year} 年';
    if(kind=='月')return '${anchor.year} 年 ${anchor.month} 月';
    if(kind=='日')return '${anchor.year} 年 ${anchor.month} 月 ${anchor.day} 日';
    final thisWeek=LedgerPeriod('周',today).start;
    final lastWeek=DateTime(thisWeek.year,thisWeek.month,thisWeek.day-7);
    if(start==thisWeek)return '本周';
    if(start==lastWeek)return '上周';
    final last=DateTime(end.year,end.month,end.day-1);
    return '${start.month}月${start.day}日 – ${last.month}月${last.day}日';
  }
}

Map<String,int> totalsFor(LedgerSnapshot snap, LedgerPeriod period, String type) {
  final totals = <String,int>{};
  void add(String category,int amount) => totals.update(category,(v)=>v+amount,ifAbsent:()=>amount);
  for (final e in snap.entries) {
    if(e.type==type && period.contains(e.date)) add(e.category,e.cents);
  }
  if (type=='expense' && period.kind=='年') {
    for(final h in snap.history) { if(h.year==period.anchor.year) add(h.category,h.cents); }
  }
  return totals;
}

/// Monthly limit in cents. An empty category is the overall spending limit.
class LedgerBudget {
  final String month, category;
  final int cents;
  const LedgerBudget(this.month,this.category,this.cents);
  factory LedgerBudget.fromMap(Map<String,Object?> m) =>
    LedgerBudget(m['month'] as String,m['category'] as String,m['cents'] as int);
  Map<String,Object?> toMap()=>{'month':month,'category':category,'cents':cents};
}

class AnnualBudget {
  final int year,cents;
  final String category;
  const AnnualBudget(this.year,this.category,this.cents);
  factory AnnualBudget.fromMap(Map<String,Object?> m)=>AnnualBudget(m['year'] as int,m['category'] as String,m['cents'] as int);
  Map<String,Object?> toMap()=>{'year':year,'category':category,'cents':cents};
  bool get valid=>year>=1900&&year<=2200&&cents>0&&cents<=999999999999;
}

int annualBudgetSpent(LedgerSnapshot s,AnnualBudget b){
  final totals=totalsFor(s,LedgerPeriod('年',DateTime(b.year)),'expense');
  return b.category.isEmpty?totals.values.fold(0,(sum,v)=>sum+v):totals[b.category]??0;
}

String monthKey(DateTime d)=>dateKey(d).substring(0,7);

bool validMonth(String value) {
  if(!RegExp(r'^\d{4}-(0[1-9]|1[0-2])$').hasMatch(value)) return false;
  final year=int.parse(value.substring(0,4));
  return year>=1900&&year<=2200;
}

/// Only dated transactions contribute to daily/monthly views.
class CashFlow {
  final int income,expense;
  const CashFlow(this.income,this.expense);
  int get balance=>income-expense;
}
CashFlow cashFlow(Iterable<LedgerEntry> entries) {
  int income=0,expense=0;
  for(final e in entries) {
    if(e.type=='income') {income+=e.cents;} else if(e.type=='expense') {expense+=e.cents;}
  }
  return CashFlow(income,expense);
}

List<LedgerEntry> filterEntries(Iterable<LedgerEntry> entries,{
  String query='',String type='',String category='',String? month,String? day,
  LedgerPeriod? period,
}) {
  final q=query.trim().toLowerCase();
  return entries.where((e)=>
    (type.isEmpty||e.type==type)&&(category.isEmpty||e.category==category)&&
    (month==null||e.date.startsWith('$month-'))&&(day==null||e.date==day)&&
    (period==null||period.contains(e.date))&&
    (q.isEmpty||e.category.toLowerCase().contains(q)||e.note.toLowerCase().contains(q)||
      e.date.contains(q)||money(e.cents).contains(q)||e.tags.any((tag)=>tag.toLowerCase().contains(q)))).toList()
      ..sort((a,b){
        final byDate=b.date.compareTo(a.date);
        return byDate!=0?byDate:(b.time??'').compareTo(a.time??'');
      });
}

Map<String,CashFlow> dailyCashFlow(Iterable<LedgerEntry> entries) {
  final grouped=<String,List<LedgerEntry>>{};
  for(final e in entries) {grouped.putIfAbsent(e.date,()=>[]).add(e);}
  return grouped.map((day,items)=>MapEntry(day,cashFlow(items)));
}

int budgetSpent(LedgerSnapshot snap,LedgerBudget budget)=>cashFlow(filterEntries(
  snap.entries,month:budget.month,type:'expense',category:budget.category)).expense;

/// Trend uses recorded dates and times. Daily trends cannot place untimed entries.
List<MapEntry<String,int>> trendFor(LedgerSnapshot s,LedgerPeriod p,String type) {
  final values=<String,int>{};
  final entries=filterEntries(s.entries,type:type,period:p);
  if(p.kind=='日'){
    for(var hour=0;hour<24;hour++){
      values['${hour.toString().padLeft(2, '0')}:00']=0;
    }
    for(final e in entries){
      if(e.hourLabel case final hour?)values[hour]=values[hour]!+e.cents;
    }
    return values.entries.toList();
  }
  if(p.kind=='年'){
    for(int i=1;i<=12;i++){values['$i月']=0;}
  } else {
    for(var d=p.start;d.isBefore(p.end);d=DateTime(d.year,d.month,d.day+1)){
      values['${d.day}日']=0;
    }
  }
  for(final e in entries){
    final d=DateTime.parse(e.date);
    final key=p.kind=='年'?'${d.month}月':'${d.day}日';
    values.update(key,(v)=>v+e.cents,ifAbsent:()=>e.cents);
  }
  return values.entries.toList();
}

List<String> recentNotes(Iterable<LedgerEntry> entries,String type,String category) {
  final ordered=filterEntries(entries,type:type,category:category);
  final seen=<String>{};
  for(final e in ordered) {
    if(e.note.trim().isNotEmpty) seen.add(e.note);
    if(seen.length>=6) break;
  }
  return seen.toList();
}

/// Annual imported category totals have no month/date. They contribute to
/// annual balances only, never to a fabricated month or dated transaction.
int undatedExpenseForYear(LedgerSnapshot s,int year) =>
    s.history.where((h)=>h.year==year).fold(0,(sum,h)=>sum+h.cents);

CashFlow cashFlowForPeriod(LedgerSnapshot s,LedgerPeriod p) {
  final dated=cashFlow(s.entries.where((e)=>p.contains(e.date)));
  return CashFlow(dated.income,dated.expense+
    (p.kind=='年'?undatedExpenseForYear(s,p.anchor.year):0));
}

class BillRow {
  final LedgerPeriod period;
  final CashFlow flow;
  const BillRow(this.period,this.flow);
  String get label=>period.kind=='年'?'${period.anchor.year}年':'${period.anchor.month}月';
}

bool hasCashFlow(CashFlow flow)=>flow.income!=0||flow.expense!=0;

List<BillRow> monthBills(LedgerSnapshot s,int year) {
  final rows=<BillRow>[];
  for(var month=12;month>=1;month--){
    final period=LedgerPeriod('月',DateTime(year,month));
    final flow=cashFlowForPeriod(s,period);
    if(hasCashFlow(flow))rows.add(BillRow(period,flow));
  }
  return rows;
}

List<int> billYears(LedgerSnapshot s) => <int>{...s.history.map((h)=>h.year),
  ...s.entries.map((e)=>DateTime.parse(e.date).year)}.toList()..sort((a,b)=>b.compareTo(a));

/// No synthetic year rows; optionally limit the annual table to an inclusive range.
List<BillRow> yearBills(LedgerSnapshot s,{int? from,int? to}) => [
  for(final year in billYears(s))
    if((from==null||year>=from)&&(to==null||year<=to))
      BillRow(LedgerPeriod('年',DateTime(year)),cashFlowForPeriod(s,LedgerPeriod('年',DateTime(year)))),
];

CashFlow sumBillRows(Iterable<BillRow> rows) => rows.fold(const CashFlow(0,0),
  (total,row)=>CashFlow(total.income+row.flow.income,total.expense+row.flow.expense));
