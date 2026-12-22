part of 'ledger_app.dart';

class AssetSummaryCard extends StatelessWidget {
  final AssetTotals totals;
  final void Function(MarketSymbol?)? onEdit;
  final List<MarketHolding> holdings;
  const AssetSummaryCard(this.totals,{super.key,required this.onEdit,this.holdings=const []});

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
      child:Padding(padding:const EdgeInsets.all(16),child:Column(
        crossAxisAlignment:CrossAxisAlignment.start,children:[
          Row(children:[
            Icon(Icons.account_balance_wallet_outlined,size:20,color:scheme.primary),
            const SizedBox(width:8),
            const Expanded(child:Text('资产',style:TextStyle(fontSize:16,fontWeight:FontWeight.w700))),
            TextButton.icon(key:const ValueKey('open-asset-entry'),onPressed:onEdit==null?null:()=>onEdit!(null),
              icon:const Icon(Icons.add),label:const Text('记资产')),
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
          for(final holding in holdings)ListTile(contentPadding:EdgeInsets.zero,dense:true,
            leading:Icon(_AssetProject.forSymbol(holding.symbol).icon),title:Text(holding.symbol.title),
            subtitle:Text('数量 ${holding.quantity}'),trailing:const Icon(Icons.chevron_right),
            onTap:onEdit==null?null:()=>onEdit!(holding.symbol)),
        ])));
  }
}

enum _AssetProject {
  total("手动资产总额",Icons.account_balance_wallet_outlined),
  debt("负债总额",Icons.credit_card_outlined),
  cash("现金",Icons.payments_outlined),
  bank("银行存款",Icons.account_balance_outlined),
  wallet("电子钱包",Icons.phone_android),
  property("房产",Icons.home_outlined),
  investment("其他投资",Icons.savings_outlined),
  other("自定义 / 其他",Icons.category_outlined),
  btc("BTC",Icons.currency_bitcoin,MarketSymbol.btc),
  spy("SPY",Icons.show_chart,MarketSymbol.spy),
  qqq("QQQ",Icons.stacked_line_chart,MarketSymbol.qqq);

  const _AssetProject(this.name,this.icon,[this.symbol]);
  final String name;
  final IconData icon;
  final MarketSymbol? symbol;
  String get label=>symbol?.title??name;
  bool get adjustsTotal=>symbol==null&&this!=total&&this!=debt;
  static _AssetProject forSymbol(MarketSymbol symbol)=>values.firstWhere((project)=>project.symbol==symbol);
}

typedef _AssetChange=({AssetTotals? totals,List<MarketHolding>? holdings});

class _AssetEntryDialog extends StatefulWidget {
  const _AssetEntryDialog(this.totals,this.holdings,this.base,{this.initial,required this.refresh,required this.configureEtf});
  final AssetTotals totals;
  final List<MarketHolding> holdings;
  final String base;
  final MarketSymbol? initial;
  final MarketRefresh refresh;
  final VoidCallback? configureEtf;

  @override
  State<_AssetEntryDialog> createState()=>_AssetEntryDialogState();
}

class _AssetEntryDialogState extends State<_AssetEntryDialog> {
  late _AssetProject? project=widget.initial==null?null:_AssetProject.forSymbol(widget.initial!);
  late final controllers={for(final symbol in MarketSymbol.values)symbol:
    TextEditingController(text:widget.holdings.where((item)=>item.symbol==symbol).firstOrNull?.quantity??"")};
  late final marks={for(final item in widget.holdings)if(item.mark!=null)item.symbol:item.mark!};
  final waiting=<MarketSymbol>{};
  final errors=<MarketSymbol,String>{};
  final form=GlobalKey<FormState>();
  final balance=TextEditingController();
  bool increase=true;

  @override
  void dispose(){for(final controller in controllers.values){controller.dispose();}balance.dispose();super.dispose();}

