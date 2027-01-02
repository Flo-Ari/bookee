part of 'ledger_app.dart';

class EntryTile extends StatelessWidget {
  final LedgerEntry entry;
  final String? icon;
  final bool reserveHourSlot;
  final VoidCallback onEdit,onDelete;
  const EntryTile(this.entry,{super.key,this.icon,this.reserveHourSlot=false,required this.onEdit,required this.onDelete});
  @override Widget build(BuildContext context){
    final scheme=Theme.of(context).colorScheme;
    return InkWell(onTap:onEdit,onLongPress:()async{
      final picked=await showGlassSheet<String>(context:context,showDragHandle:true,builder:(c)=>SafeArea(child:Column(mainAxisSize:MainAxisSize.min,children:[
        ListTile(leading:const Icon(Icons.edit_outlined),title:const Text('编辑账单'),onTap:()=>Navigator.pop(c,'edit')),
        ListTile(leading:Icon(Icons.delete_outline,color:scheme.error),title:const Text('删除账单'),onTap:()=>Navigator.pop(c,'delete')),
      ])));
      if(picked=='edit')onEdit();
      if(picked=='delete')onDelete();
    },child:Padding(padding:const EdgeInsets.symmetric(horizontal:18,vertical:13),child:Row(children:[
      CircleAvatar(radius:21,backgroundColor:scheme.surfaceContainerLow,child:Icon(iconFor(entry.category,icon),color:scheme.primary,size:22)),
      const SizedBox(width:12),
      Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(entry.category,style:const TextStyle(fontSize:16,fontWeight:FontWeight.w500)),
        if(entry.tags.isNotEmpty)Text(entry.tags.map((t)=>'#$t').join('  '),maxLines:1,overflow:TextOverflow.ellipsis,style:TextStyle(color:scheme.primary,fontSize:12)),
        if(entry.note.isNotEmpty)Text(entry.note,maxLines:2,overflow:TextOverflow.ellipsis,style:TextStyle(color:scheme.onSurfaceVariant,fontSize:12)),
      ])),
      const SizedBox(width:10),
      ConstrainedBox(
        constraints:const BoxConstraints(maxWidth:112),
        child:FittedBox(fit:BoxFit.scaleDown,alignment:Alignment.centerRight,child:Text(
          '${entry.type=='expense'?'-':'+'}${currencyMark(context)}${money(entry.cents)}',
          style:TextStyle(fontSize:17,color:entry.type=='income'?scheme.primary:scheme.onSurface))),
      ),
      if(entry.hourLabel!=null||reserveHourSlot)...[
        const SizedBox(width:8),
        SizedBox(
          width:40,
          child:entry.hourLabel==null
            ? const SizedBox.shrink()
            : Text(
                entry.hourLabel!,
                key:ValueKey('entry-hour-${entry.id}'),
                textAlign:TextAlign.right,
                maxLines:1,
                style:TextStyle(
                  fontSize:12,
                  color:scheme.onSurfaceVariant,
                  fontFeatures:const [FontFeature.tabularFigures()],
                ),
              ),
        ),
      ],
    ])));
  }
}

class MonthNavigator extends StatelessWidget {
  final DateTime month;
  final ValueChanged<DateTime> onChange;
  const MonthNavigator(this.month,this.onChange,{super.key});
  @override Widget build(BuildContext context)=>Row(children:[
    IconButton(tooltip:'上一月',onPressed:month.year==1900&&month.month==1?null:()=>onChange(DateTime(month.year,month.month-1)),icon:const Icon(Icons.chevron_left)),
    Expanded(child:Text('${month.year} 年 ${month.month} 月',textAlign:TextAlign.center,style:const TextStyle(fontSize:18,fontWeight:FontWeight.w700))),
    IconButton(tooltip:'下一月',onPressed:month.year==2200&&month.month==12?null:()=>onChange(DateTime(month.year,month.month+1)),icon:const Icon(Icons.chevron_right)),
  ]);
}

