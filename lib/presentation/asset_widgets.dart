part of 'ledger_app.dart';

class AssetSummaryCard extends StatelessWidget {
  final AssetTotals totals;
  final VoidCallback? onEdit;
  final List<MarketHolding> holdings;
  final VoidCallback? onMarket;
  const AssetSummaryCard(this.totals,{super.key,required this.onEdit,this.holdings=const [],this.onMarket});

  @override Widget build(BuildContext context){
    final scheme=Theme.of(context).colorScheme;
    final known=holdings.map((item)=>item.mark?.value(item.quantity,CurrencyScope.of(context))).whereType<int>().toList();
    final combined=totals.assetCents+known.fold<int>(0,(sum,value)=>sum+value);
    final unavailable=holdings.length-known.length;
    Widget column(String label,int cents,{bool net=false})=>Expanded(child:Column(
      crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(label,style:TextStyle(fontSize:12,color:scheme.onSurfaceVariant)),
        const SizedBox(height:6),
        FittedBox(fit:BoxFit.scaleDown,alignment:Alignment.centerLeft,
          child:Text('${currencyMark(context)}${displayTotal(context,cents)}',key:ValueKey('asset-$label'),style:TextStyle(fontSize:19,
            fontWeight:net?FontWeight.w700:FontWeight.w500,
            color:net?(cents<0?scheme.error:scheme.primary):scheme.onSurface))),
      ]));
    return GlassPanel(
      child:InkWell(onTap:onEdit,child:Padding(padding:const EdgeInsets.all(16),child:Column(
        crossAxisAlignment:CrossAxisAlignment.start,children:[
          Row(children:[
            Icon(Icons.account_balance_wallet_outlined,size:20,color:scheme.primary),
            const SizedBox(width:8),
            const Expanded(child:Text('资产',style:TextStyle(fontSize:16,fontWeight:FontWeight.w700))),
            const Text('管理',style:TextStyle(fontSize:12)),
            Icon(Icons.chevron_right,size:20,color:scheme.onSurfaceVariant),
          ]),
          const SizedBox(height:18),
          Row(children:[
            column('净资产',combined-totals.liabilityCents,net:true),
            const SizedBox(width:8),
            column('资产',combined),
            const SizedBox(width:8),
            column('负债',totals.liabilityCents),
          ]),
          if(unavailable>0)Text('合计仅含已估值金额 · $unavailable 项持仓无可用估值',style:Theme.of(context).textTheme.bodySmall),
          if(onMarket!=null)TextButton.icon(onPressed:onMarket,icon:const Icon(Icons.stacked_line_chart),
            label:Text(holdings.isEmpty?'市场持仓':'市场持仓（${holdings.length}）')),
        ]))));
  }
}

class AssetTotalsDialog extends StatefulWidget {
  final AssetTotals totals;
  const AssetTotalsDialog(this.totals,{super.key});
  @override State<AssetTotalsDialog> createState()=>_AssetTotalsDialogState();
}

class _AssetTotalsDialogState extends State<AssetTotalsDialog>{
  late final assets=TextEditingController(text:money(widget.totals.assetCents));
  late final debts=TextEditingController(text:money(widget.totals.liabilityCents));
  String? assetError,debtError;
  @override void dispose(){assets.dispose();debts.dispose();super.dispose();}
  void save(){
    final a=AssetTotals.parseAmount(assets.text),d=AssetTotals.parseAmount(debts.text);
    if(a==null||d==null){setState((){
      assetError=a==null?'请输入非负金额（最多两位小数）':null;
      debtError=d==null?'请输入非负金额（最多两位小数）':null;
    });return;}
    Navigator.pop(context,AssetTotals(a,d));
  }
  @override Widget build(BuildContext context)=>AlertDialog(
    title:const Text('管理资产'),
    content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
      TextField(key:const ValueKey('asset-input'),controller:assets,keyboardType:const TextInputType.numberWithOptions(decimal:true),
        decoration:InputDecoration(labelText:'手动资产（不含下方市场持仓）',prefixText:currencyMark(context),errorText:assetError)),
      const SizedBox(height:12),
      TextField(key:const ValueKey('liability-input'),controller:debts,keyboardType:const TextInputType.numberWithOptions(decimal:true),
        decoration:InputDecoration(labelText:'负债总额',prefixText:currencyMark(context),errorText:debtError)),
      const SizedBox(height:10),
      const Text('净资产 = 手动资产 + 已估值持仓 − 负债。请只在一个位置填写同一笔资产。',style:TextStyle(fontSize:12)),
    ])),
    actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('取消')),
      FilledButton(onPressed:save,child:const Text('保存资产'))],
  );
}

class _MarketHoldingsDialog extends StatefulWidget {
  const _MarketHoldingsDialog(this.holdings,this.base,{required this.refresh,required this.configureEtf});
  final List<MarketHolding> holdings;
  final String base;
  final MarketRefresh refresh;
  final VoidCallback? configureEtf;