  Future<void> chooseProject() async {
    FocusScope.of(context).unfocus();
    final pick=await showGlassDialog<_AssetProject>(context:context,builder:(dialog)=>SimpleDialog(
      title:const Text("选择资产项目"),children:[
        for(final item in _AssetProject.values)SimpleDialogOption(key:ValueKey("asset-project-${item.name}"),
          onPressed:()=>Navigator.pop(dialog,item),child:Row(children:[
            Icon(item.icon),const SizedBox(width:12),Expanded(child:Text(item.label)),
          ])),
      ],
    ));
    if(!mounted||pick==null||pick==project)return;
    setState((){
      project=pick;increase=true;
      balance.text=switch(pick){
        _AssetProject.total=>money(widget.totals.assetCents),
        _AssetProject.debt=>money(widget.totals.liabilityCents),
        _=>"",
      };
    });
  }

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
    final item=project!;
    final symbol=item.symbol;
    if(symbol!=null){
      final holding=MarketHolding(symbol,controllers[symbol]!.text.trim(),mark:marks[symbol]);
      Navigator.pop<_AssetChange>(context,(totals:null,holdings:[
        ...widget.holdings.where((existing)=>existing.symbol!=symbol),holding,
      ]));
      return;
    }
    final amount=manualTotal!;
    final totals=widget.totals;
    Navigator.pop<_AssetChange>(context,(holdings:null,totals:item==_AssetProject.debt
      ?AssetTotals(totals.assetCents,amount):AssetTotals(amount,totals.liabilityCents)));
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

  int? get manualTotal {
    final amount=AssetTotals.parseAmount(balance.text);
    if(amount==null)return null;
    return project!.adjustsTotal?widget.totals.assetCents+(increase?amount:-amount):amount;
  }

  Widget manual(_AssetProject item){
    final total=manualTotal;
    final mark=currencyPrefix(widget.base);
    return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      if(item.adjustsTotal)...[
        const Text('这笔金额计入手动资产总额。账本保存合计。'),
        SegmentedButton<bool>(segments:const [ButtonSegment(value:true,label:Text('增加')),
          ButtonSegment(value:false,label:Text('减少'))],selected:{increase},
          onSelectionChanged:(value)=>setState(()=>increase=value.single)),
        const SizedBox(height:8),
      ],
      TextFormField(key:ValueKey(item==_AssetProject.debt?'liability-input':'asset-input'),controller:balance,
        keyboardType:const TextInputType.numberWithOptions(decimal:true),onChanged:(_)=>setState((){}),
        decoration:InputDecoration(labelText:item.adjustsTotal?'调整金额':item.label,prefixText:mark),
        validator:(_){
          final proposed=manualTotal;
          return proposed==null||!AssetTotals.valid(proposed)?'请输入有效金额，确保总额非负':null;
        }),
      if(item.adjustsTotal&&total!=null&&AssetTotals.valid(total))Text('保存后手动资产 $mark${money(total)}'),
      if(item!=_AssetProject.debt)const Text('市场持仓已单独估值，请勿重复计入手动资产。'),
    ]);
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
  Widget build(BuildContext context){
    final item=project,symbol=project?.symbol;
    return AlertDialog(
      title:const Text('记资产'),
      content:SingleChildScrollView(child:SizedBox(width:360,child:Form(key:form,child:Column(
        mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
          OutlinedButton.icon(key:const ValueKey('choose-asset-project'),onPressed:waiting.isEmpty?chooseProject:null,
            icon:Icon(item?.icon??Icons.category_outlined),label:Text(item?.label??'选择资产项目')),
          if(symbol!=null)...[
            position(symbol),
            if(symbol!=MarketSymbol.btc)const Text('ETF 自动报价通常延迟约 15–20 分钟，可配置个人 EODHD 密钥或免密钥录入参考价。'),
            if(symbol!=MarketSymbol.btc&&widget.configureEtf!=null)
              TextButton(onPressed:widget.configureEtf,child:const Text('配置 ETF 报价（个人 EODHD）')),
          ]else if(item!=null)...[const SizedBox(height:12),manual(item)],
        ],
      )))),
      actions:[
        if(symbol!=null&&widget.holdings.any((holding)=>holding.symbol==symbol))
          TextButton(onPressed:waiting.isEmpty?()=>remove(symbol):null,child:const Text('删除持仓')),
        TextButton(onPressed:()=>Navigator.pop(context),child:const Text('取消')),
        FilledButton(onPressed:item!=null&&waiting.isEmpty?save:null,child:const Text('保存资产')),
      ],
    );
  }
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
