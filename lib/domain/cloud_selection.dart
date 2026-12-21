import 'dart:convert';

enum BackupProvider {
  cloudflare('Cloudflare'), googleDrive('Google Drive'), oneDrive('OneDrive');
  final String label;
  const BackupProvider(this.label);
  bool get isDrive=>this!=cloudflare;
}

class CloudSelection {
  static const key='cloud_providers_v1';
  final Set<BackupProvider> enabled;
  CloudSelection(Iterable<BackupProvider> providers):enabled=Set.unmodifiable(providers);
  factory CloudSelection.read(String? raw,{String? legacy,bool configured=false}){
    if(raw!=null){
      try{
        final data=jsonDecode(raw);
        if(data is List)return CloudSelection(BackupProvider.values.where((p)=>data.contains(p.name)));
      }on FormatException{/* recover legacy selection */}
    }
    return CloudSelection(BackupProvider.values.where((p)=>p.label==legacy||(p==BackupProvider.cloudflare&&configured)));
  }
  CloudSelection toggle(BackupProvider p,bool enabled)=>CloudSelection([
    ...this.enabled.where((v)=>v!=p),if(enabled)p
  ]);
  String encode()=>jsonEncode(BackupProvider.values.where(enabled.contains).map((p)=>p.name).toList());
}