class RecordsPane extends StatefulWidget {
  final LedgerSnapshot data;
  final String initialType,initialCategory;
  final LedgerPeriod? initialPeriod;
  final ValueChanged<LedgerEntry> onEdit,onDelete;
  final VoidCallback? onToggleTotals;
  const RecordsPane(this.data,{super.key,this.initialType='',this.initialCategory='',this.initialPeriod,required this.onEdit,required this.onDelete,this.onToggleTotals});
  @override State<RecordsPane> createState()=>_RecordsPaneState();
}
class _RecordsPaneState extends State<RecordsPane>{
  final search=TextEditingController();
  late String type,category;
  LedgerPeriod? period;
  bool searching=false;
  String tag='';
  @override void initState(){super.initState();type=widget.initialType;category=widget.initialCategory;period=widget.initialPeriod??LedgerPeriod('月',DateTime.now());}
  @override void dispose(){search.dispose();super.dispose();}
  void reset(){setState((){search.clear();type='';category='';period=LedgerPeriod('月',DateTime.now());searching=false;tag='';});}
  Future<void> pickPeriod()async{
    FocusScope.of(context).unfocus();
    final selected=await showGlassDialog<DateTime>(context:context,builder:(_)=>RecordMonthDialog(period?.anchor??DateTime.now()));
    if(selected!=null&&mounted)setState(()=>period=LedgerPeriod('月',selected));
  }
  Widget summary(CashFlow flow,ColorScheme scheme){
    final p=period;
    final top=p==null?'日期':'${p.anchor.year}年';
    final label=p==null?'全部':p.kind=='月'?'${p.anchor.month}月':p.kind=='年'?'全年':p.kind=='日'?'${p.anchor.month}月${p.anchor.day}日':p.label;
    Widget amount(String name,int cents,Color color)=>Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text(name,style:TextStyle(fontSize:12,color:scheme.onSurfaceVariant)),
      const SizedBox(height:6),
      FittedBox(fit:BoxFit.scaleDown,alignment:Alignment.centerLeft,child:Text('${currencyMark(context)}${displayTotal(context,cents)}',style:TextStyle(fontSize:22,fontWeight:FontWeight.w600,color:color))),
    ]));
    return GlassPanel(key:const ValueKey('records-summary'),padding:const EdgeInsets.fromLTRB(18,12,18,16),
      child:LayoutBuilder(builder:(context,constraints)=>Row(children:[
        // Use the selector's natural width and scale long date ranges on narrow screens.
        ConstrainedBox(constraints:BoxConstraints(maxWidth:constraints.maxWidth/2),
          child:InkWell(key:const ValueKey('records-period-picker'),onTap:pickPeriod,borderRadius:BorderRadius.circular(8),
            child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              FittedBox(fit:BoxFit.scaleDown,alignment:Alignment.centerLeft,
                child:Text(top,maxLines:1,style:TextStyle(color:scheme.onSurfaceVariant,fontSize:12))),
              const SizedBox(height:5),
              FittedBox(fit:BoxFit.scaleDown,alignment:Alignment.centerLeft,child:Row(mainAxisSize:MainAxisSize.min,children:[
                Text(label,maxLines:1,style:TextStyle(fontSize:p?.kind=='月'?23:16,fontWeight:FontWeight.w700)),
                const Icon(Icons.arrow_drop_down,size:20),
              ])),
            ]))),
        const SizedBox(width:4),
        Container(key:const ValueKey('records-summary-divider'),width:1,height:36,color:scheme.outlineVariant),
        const SizedBox(width:10),
        amount('收入',flow.income,scheme.primary),
        const SizedBox(width:10),
        amount('支出',flow.expense,scheme.onSurface),
      ])));
  }
  @override Widget build(BuildContext context){
    final s=widget.data,scheme=Theme.of(context).colorScheme;
    final categories=<String>{if(type.isEmpty)...(s.categories['expense']??[]),if(type.isEmpty)...(s.categories['income']??[]),
      if(type.isNotEmpty)...(s.categories[type]??[]),if(category.isNotEmpty)category};
    final tagChoices=<String>{for(final e in s.entries)...e.tags}.toList()..sort();
    final entries=filterEntries(s.entries,query:search.text,type:type,category:category,period:period).where((e)=>tag.isEmpty||e.tags.contains(tag)).toList();
    final reserveHourSlot=entries.any((e)=>e.hourLabel!=null);
    final groups=<String,List<LedgerEntry>>{};
    for(final e in entries){groups.putIfAbsent(e.date,()=>[]).add(e);}
    final filtered=type.isNotEmpty||category.isNotEmpty||search.text.isNotEmpty||tag.isNotEmpty;
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Padding(padding:const EdgeInsets.fromLTRB(12,8,12,0),child:summary(cashFlow(entries),scheme)),
      Column(key:const ValueKey('records-toolbar'),crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Padding(padding:const EdgeInsets.fromLTRB(12,8,8,6),child:Row(children:[
          Expanded(flex:3,child:CategoryGridChoice(key:const ValueKey('records-category-filter'),value:category,values:['',...categories],label:(v)=>v.isEmpty?'全部分类':v,
            icon:(v)=>v.isEmpty?Icons.grid_view_outlined:iconFor(v,s.icon(type.isEmpty?(s.categories['expense']?.contains(v)==true?'expense':'income'):type,v)),onChange:(v)=>setState(()=>category=v))),
          const SizedBox(width:5),
          Expanded(flex:2,child:CompactChoice<String>(value:type,values:const ['','expense','income'],label:(v)=>v=='expense'?'支出':v=='income'?'收入':'全部',onChange:(v)=>setState((){type=v;category='';}))),
          if(widget.onToggleTotals!=null)IconButton(tooltip:TotalsVisibility.of(context)?'显示总金额':'隐藏总金额',onPressed:widget.onToggleTotals,icon:Icon(TotalsVisibility.of(context)?Icons.visibility_off_outlined:Icons.visibility_outlined)),
          IconButton(tooltip:'搜索账单',onPressed:()=>setState(()=>searching=!searching),icon:Icon(searching?Icons.search_off:Icons.search)),
        ])),
        if(tagChoices.isNotEmpty)Padding(padding:const EdgeInsets.symmetric(horizontal:12),child:Align(alignment:Alignment.centerLeft,
          child:CompactChoice<String>(value:tagChoices.contains(tag)?tag:'',values:['',...tagChoices],label:(v)=>v.isEmpty?'全部标签':'#$v',icon:(_)=>Icons.label_outline,onChange:(v)=>setState(()=>tag=v)))),
        if(searching)Padding(padding:const EdgeInsets.fromLTRB(16,0,16,10),child:TextField(controller:search,onChanged:(_)=>setState((){}),
          decoration:InputDecoration(hintText:'搜索备注、标签、分类、日期或金额',prefixIcon:const Icon(Icons.search),
            suffixIcon:search.text.isEmpty?null:IconButton(tooltip:'清空搜索',onPressed:()=>setState(search.clear),icon:const Icon(Icons.close))))),
        if(filtered)Padding(padding:const EdgeInsets.symmetric(horizontal:16),child:Row(children:[
          Expanded(child:Text('账单 · ${entries.length} 笔',style:TextStyle(color:scheme.onSurfaceVariant,fontSize:12))),
          TextButton(onPressed:reset,child:const Text('清除筛选')),
        ])),
      ]),
      Expanded(child:ListView(key:const ValueKey('records-list'),primary:false,padding:const EdgeInsets.only(bottom:100),children:[
        if(entries.isEmpty)const Empty(icon:Icons.receipt_long_outlined,text:'没有符合条件的账单'),
        for(final group in groups.entries)...[
          Divider(height:1,color:scheme.outlineVariant.withValues(alpha:.55)),
          Builder(builder:(context){
            final flow=cashFlow(group.value);
            return Padding(
              key:ValueKey('records-day-header-${group.key}'),
              padding:const EdgeInsets.fromLTRB(18,12,18,5),
              child:Row(children:[
                Expanded(child:Text(_dayLabel(group.key),maxLines:1,overflow:TextOverflow.ellipsis,
                  style:TextStyle(color:scheme.onSurfaceVariant,fontSize:12))),
                if(flow.income>0)...[
                  const SizedBox(width:8),
                  ConstrainedBox(
                    constraints:const BoxConstraints(maxWidth:108),
                    child:FittedBox(fit:BoxFit.scaleDown,alignment:Alignment.centerRight,child:Text(
                      '收入 ${currencyMark(context)}${displayTotal(context,flow.income)}',
                      key:ValueKey('records-day-income-${group.key}'),
                      maxLines:1,
                      style:TextStyle(color:scheme.onSurfaceVariant,fontSize:12),
                    )),
                  ),
                ],
                const SizedBox(width:10),
                ConstrainedBox(
                  constraints:const BoxConstraints(maxWidth:124),
                  child:FittedBox(fit:BoxFit.scaleDown,alignment:Alignment.centerRight,child:Text(
                    '支出 ${currencyMark(context)}${displayTotal(context,flow.expense)}',
                    key:ValueKey('records-day-expense-${group.key}'),
                    maxLines:1,
                    style:TextStyle(color:scheme.onSurfaceVariant,fontSize:12),
                  )),
                ),
              ]),
            );
          }),
          for(final e in group.value)EntryTile(e,icon:s.icon(e.type,e.category),reserveHourSlot:reserveHourSlot,onEdit:()=>widget.onEdit(e),onDelete:()=>widget.onDelete(e)),
        ],
        if(s.history.isNotEmpty)Padding(padding:const EdgeInsets.all(16),child:Text('历史年度汇总无逐笔日期，不列入明细。',style:TextStyle(color:scheme.onSurfaceVariant,fontSize:11))),
      ])),
    ]);
  }
  String _dayLabel(String iso){
    final d=DateTime.parse(iso);
    final prefix=period==null||period!.kind=='年'?'${d.year}年':'';
    return '$prefix${d.month}月${d.day}日 星期${['一','二','三','四','五','六','日'][d.weekday-1]}';
  }
}

