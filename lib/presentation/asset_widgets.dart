part of 'ledger_app.dart';

class AssetSummaryCard extends StatelessWidget {
  final AssetTotals totals;
  final void Function(AssetProject?)? onEdit;
  final List<MarketHolding> holdings;
  final VoidCallback? onProviders,onRefresh;
  final Map<MarketSymbol,String> refreshState;
  final DateTime? lastRefresh;
  final bool refreshing;
  const AssetSummaryCard(this.totals,{super.key,required this.onEdit,this.holdings=const [],
    this.onProviders,this.onRefresh,this.refreshState=const {},this.lastRefresh,this.refreshing=false});

  @override Widget build(BuildContext context){
    final theme=Theme.of(context),scheme=theme.colorScheme;
    final base=CurrencyScope.of(context);
    final balances=totals.balances;
    final values={for(final item in holdings)item.symbol:item.mark?.value(item.quantity,base)};
    final sum=values.values.whereType<int>().fold(totals.assetCents,(sum,value)=>sum+value);
    final complete=values.values.every((value)=>value!=null);
    String amount(int cents)=>"${currencyMark(context)}${displayTotal(context,cents)}";
    Widget column(String label,String value,{Color? color})=>Expanded(child:Padding(
      padding:const EdgeInsets.only(right:6),child:Column(
      crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(label,style:TextStyle(fontSize:12,color:scheme.onSurfaceVariant)),
        const SizedBox(height:6),
        FittedBox(fit:BoxFit.scaleDown,alignment:Alignment.centerLeft,
          child:Text(value,key:ValueKey("asset-$label"),style:TextStyle(fontSize:19,color:color??scheme.onSurface))),
      ])));
    final buttonStyle=TextButton.styleFrom(padding:const EdgeInsets.symmetric(horizontal:8));
    return GlassPanel(
      child:Padding(padding:const EdgeInsets.all(16),child:Column(
        crossAxisAlignment:CrossAxisAlignment.start,children:[
          Row(children:[
            Icon(Icons.account_balance_wallet_outlined,size:20,color:scheme.primary),
            const SizedBox(width:6),
            const Expanded(child:Text("资产",maxLines:1,overflow:TextOverflow.ellipsis,style:TextStyle(fontSize:16,fontWeight:FontWeight.w700))),
            TextButton(key:const ValueKey("market-data-providers"),onPressed:onProviders,style:buttonStyle,child:const Text("MDP",semanticsLabel:"MDP 行情来源")),
            TextButton(key:const ValueKey("open-asset-entry"),onPressed:onEdit==null?null:()=>onEdit!(null),
              style:buttonStyle,child:const Text("记资产")),
            TextButton(key:const ValueKey("refresh-market-quotes"),onPressed:onRefresh,style:buttonStyle,
              child:Text(refreshing?"更新中…":"更新")),
          ]),
          const SizedBox(height:14),
          Row(children:[
            column("项目数量","${balances.length+holdings.length}"),
            column("净资产",complete?amount(sum-totals.liabilityCents):"—",color:sum<totals.liabilityCents?scheme.error:scheme.primary),
            column("资产",complete?amount(sum):"—"),
            column("负债",amount(totals.liabilityCents)),
          ]),
          if(lastRefresh!=null||refreshing)Padding(padding:const EdgeInsets.only(top:8),child:
            Text(refreshing?"正在更新报价…":"最近尝试 ${_marketTime(lastRefresh!)}",style:theme.textTheme.bodySmall)),
          for(final project in AssetProject.values)
            if(project.manual case final manual? when balances.containsKey(manual))
              ListTile(contentPadding:EdgeInsets.zero,dense:true,
                leading:Icon(project.icon),title:Text(project.label),trailing:Text(amount(balances[manual]!)),
                onTap:onEdit==null?null:()=>onEdit!(project)),
          for(final holding in holdings)
            ListTile(contentPadding:EdgeInsets.zero,dense:true,
              leading:Icon(AssetProject.forSymbol(holding.symbol).icon),title:Text(holding.symbol.title),
              subtitle:Text([
                "数量 ${holding.quantity}",
                if(holding.mark!=null)_markLabel(holding.mark!),
                if(refreshState[holding.symbol]!=null)refreshState[holding.symbol]!,
              ].join("\n")),
              trailing:Text(values[holding.symbol]==null?"估值不可用":amount(values[holding.symbol]!)),
              onTap:onEdit==null?null:()=>onEdit!(AssetProject.forSymbol(holding.symbol))),
        ])));
  }
}

