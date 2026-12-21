/// Original bookkeeping presets. A template seeds classifications only.
class BookTemplate {
  final String id,name,description;
  final List<String> expenses,incomes;
  const BookTemplate(this.id,this.name,this.description,this.expenses,this.incomes);
  static const presets=[
    BookTemplate('business','生意账本','经营成本、销售与进货',['进货','房租','物流','营销','人工','水电','其他'],['销售收入','退款收入','其他']),
    BookTemplate('reimburse','报销账本','差旅垫付及报销到账',['交通','住宿','餐饮','办公','通讯','其他'],['报销到账','退款','其他']),
    BookTemplate('company','公司账本','采购与日常运营',['采购','办公','工资','房租','差旅','税费','其他'],['营业收入','投资收入','退款','其他']),
    BookTemplate('team','团队账本','活动、班费与共同经费',['场地','活动','物资','餐饮','交通','其他'],['成员缴费','赞助','其他']),
    BookTemplate('retail','微商账本','订单、代购和物流',['货款','快递','包装','推广','退款','其他'],['订单收入','佣金','其他']),
    BookTemplate('custom','自定义账本','自行命名和配置分类',[],[]),
  ];
  Map<String,List<String>> categories(Map<String,List<String>> fallback)=>id=='custom'
    ?fallback.map((k,v)=>MapEntry(k,List<String>.of(v)))
    :{'expense':List<String>.of(expenses),'income':List<String>.of(incomes)};
}