class RecordMonthDialog extends StatefulWidget{
  final DateTime initial;
  const RecordMonthDialog(this.initial,{super.key});
  @override State<RecordMonthDialog> createState()=>_RecordMonthDialogState();
}
class _RecordMonthDialogState extends State<RecordMonthDialog>{
  late int year=widget.initial.year;
  @override Widget build(BuildContext context)=>AlertDialog(title:const Text('选择月份'),content:SizedBox(width:280,child:Column(mainAxisSize:MainAxisSize.min,children:[
    Row(mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[
      IconButton(tooltip:'上一年',onPressed:year>1900?()=>setState(()=>year--):null,icon:const Icon(Icons.arrow_left)),
      Text('${year}年',style:const TextStyle(fontWeight:FontWeight.w600)),
      IconButton(tooltip:'下一年',onPressed:year<2200?()=>setState(()=>year++):null,icon:const Icon(Icons.arrow_right)),
    ]),
    for(var r=0;r<4;r++)Row(children:[
      for(var c=1;c<=3;c++)Expanded(child:TextButton(onPressed:()=>Navigator.pop(context,DateTime(year,r*3+c)),child:Text('${r*3+c}月'))),
    ]),
  ])),actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('取消'))]);
}

class OtherPane extends StatefulWidget{
  final LedgerSnapshot data;
  final Future<void> Function(LedgerBudget) onSave,onDelete;
  final Future<void> Function(AnnualBudget) onSaveAnnual,onDeleteAnnual;
  final AssetTotals assetTotals;
  final void Function(AssetProject?)? onAssets;
  final VoidCallback? onProviders,onRefresh;
  final bool refreshingMarket;
  const OtherPane(this.data,{super.key,required this.onSave,required this.onDelete,required this.onSaveAnnual,required this.onDeleteAnnual,required this.assetTotals,required this.onAssets,
    this.onProviders,this.onRefresh,this.refreshingMarket=false});
  @override State<OtherPane> createState()=>_OtherPaneState();
}
class _OtherPaneState extends State<OtherPane>{
  DateTime month=DateTime.now();
  int year=DateTime.now().year;
  bool annual=false;
  List<({String category,int cents,int spent})> get budgets {
    final data=widget.data;
    final rows=annual
      ? [for(final b in data.annualBudgets??<AnnualBudget>[])if(b.year==year)(category:b.category,cents:b.cents,spent:annualBudgetSpent(data,b))]
      : [for(final b in data.budgets)if(b.month==monthKey(month))(category:b.category,cents:b.cents,spent:budgetSpent(data,b))];
    return rows..sort((a,b)=>a.category.compareTo(b.category));
  }
  Future<void> edit({String? category,int? cents,bool overall=false})async{
    final isAnnual=annual,selectedYear=year,selectedMonth=monthKey(month);
    final owned=budgets.map((b)=>b.category).toSet();
    final cats=<String>{...?widget.data.categories['expense'],if(category!=null)category}
      ..removeWhere((c)=>c.isEmpty||(owned.contains(c)&&c!=category));
    if(!overall&&cats.isEmpty){
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('所有支出分类都已经设置预算')));return;
    }
    final result=await showGlassDialog<(String,int)>(context:context,builder:(context)=>CurrencyScope(code:widget.data.baseCurrency,child:BudgetDialog(category:overall?'':(category??cats.first),
      categories:cats.toList(),cents:cents,overall:overall,annual:isAnnual,icon:(c)=>iconFor(c,widget.data.icon('expense',c)))));
    if(result==null||!mounted)return;
    if(isAnnual){await widget.onSaveAnnual(AnnualBudget(selectedYear,result.$1,result.$2));}
    else{await widget.onSave(LedgerBudget(selectedMonth,result.$1,result.$2));}
  }
  @override Widget build(BuildContext context){
    final scheme=Theme.of(context).colorScheme;
    final rows=budgets;
    final hasOverall=rows.any((b)=>b.category.isEmpty);
    return ListView(padding:const EdgeInsets.fromLTRB(18,8,18,24),children:[
      GlassPanel(key:const ValueKey('budget-section'),
        child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Row(children:[
            Icon(Icons.savings_outlined,size:20,color:scheme.primary),
            const SizedBox(width:8),
            const Expanded(child:Text('预算',style:TextStyle(fontSize:16,fontWeight:FontWeight.w700))),
          ]),
          const SizedBox(height:8),
          Row(children:[
            for(final v in [false,true])Expanded(child:TextButton(
              style:TextButton.styleFrom(backgroundColor:annual==v?scheme.primaryContainer:Colors.transparent),
              onPressed:()=>setState(()=>annual=v),child:Text(v?'年预算':'月预算',style:TextStyle(fontWeight:annual==v?FontWeight.w700:FontWeight.w400)))),
          ]),
          if(annual)Row(children:[
            IconButton(tooltip:'上一预算年',onPressed:year>1900?()=>setState(()=>year--):null,icon:const Icon(Icons.chevron_left)),
            Expanded(child:Text('$year 年',textAlign:TextAlign.center,style:const TextStyle(fontSize:18,fontWeight:FontWeight.w700))),
            IconButton(tooltip:'下一预算年',onPressed:year<2200?()=>setState(()=>year++):null,icon:const Icon(Icons.chevron_right)),
          ])else MonthNavigator(month,(d)=>setState(()=>month=d)),
          if(!hasOverall)ListTile(contentPadding:EdgeInsets.zero,title:const Text('尚未设置总预算'),trailing:const Icon(Icons.add_circle_outline),onTap:()=>edit(overall:true)),
          for(final b in rows)...[
            const Divider(height:16),
            BudgetCard(category:b.category,cents:b.cents,spent:b.spent,annual:annual,
              onEdit:()=>edit(category:b.category,cents:b.cents,overall:b.category.isEmpty),
              onDelete:()=>annual?widget.onDeleteAnnual(AnnualBudget(year,b.category,b.cents)):widget.onDelete(LedgerBudget(monthKey(month),b.category,b.cents))),
          ],
          const SizedBox(height:8),
          TextButton.icon(onPressed:()=>edit(),icon:const Icon(Icons.add),label:const Text('添加分类预算')),
        ]))),
      const SizedBox(height:12),
      AssetSummaryCard(widget.assetTotals,onEdit:widget.onAssets,holdings:widget.data.holdings??[],onProviders:widget.onProviders,
        onRefresh:widget.onRefresh,refreshing:widget.refreshingMarket),
    ]);
  }
}