enum AssetProject {
  total("其他资产",Icons.account_balance_wallet_outlined,ManualAsset.otherAsset),
  debt("其他负债",Icons.credit_card_outlined,ManualAsset.otherDebt),
  cash("流动资金",Icons.payments_outlined,ManualAsset.liquid),
  bank("银行存款",Icons.account_balance_outlined,ManualAsset.bank),
  property("房产",Icons.home_outlined,ManualAsset.property),
  usdt("USDT",Icons.currency_exchange,null,MarketSymbol.usdt),
  btc("BTC",Icons.currency_bitcoin,null,MarketSymbol.btc),
  spy("SPY",Icons.show_chart,null,MarketSymbol.spy),
  qqq("QQQ",Icons.stacked_line_chart,null,MarketSymbol.qqq),
  nvda("NVDA",Icons.memory,null,MarketSymbol.nvda),
  tsla("TSLA",Icons.electric_car,null,MarketSymbol.tsla),
  spcx("SPCX",Icons.rocket_launch,null,MarketSymbol.spcx);

  const AssetProject(this.name,this.icon,this.manual,[this.symbol]);
  final String name;
  final IconData icon;
  final ManualAsset? manual;
  final MarketSymbol? symbol;
  String get label=>symbol?.title??name;
  static AssetProject forSymbol(MarketSymbol symbol)=>values.firstWhere((project)=>project.symbol==symbol);
}

String _marketTime(DateTime timestamp)=>timestamp.toLocal().toString().substring(0,16);

String _markLabel(MarketMark mark){
  final source=switch(mark.quote.source){
    MarketSource.coinMetrics=>"CM · 分钟参考价",
    MarketSource.coinbase=>"CB · 最近成交",
    MarketSource.eodhd=>"EODHD · 美股延迟约 15–20 分钟",
    MarketSource.eodhdClose=>"EODHD · 收盘价",
    MarketSource.manual=>"手动录入 · USD",
    MarketSource.preview=>"模拟报价",
  };
  final dayOnly=mark.quote.source==MarketSource.manual||mark.quote.source==MarketSource.eodhdClose;
  final time=mark.quote.source==MarketSource.eodhdClose?dateKey(mark.quote.asOf):dayOnly?dateKey(mark.quote.asOf.toLocal()):_marketTime(mark.quote.asOf);
  return "$source · $time${mark.staleAt(DateTime.now())?" · 已过期":""}";
}

Future<AssetProject?> _pickAssetProject(BuildContext context)=>showGlassDialog<AssetProject>(
  context:context,builder:(dialog)=>SimpleDialog(title:const Text("选择资产项目"),children:[
    for(final item in AssetProject.values)SimpleDialogOption(key:ValueKey("asset-project-${item.name}"),
      onPressed:()=>Navigator.pop(dialog,item),child:Row(children:[
        Icon(item.icon),const SizedBox(width:12),Expanded(child:Text(item.label)),
      ])),
  ]),
);

typedef _AssetChange=({AssetTotals? totals,List<MarketHolding>? holdings});

class _AssetEntryDialog extends StatefulWidget {
  const _AssetEntryDialog(this.totals,this.holdings,this.base,{required this.project,required this.refresh});
  final AssetTotals totals;
  final List<MarketHolding> holdings;
  final String base;
  final AssetProject project;
  final MarketRefresh refresh;

  @override
  State<_AssetEntryDialog> createState()=>_AssetEntryDialogState();
}

class _AssetEntryDialogState extends State<_AssetEntryDialog> {
  AssetProject get project=>widget.project;
  late final controllers={for(final symbol in MarketSymbol.values)symbol:
    TextEditingController(text:widget.holdings.where((item)=>item.symbol==symbol).firstOrNull?.quantity??"")};
  late final marks={for(final item in widget.holdings)if(item.mark!=null)item.symbol:item.mark!};
  final waiting=<MarketSymbol>{};
  final errors=<MarketSymbol,String>{};
  final form=GlobalKey<FormState>();
  late final balance=TextEditingController(text:widget.totals.balances[project.manual]==null?null:money(widget.totals.balances[project.manual]!));

  @override
  void dispose(){for(final controller in controllers.values){controller.dispose();}balance.dispose();super.dispose();}

  Future<void> update(MarketSymbol symbol,Future<MarketMark> Function() fetch,{bool manual=false}) async {
    setState((){waiting.add(symbol);errors.remove(symbol);});
    try{
      final mark=await fetch();
      if(!mounted)return;
      final saved=marks[symbol];
      if(!manual&&saved!=null&&saved.currency==mark.currency&&mark.quote.asOf.isBefore(saved.quote.asOf)){
        setState(()=>errors[symbol]='本次报价较旧，已保留已有报价');
      }else{setState(()=>marks[symbol]=mark);}
    }catch(e){
      if(mounted)setState(()=>errors[symbol]=e is StateError?e.message.toString():'无法取得报价或汇率，已保留已有数据');
    }finally{if(mounted)setState(()=>waiting.remove(symbol));}
  }

