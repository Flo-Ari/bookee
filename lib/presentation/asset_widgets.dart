part of 'ledger_app.dart';

class AssetSummaryCard extends StatelessWidget {
  final AssetTotals totals;
  final VoidCallback? onEdit;
  const AssetSummaryCard(this.totals,{super.key,required this.onEdit});

  @override Widget build(BuildContext context){
    final scheme=Theme.of(context).colorScheme;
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
            column('净资产',totals.netCents,net:true),
            const SizedBox(width:8),
            column('资产',totals.assetCents),
            const SizedBox(width:8),
            column('负债',totals.liabilityCents),
          ]),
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
        decoration:InputDecoration(labelText:'资产总额',prefixText:currencyMark(context),errorText:assetError)),
      const SizedBox(height:12),
      TextField(key:const ValueKey('liability-input'),controller:debts,keyboardType:const TextInputType.numberWithOptions(decimal:true),
        decoration:InputDecoration(labelText:'负债总额',prefixText:currencyMark(context),errorText:debtError)),
      const SizedBox(height:10),
      const Text('手动记录当前余额，独立于日常收支。净资产 = 资产 − 负债。',style:TextStyle(fontSize:12)),
    ])),
    actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('取消')),
      FilledButton(onPressed:save,child:const Text('保存资产'))],
  );
}