class BudgetDialog extends StatefulWidget {
  final String category;
  final List<String> categories;
  final int? cents;
  final bool overall,annual;
  final IconData Function(String) icon;
  const BudgetDialog({super.key,required this.category,required this.categories,required this.cents,required this.overall,required this.annual,required this.icon});
  @override State<BudgetDialog> createState()=>_BudgetDialogState();
}
class _BudgetDialogState extends State<BudgetDialog>{
  late String category;
  late TextEditingController amount;
  String? error;
  @override void initState(){super.initState();category=widget.category;amount=TextEditingController(text:widget.cents==null?'':money(widget.cents!));}
  @override void dispose(){amount.dispose();super.dispose();}
  @override Widget build(BuildContext context)=>AlertDialog(title:Text(widget.overall?(widget.annual?'年度总预算':'月度总预算'):(widget.annual?'年度分类预算':'月度分类预算')),
    content:Column(mainAxisSize:MainAxisSize.min,children:[
      if(!widget.overall&&widget.cents==null)CategoryGridChoice(key:const ValueKey('budget-category-filter'),value:category,values:widget.categories,label:(v)=>v,icon:widget.icon,onChange:(v)=>setState(()=>category=v)),
      if(!widget.overall&&widget.cents!=null)Text(category),
      TextField(controller:amount,autofocus:widget.overall||widget.cents!=null,keyboardType:const TextInputType.numberWithOptions(decimal:true),
        decoration:InputDecoration(labelText:'预算金额',prefixText:currencyMark(context),errorText:error)),
    ]),actions:[
      TextButton(onPressed:()=>Navigator.pop(context),child:const Text('取消')),
      FilledButton(onPressed:(){
        final cents=parseMoney(amount.text);
        if(cents==null){setState(()=>error='请输入大于 0 的金额');return;}
        Navigator.pop(context,(category,cents));
      },child:const Text('保存预算')),
    ]);
}

