class UpdateManifest {
  final String tag, version, asset, sha1, sha256, notes;
  final int versionCode, size;
  const UpdateManifest({required this.tag,required this.version,required this.versionCode,required this.asset,
    this.sha1='',required this.sha256,required this.size,required this.notes});
  factory UpdateManifest.fromJson(Map<String,dynamic> j,{bool ios=false}){
    String str(String k){final v=j[k];if(v is! String)throw FormatException('更新清单字段错误: $k');return v;}
    int num(String k){final v=j[k];if(v is! int||v<=0)throw FormatException('更新清单字段错误: $k');return v;}
    final code=num('versionCode'),size=num('size');
    final sha1=j['sha1'] is String?j['sha1'] as String:'',sha256=str('sha256'),asset=str('asset'),tag=str('tag');
    if((sha1.isNotEmpty&&!RegExp(r'^[0-9a-f]{40}$').hasMatch(sha1))||!RegExp(r'^[0-9a-f]{64}$').hasMatch(sha256)||
      !RegExp(ios?r'^[a-zA-Z0-9_.-]+\.ipa$':r'^[a-zA-Z0-9_.-]+\.apk$').hasMatch(asset)||size>200*1024*1024||
      !RegExp(r'^v[0-9]+\.[0-9]+\.[0-9]+(?:[-.][a-zA-Z0-9.-]+)?$').hasMatch(tag)){
      throw const FormatException('更新清单不符合安全规范');
    }
    return UpdateManifest(tag:tag,version:str('version'),versionCode:code,asset:asset,sha1:sha1,sha256:sha256,size:size,notes:j['notes'] is String?j['notes']:'');
  }
  Map<String,dynamic> toJson()=>{'tag':tag,'version':version,'versionCode':versionCode,'asset':asset,'sha256':sha256,'size':size,'notes':notes,if(sha1.isNotEmpty)'sha1':sha1};
  bool newerThan(int installedCode)=>versionCode>installedCode;
}
