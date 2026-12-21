part of 'ledger_app.dart';

class BillBalanceCard extends StatelessWidget {
  final int year;
  final List<int> years;
  final ValueChanged<int> onYearChanged;
  final int undated;
  final CashFlow flow;
  const BillBalanceCard({super.key,required this.year,required this.years,required this.onYearChanged,required this.flow,required this.undated});

  @override Widget build(BuildContext context) {
    final scheme=Theme.of(context).colorScheme;
    final ordered=years.toList()..sort();
    final index=ordered.indexOf(year);
    Widget amount(String label,int value)=>Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text(label,style:TextStyle(color:scheme.onSurface,fontSize:13)),
      const SizedBox(height:4),
      FittedBox(alignment:Alignment.centerLeft,fit:BoxFit.scaleDown,
        child:Text('${currencyMark(context)}${displayTotal(context,value)}',style:TextStyle(color:scheme.onSurface,fontWeight:FontWeight.w700,fontSize:18))),
    ]);
    return GlassPanel(padding:const EdgeInsets.all(18),
      child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Row(children:[
          const Expanded(child:Text('年结余',style:TextStyle(fontSize:14,fontWeight:FontWeight.w600))),
          IconButton(key:const ValueKey('annual-year-previous'),tooltip:'上一年',visualDensity:VisualDensity.compact,
            onPressed:index>0?()=>onYearChanged(ordered[index-1]):null,icon:const Icon(Icons.arrow_left,size:26)),
          Text('${year}年',key:const ValueKey('annual-card-year'),style:const TextStyle(fontSize:16,fontWeight:FontWeight.w600)),
          IconButton(key:const ValueKey('annual-year-next'),tooltip:'下一年',visualDensity:VisualDensity.compact,
            onPressed:index>=0&&index<ordered.length-1?()=>onYearChanged(ordered[index+1]):null,icon:const Icon(Icons.arrow_right,size:26)),
        ]),
        const SizedBox(height:5),
        FittedBox(fit:BoxFit.scaleDown,alignment:Alignment.centerLeft,child:Text('${currencyMark(context)}${displayTotal(context,flow.balance)}',
          key:const ValueKey('annual-balance'),style:TextStyle(fontSize:32,fontWeight:FontWeight.w800,color:scheme.primary))),
        const SizedBox(height:16),
        Row(children:[
          Expanded(child:amount('年收入',flow.income)),
          Container(width:1,height:36,color:scheme.onSurface.withValues(alpha:.15)),
          const SizedBox(width:16),
          Expanded(child:amount('年支出',flow.expense)),
        ]),
        if(undated>0)...[
          const SizedBox(height:12),
          Text('含未分月的历史支出 ${currencyMark(context)}${displayTotal(context,undated)}',style:TextStyle(fontSize:12,color:scheme.onSurface)),
        ],
      ]));
  }
}

class BillTable extends StatelessWidget {
  final List<BillRow> rows;
  final bool annual;
  final ValueChanged<LedgerPeriod> onSelect;
  const BillTable({super.key,required this.rows,required this.annual,required this.onSelect});
  @override Widget build(BuildContext context){
    final scheme=Theme.of(context).colorScheme;
    Widget cell(String value,{bool heading=false,bool first=false,bool negative=false})=>Expanded(
      flex:first?2:3,child:Align(alignment:first?Alignment.centerLeft:Alignment.centerRight,
        child:FittedBox(fit:BoxFit.scaleDown,alignment:first?Alignment.centerLeft:Alignment.centerRight,
          child:Text(value,style:TextStyle(fontSize:heading?12:14,
            fontWeight:heading?FontWeight.w400:FontWeight.w600,
            color:heading?scheme.onSurfaceVariant:negative?scheme.error:scheme.onSurface)))));
    if(rows.isEmpty)return const Padding(padding:EdgeInsets.symmetric(vertical:20),child:Center(child:Text('暂无账单')));
    final scope=annual?'年':'月';
    return GlassPanel(radius:16,
      child:Column(children:[
        Padding(padding:const EdgeInsets.fromLTRB(12,14,12,10),child:Row(children:[
          cell(annual?'年份':'月份',heading:true,first:true),
          cell('${scope}收入',heading:true),cell('${scope}支出',heading:true),cell('${scope}结余',heading:true),
          const SizedBox(width:20),
        ])),
        for(final row in rows)...[
          Divider(height:1,thickness:1,color:scheme.outlineVariant.withValues(alpha:.4)),
          InkWell(key:ValueKey('bill-${row.period.kind}-${dateKey(row.period.start)}'),
            onTap:()=>onSelect(row.period),child:Padding(padding:const EdgeInsets.symmetric(horizontal:12,vertical:13),
              child:Row(children:[
                cell(row.label,first:true),cell(displayTotal(context,row.flow.income)),
                cell(displayTotal(context,row.flow.expense)),cell(displayTotal(context,row.flow.balance),negative:row.flow.balance<0),
                Icon(Icons.chevron_right,size:20,color:scheme.onSurfaceVariant),
              ]))),
        ],
      ]));
  }
}