class BudgetCard extends StatelessWidget {
  final String category;
  final int cents,spent;
  final bool annual;
  final VoidCallback onEdit,onDelete;
  const BudgetCard({super.key,required this.category,required this.cents,required this.annual,required this.spent,required this.onEdit,required this.onDelete});
  @override Widget build(BuildContext context){
    final remaining=cents-spent;
    final color=remaining<0?Theme.of(context).colorScheme.error:Theme.of(context).colorScheme.primary;
    return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Row(children:[
        Expanded(child:Text(category.isEmpty?(annual?'年度总预算':'月度总预算'):category,style:const TextStyle(fontWeight:FontWeight.bold,fontSize:16))),
        IconButton(tooltip:'编辑预算',onPressed:onEdit,icon:const Icon(Icons.edit_outlined,size:19)),
        IconButton(tooltip:'删除预算',onPressed:onDelete,icon:const Icon(Icons.delete_outline,size:19)),
      ]),
      if(category.isEmpty)...[
        Text(remaining<0?'超支 ${currencyMark(context)}${displayTotal(context,-remaining)}':'剩余 ${currencyMark(context)}${displayTotal(context,remaining)}',key:const ValueKey('overall-budget-difference'),
          style:TextStyle(color:color,fontSize:23,fontWeight:FontWeight.w700)),
        const SizedBox(height:8),
      ],
      Text('已用 ${currencyMark(context)}${displayTotal(context,spent)} / ${currencyMark(context)}${displayTotal(context,cents)}',style:const TextStyle()),
      const SizedBox(height:9),
      ClipRRect(borderRadius:BorderRadius.circular(5),child:LinearProgressIndicator(minHeight:8,value:(spent/cents).clamp(0.0,1.0).toDouble(),color:color,backgroundColor:Theme.of(context).colorScheme.surfaceContainerHighest)),
      if(category.isNotEmpty)...[
        const SizedBox(height:8),
        Text(remaining<0?'超支 ${currencyMark(context)}${displayTotal(context,-remaining)}':'剩余 ${currencyMark(context)}${displayTotal(context,remaining)}',style:TextStyle(color:color,fontWeight:FontWeight.w700)),
      ],
    ]);
  }
}