  Future<void> manualPrice(MarketSymbol symbol) async {
    final quote=await showGlassDialog<MarketQuote>(context:context,builder:(_)=>const _ManualMarketPrice());
    if(quote!=null&&mounted)await update(symbol,()=>MarketPrices.value(quote,widget.base),manual:true);
  }

  void save(){
    if(!form.currentState!.validate())return;
    final item=project;
    final symbol=item.symbol;
    if(symbol!=null){
      final holding=MarketHolding(symbol,controllers[symbol]!.text.trim(),mark:marks[symbol]);
      Navigator.pop<_AssetChange>(context,(totals:null,holdings:[
        ...widget.holdings.where((existing)=>existing.symbol!=symbol),holding,
      ]));
      return;
    }
    final amount=AssetTotals.parseAmount(balance.text)!;
    final totals=AssetTotals.fromItems({...widget.totals.balances,project.manual!:amount});
    Navigator.pop<_AssetChange>(context,(holdings:null,totals:totals));
  }

  Future<void> remove(MarketSymbol symbol) async {
    final confirmed=await showGlassDialog<bool>(context:context,builder:(dialog)=>AlertDialog(
      title:Text('删除 ${symbol.ticker} 持仓？'),
      actions:[TextButton(onPressed:()=>Navigator.pop(dialog,false),child:const Text('取消')),
        TextButton(onPressed:()=>Navigator.pop(dialog,true),child:const Text('删除'))],
    ));
    if(mounted&&confirmed==true)Navigator.pop<_AssetChange>(context,(totals:null,holdings:
      widget.holdings.where((holding)=>holding.symbol!=symbol).toList()));
  }

  Widget manual(AssetProject item)=>TextFormField(
    key:ValueKey(item==AssetProject.debt?"liability-input":"asset-input"),controller:balance,
    keyboardType:const TextInputType.numberWithOptions(decimal:true),
    decoration:InputDecoration(labelText:item.label,prefixText:currencyPrefix(widget.base)),
    validator:(text){
      final amount=AssetTotals.parseAmount(text??"");
      if(amount==null)return "请输入有效金额";
      try{AssetTotals.fromItems({...widget.totals.balances,item.manual!:amount});}
      on FormatException{return "资产合计超出支持范围";}
      return null;
    },
  );

  String? validateQuantity(String? value){
    try{marketDecimal(value??'');return null;}catch(_){return '请输入正数量，最多 12 位小数';}
  }

  Widget position(MarketSymbol symbol){
    final mark=marks[symbol], quantity=controllers[symbol]!.text;
    final value=validateQuantity(quantity)!=null?null:mark?.value(quantity,widget.base);
    return Padding(padding:const EdgeInsets.only(top:12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      TextFormField(key:ValueKey('holding-quantity-${symbol.ticker}'),controller:controllers[symbol],
        keyboardType:const TextInputType.numberWithOptions(decimal:true),validator:validateQuantity,
        onChanged:(_)=>setState((){}),decoration:InputDecoration(labelText:'${symbol.ticker} 数量')),
      Text(value==null?'估值不可用':'估值 ${currencyPrefix(widget.base)}${money(value)}'),
      if(mark!=null)Text(_markLabel(mark),style:Theme.of(context).textTheme.bodySmall),
      if(mark!=null&&mark.currency!='USD')Text('汇率时间 ${mark.fxTime.toLocal().toString().substring(0,16)}',style:Theme.of(context).textTheme.bodySmall),
      if(errors[symbol]!=null)Text(errors[symbol]!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
      Wrap(children:[
        TextButton(onPressed:waiting.contains(symbol)?null:()=>update(symbol,()=>widget.refresh(symbol,widget.base)),
          child:Text(waiting.contains(symbol)?'正在刷新…':'刷新 ${symbol.ticker} 报价')),
        TextButton(onPressed:waiting.contains(symbol)?null:()=>manualPrice(symbol),child:const Text('录入参考价')),
      ]),
    ]));
  }