  @override
  State<_MarketHoldingsDialog> createState()=>_MarketHoldingsDialogState();
}

class _MarketHoldingsDialogState extends State<_MarketHoldingsDialog> {
  late final selected={for(final item in widget.holdings)item.symbol};
  late final controllers={for(final symbol in MarketSymbol.values)symbol:
    TextEditingController(text:widget.holdings.where((item)=>item.symbol==symbol).firstOrNull?.quantity??'')};
  late final marks={for(final item in widget.holdings)if(item.mark!=null)item.symbol:item.mark!};
  final waiting=<MarketSymbol>{};
  final errors=<MarketSymbol,String>{};
  final form=GlobalKey<FormState>();

  @override
  void dispose(){for(final controller in controllers.values){controller.dispose();}super.dispose();}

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
    Navigator.pop(context,[for(final symbol in MarketSymbol.values)if(selected.contains(symbol))
      MarketHolding(symbol,controllers[symbol]!.text.trim(),mark:marks[symbol])]);
  }

  String? validateQuantity(String? value){
    try{marketDecimal(value??'');return null;}catch(_){return '请输入正数量，最多 12 位小数';}
  }

  Widget position(MarketSymbol symbol){
    final mark=marks[symbol], quantity=controllers[symbol]!.text;
    final value=validateQuantity(quantity)!=null?null:mark?.value(quantity,widget.base);
    final source=switch(mark?.quote.source){
      MarketSource.coinMetrics=>'Coin Metrics · 分钟参考价',
      MarketSource.eodhd=>'EODHD · 美股延迟约 15–20 分钟',
      MarketSource.manual=>'手动录入 · USD 报价',
      MarketSource.preview=>'模拟报价 · 仅用于预览',
      null=>'',
    };
    final local=mark?.quote.asOf.toLocal();
    final quoteTime=local==null?'':(mark!.quote.source==MarketSource.manual?dateKey(local):local.toString().substring(0,16));
    final stale=mark?.staleAt(DateTime.now())??false;
    return Padding(padding:const EdgeInsets.only(top:12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      TextFormField(key:ValueKey('holding-quantity-${symbol.ticker}'),controller:controllers[symbol],
        keyboardType:const TextInputType.numberWithOptions(decimal:true),validator:validateQuantity,
        onChanged:(_)=>setState((){}),decoration:InputDecoration(labelText:'${symbol.ticker} 数量')),
      Text(value==null?'估值不可用':'估值 ${currencyPrefix(widget.base)}${money(value)}'),
      if(mark!=null)Text('$source · $quoteTime${stale?' · 已过期':''}',style:Theme.of(context).textTheme.bodySmall),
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
  Widget build(BuildContext context)=>AlertDialog(
    title:const Text('市场持仓'),
    content:SingleChildScrollView(child:SizedBox(width:360,child:Form(key:form,child:Column(
      mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
        const Text('选择持仓并输入数量。手动资产请扣除这里单独估值的持仓。'),
        Wrap(spacing:6,children:[for(final symbol in MarketSymbol.values)FilterChip(
          label:Text(symbol.title),selected:selected.contains(symbol),onSelected:waiting.contains(symbol)?null:
            (on)=>setState((){if(on){selected.add(symbol);}else{selected.remove(symbol);}}),
        )]),
        for(final symbol in MarketSymbol.values)if(selected.contains(symbol))position(symbol),
        if(widget.configureEtf!=null)TextButton(onPressed:widget.configureEtf,child:const Text('配置 ETF 报价（个人 EODHD）')),
      ],
    )))),
    actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('取消')),
      FilledButton(onPressed:waiting.isEmpty?save:null,child:const Text('保存持仓'))],
  );
}

class _ManualMarketPrice extends StatefulWidget {
  const _ManualMarketPrice();
  @override
  State<_ManualMarketPrice> createState()=>_ManualMarketPriceState();
}

class _EtfKeyDialog extends StatefulWidget {
  const _EtfKeyDialog();
  @override
  State<_EtfKeyDialog> createState()=>_EtfKeyDialogState();
}

class _EtfKeyDialogState extends State<_EtfKeyDialog> {
  final controller=TextEditingController();
  @override
  void dispose(){controller.dispose();super.dispose();}

  @override
  Widget build(BuildContext context)=>AlertDialog(title:const Text('个人 ETF 报价'),
    content:TextField(controller:controller,obscureText:true,autocorrect:false,enableSuggestions:false,
      decoration:const InputDecoration(labelText:'EODHD API 密钥',helperText:'选填，仅存此设备。留空保存会清除。')),
    actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('取消')),
      FilledButton(onPressed:()=>Navigator.pop(context,controller.text),child:const Text('保存密钥'))],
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