class TrendBars extends StatelessWidget {
  final List<MapEntry<String,int>> values;
  final String emptyMessage;
  final String? footnote;
  const TrendBars(this.values,{super.key,this.emptyMessage='暂无带日期的记录',this.footnote});
  @override Widget build(BuildContext context){
    final maxValue=values.fold<int>(0,(a,b)=>max(a,b.value));
    final hourly=values.length==24;
    return GlassPanel(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text('明细趋势',style:Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight:FontWeight.w700)),
      if(maxValue==0)Padding(padding:const EdgeInsets.symmetric(vertical:18),child:Text(emptyMessage,style:const TextStyle())),
      if(maxValue>0)...[
        const SizedBox(height:10),
        Row(crossAxisAlignment:CrossAxisAlignment.end,children:[
          for(var i=0;i<values.length;i++)Expanded(child:Tooltip(message:'${values[i].key} · ${currencyMark(context)}${displayTotal(context,values[i].value)}',child:SizedBox(
            height:86,child:Align(alignment:Alignment.bottomCenter,child:Container(
              key:ValueKey('trend-bar-${values[i].key}'),
              margin:EdgeInsets.symmetric(horizontal:values.length>16?1:2),
              height:values[i].value==0?2:8+78*values[i].value/maxValue,
              decoration:BoxDecoration(color:values[i].value==0?Theme.of(context).colorScheme.surfaceContainerHighest:Theme.of(context).colorScheme.primary,borderRadius:BorderRadius.circular(4))))))),
        ]),
        const SizedBox(height:4),
        if(hourly)LayoutBuilder(builder:(context,constraints){
          const ticks=[0,6,12,18,23];
          const labelWidth=34.0;
          final maxLeft=max(0.0,constraints.maxWidth-labelWidth);
          return SizedBox(
            height:18,
            width:constraints.maxWidth,
            child:Stack(children:[
              for(final i in ticks)Positioned(
                left:(((i+0.5)/24)*constraints.maxWidth-labelWidth/2).clamp(0.0,maxLeft).toDouble(),
                top:0,
                width:labelWidth,
                child:FittedBox(
                  fit:BoxFit.scaleDown,
                  child:Text(values[i].key,key:ValueKey('trend-tick-${values[i].key}'),textAlign:TextAlign.center,maxLines:1,style:const TextStyle(fontSize:10)),
                ),
              ),
            ]),
          );
        })else Row(children:[
          for(var i=0;i<values.length;i++)Expanded(child:(values.length<=12||i==0||i==values.length-1||i%5==0)
            ? FittedBox(fit:BoxFit.scaleDown,child:Text(values[i].key,key:ValueKey('trend-tick-${values[i].key}'),style:const TextStyle(fontSize:10)))
            : const SizedBox(height:12)),
        ]),
      ],
      if(footnote!=null)Padding(padding:const EdgeInsets.only(top:8),child:Text(footnote!,style:Theme.of(context).textTheme.bodySmall)),
    ])));
  }
}