  @override
  Widget build(BuildContext context){
    final item=project,symbol=project.symbol;
    return AlertDialog(
      title:const Text('记资产'),
      content:SingleChildScrollView(child:SizedBox(width:360,child:Form(key:form,child:Column(
        mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
          Row(children:[Icon(item.icon),const SizedBox(width:8),Expanded(child:Text(item.label))]),
          if(symbol!=null)...[
            position(symbol),
            if(symbol.isEtf)const Text("ETF 延迟报价或收盘价 · 在 MDP 配置个人 EODHD 密钥"),
            if(symbol.isStock)const Text("美股延迟报价或收盘价 · 在 MDP 配置个人 EODHD 密钥"),
          ]else...[const SizedBox(height:12),manual(item)],
        ],
      )))),
      actions:[
        if(symbol!=null&&widget.holdings.any((holding)=>holding.symbol==symbol))
          TextButton(onPressed:waiting.isEmpty?()=>remove(symbol):null,child:const Text('删除持仓')),
        TextButton(onPressed:()=>Navigator.pop(context),child:const Text('取消')),
        FilledButton(onPressed:waiting.isEmpty?save:null,child:const Text('保存资产')),
      ],
    );
  }
}

class _ManualMarketPrice extends StatefulWidget {
  const _ManualMarketPrice();
  @override
  State<_ManualMarketPrice> createState()=>_ManualMarketPriceState();
}

class _MarketProvidersDialog extends StatefulWidget {
  const _MarketProvidersDialog(this.initial,{required this.hasKey,required this.preview});
  final CryptoQuotes initial;
  final bool hasKey,preview;
  @override
  State<_MarketProvidersDialog> createState()=>_MarketProvidersDialogState();
}

class _MarketProvidersDialogState extends State<_MarketProvidersDialog> {
  late CryptoQuotes selected=widget.initial;
  final token=TextEditingController();
  bool clear=false;
  @override
  void dispose(){token.dispose();super.dispose();}

  @override Widget build(BuildContext context)=>AlertDialog(
    title:const Text("MDP · 行情来源"),
    content:SingleChildScrollView(child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
      SegmentedButton<CryptoQuotes>(
        segments:const [
          ButtonSegment(value:CryptoQuotes.coinMetrics,label:Text("CM")),
          ButtonSegment(value:CryptoQuotes.coinbase,label:Text("CB")),
        ],selected:{selected},onSelectionChanged:(values)=>setState(()=>selected=values.single),
      ),
      const SizedBox(height:12),
      const Text("CM · Coin Metrics · BTC / USDT 分钟参考价 · 无需密钥 · 10 次 / 6 秒 / IP"),
      const Text("CB · Coinbase Exchange · BTC / USDT 最近 USD 成交 · 无需密钥 · 10 次 / 秒 / IP"),
      const Divider(),
      const Text("EODHD · SPY / QQQ / NVDA / TSLA / SPCX · 免费个人密钥每天 20 次，提供可用的收盘价。具备延迟行情权限时约延迟 15–20 分钟。"),
      if(widget.preview)const Text("预览使用模拟报价。")else...[
        const SizedBox(height:8),
        Text(widget.hasKey?"EODHD 密钥已保存在此设备":"尚未配置 EODHD 密钥"),
        TextField(controller:token,enabled:!clear,obscureText:true,autocorrect:false,enableSuggestions:false,
          decoration:const InputDecoration(labelText:"新的 EODHD 密钥")),
        if(widget.hasKey)CheckboxListTile(value:clear,title:const Text("清除已保存的密钥"),
          onChanged:(value)=>setState(()=>clear=value??false)),
      ],
    ])),
    actions:[
      TextButton(onPressed:()=>Navigator.pop(context),child:const Text("取消")),
      FilledButton(onPressed:()=>Navigator.pop(context,(selected,clear?"":token.text.trim().isEmpty?null:token.text.trim())),
        child:Text(widget.preview?"完成":"保存")),
    ],
  );
}

class _ManualMarketPriceState extends State<_ManualMarketPrice> {
  final price=TextEditingController();
  DateTime? day;
  String? error;
  @override
  void dispose(){price.dispose();super.dispose();}

  @override
  Widget build(BuildContext context)=>AlertDialog(title:const Text('录入参考价'),
    content:Column(mainAxisSize:MainAxisSize.min,children:[
      TextField(controller:price,keyboardType:const TextInputType.numberWithOptions(decimal:true),
        decoration:InputDecoration(labelText:'每单位价格（USD）',errorText:error)),
      TextButton(onPressed:()async{
        final picked=await showDatePicker(context:context,initialDate:day??DateTime.now(),
          firstDate:DateTime(2009),lastDate:DateTime.now());
        if(mounted&&picked!=null)setState(()=>day=picked);
      },child:Text(day==null?'选择报价日期':dateKey(day!))),
    ]),
    actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('取消')),
      FilledButton(onPressed:day==null?null:(){
        try{Navigator.pop(context,MarketQuote(price.text.trim(),day!,MarketSource.manual));}
        catch(_){setState(()=>error='请输入有效 USD 报价');}
      },child:const Text('应用参考价'))],
  );
}