/// Calendar summary only. A populated day opens the existing records page;
/// no second copy of the daily entry list is maintained here.
class DailyBillCalendar extends StatelessWidget {
  final LedgerSnapshot data;
  final DateTime month;
  final ValueChanged<LedgerPeriod> onSelect;
  const DailyBillCalendar(this.data,{super.key,required this.month,required this.onSelect});

  @override Widget build(BuildContext context){
    final scheme=Theme.of(context).colorScheme;
    final first=DateTime(month.year,month.month);
    final days=DateTime(month.year,month.month+1,0).day,offset=first.weekday-1;
    final flows=dailyCashFlow(filterEntries(data.entries,month:monthKey(month)));
    return GlassPanel(radius:16,child:Padding(
      padding:const EdgeInsets.all(7),child:Column(children:[
        Row(children:[for(final d in ['一','二','三','四','五','六','日'])Expanded(
          child:Center(child:Text(d,style:TextStyle(fontSize:12,color:scheme.onSurfaceVariant))))]),
        const SizedBox(height:6),
        GridView.builder(
          key:const ValueKey('daily-bill-calendar'),shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),
          itemCount:offset+days,padding:EdgeInsets.zero,
          gridDelegate:const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount:7,
            childAspectRatio:.76,crossAxisSpacing:2,mainAxisSpacing:3),
          itemBuilder:(context,index){
            if(index<offset)return const SizedBox();
            final day=index-offset+1,date=DateTime(month.year,month.month,index-offset+1);
            final key=dateKey(date),flow=flows[key],today=key==dateKey(DateTime.now());
            Widget amount(String prefix,int cents,Color color)=>Expanded(child:Center(child:FittedBox(
              fit:BoxFit.scaleDown,child:Text('$prefix${displayTotal(context,cents)}',style:TextStyle(fontSize:10.5,color:color,fontWeight:FontWeight.w600)))));
            return Semantics(label:key,button:flow!=null,child:InkWell(
              key:ValueKey('daily-bill-$key'),onTap:flow==null?null:()=>onSelect(LedgerPeriod('日',date)),
              borderRadius:BorderRadius.circular(8),
              child:Container(padding:const EdgeInsets.symmetric(horizontal:2,vertical:3),decoration:BoxDecoration(
                color:flow!=null?scheme.surfaceContainerHighest:Colors.transparent,
                borderRadius:BorderRadius.circular(8),border:today?Border.all(color:scheme.primary):null),
                child:Column(children:[
                  Text('$day',style:TextStyle(fontSize:12,fontWeight:today?FontWeight.w800:FontWeight.w500,
                    color:today?scheme.primary:scheme.onSurface)),
                  if(flow!=null&&flow.expense>0)amount('-',flow.expense,scheme.onSurface),
                  if(flow!=null&&flow.income>0)amount('+',flow.income,scheme.primary),
                ]))));
          }),
      ])));
  }
}