class DistributionRing extends StatelessWidget {
  final List<MapEntry<String,int>> rows;
  final int total;
  const DistributionRing(this.rows,this.total,{super.key});
  static const palette=[Color(0xFF666666),Color(0xFF949494),Color(0xFFBBBBBB),Color(0xFF454545),Color(0xFFD4D4D4),Color(0xFF818181)];
  @override Widget build(BuildContext context)=>GlassPanel(child:Padding(
    padding:const EdgeInsets.all(13),child:Row(children:[
      Semantics(label:'分类占比环形图',child:SizedBox(width:100,height:100,child:CustomPaint(painter:_RingPainter(rows,total)))),
      const SizedBox(width:14),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        for(var i=0;i<min(rows.length,5);i++)Padding(padding:const EdgeInsets.symmetric(vertical:3),child:Row(children:[
          Container(width:9,height:9,decoration:BoxDecoration(color:palette[i],shape:BoxShape.circle)),
          const SizedBox(width:6),Expanded(child:Text(rows[i].key,maxLines:1,overflow:TextOverflow.ellipsis)),
          Text('${(rows[i].value/total*100).toStringAsFixed(1)}%',style:const TextStyle(fontSize:12)),
        ])),
        if(rows.length>5)const Text('其余分类见下方完整排行',style:TextStyle(fontSize:11)),
      ]))
    ])));
}
class _RingPainter extends CustomPainter {
  final List<MapEntry<String,int>> rows;
  final int total;
  _RingPainter(this.rows,this.total);
  @override void paint(Canvas canvas,Size size){
    final rect=Rect.fromCircle(center:size.center(Offset.zero),radius:size.shortestSide/2-9);
    final paint=Paint()..style=PaintingStyle.stroke..strokeWidth=14;
    double angle=-pi/2;
    for(var i=0;i<rows.length;i++){
      final sweep=rows[i].value/total*2*pi;
      paint.color=DistributionRing.palette[min(i,5)];
      canvas.drawArc(rect,angle,sweep,false,paint);
      angle+=sweep;
    }
  }
  @override bool shouldRepaint(covariant _RingPainter oldDelegate)=>true;
}
