// Apache-2.0 | auth token maps to a private backup namespace.
// GitHub release read token is a Worker secret, never delivered to the APK.
const MIME='application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
const LIMIT=20*1024*1024;
const JSON_HEADERS={'Content-Type':'application/json','Cache-Control':'no-store'};
const APK='application/vnd.android.package-archive';
const REPO_RE=/^[\w.-]+\/[\w.-]+$/;
const TAG_RE=/^v\d+\.\d+\.\d+(?:[-.][a-zA-Z0-9.-]+)?$/;
const response=(text,status)=>new Response(text,{status,headers:{'Cache-Control':'no-store'}});
const BACKUP_ID=/^(?:b-[0-9a-f]{32}|\d{4}-\d{2}-\d{2}T[0-9Z-]+[0-9a-f-]{36})$/;
const MUTATION_ID=/^[0-9a-f]{32}$/;
const BACKUP_HEADERS={'Content-Type':MIME,'Cache-Control':'no-store','Content-Disposition':'attachment; filename="ledger.xlsx"'};

const backupInfo=(id,object)=>({id,etag:object.httpEtag,modifiedAt:object.uploaded.toISOString(),size:object.size});
const json=(value,status=200)=>new Response(JSON.stringify(value),{status,headers:JSON_HEADERS});

async function backupList(bucket,prefix,url){
  const cursor=url.searchParams.get('cursor');
  const versions=prefix+'versions/';
  const page=await bucket.list({prefix:versions,limit:100,...(cursor?{cursor}:{})});
  const items=page.objects.flatMap(object=>{
    const id=object.key.slice(versions.length,-5);
    return object.key.endsWith('.xlsx')&&BACKUP_ID.test(id)?[backupInfo(id,object)]:[];
  });
  // Older clients wrote a timestamped version and a latest mirror. Only expose
  // latest as its own slot for installations that have no timestamped versions.
  if(!cursor){
    const history=await bucket.list({prefix:versions+'2',limit:1});
    if(history.objects.length===0){
      const legacy=await bucket.head(prefix+'latest.xlsx');
      if(legacy)items.push(backupInfo('latest',legacy));
    }
  }
  return json({items,cursor:page.truncated?page.cursor:null});
}

async function backupItem(req,bucket,prefix,id){
  if(id!=='latest'&&!BACKUP_ID.test(id))return response('Not found',404);
  const key=id==='latest'?prefix+'latest.xlsx':prefix+'versions/'+id+'.xlsx';
  if(req.method==='GET'){
    const object=await bucket.get(key);
    return object?new Response(object.body,{headers:{...BACKUP_HEADERS,ETag:object.httpEtag}}):response('No backup',404);
  }
  if(req.method!=='PUT')return response('Method not allowed',405);
  const etag=req.headers.get('If-Match');
  const create=req.headers.get('If-None-Match')==='*';
  if(create&&(etag||!id.startsWith('b-'))||!create&&!/^"[0-9a-f]{32}"$/i.test(etag??'')){
    return response('A backup revision is required',428);
  }
  const operation=req.headers.get('X-Backup-Operation');
  if(!MUTATION_ID.test(operation??''))return response('Missing operation ID',400);
  if(Number(req.headers.get('Content-Length')||0)>LIMIT)return response('Too large',413);
  const bytes=await req.arrayBuffer();
  if(bytes.byteLength>LIMIT)return response('Too large',413);
  const b=new Uint8Array(bytes);
  if(b.length<22||b[0]!==0x50||b[1]!==0x4b||b[2]!==3||b[3]!==4)return response('Expected XLSX',400);
  const previous=await bucket.head(key);
  if(previous?.customMetadata?.operation===operation)return json(backupInfo(id,previous),create?201:200);
  const object=await bucket.put(key,bytes,{
    onlyIf:new Headers(create?{'If-None-Match':'*'}:{'If-Match':etag}),
    httpMetadata:{contentType:MIME,cacheControl:'no-store'},
    customMetadata:{operation},
  });
  if(object)return json(backupInfo(id,object),create?201:200);
  const current=await bucket.head(key);
  if(current?.customMetadata?.operation===operation)return json(backupInfo(id,current),create?201:200);
  return response('Backup revision changed',412);
}

async function gh(env,path,accept='application/vnd.github+json'){
  if(!env.GITHUB_READ_TOKEN||!REPO_RE.test(env.GITHUB_REPO??''))throw new Error('release service unavailable');
  return fetch('https://api.github.com/repos/'+env.GITHUB_REPO+path,{
    headers:{Authorization:'Bearer '+env.GITHUB_READ_TOKEN,Accept:accept,'User-Agent':'Pocket-Ledger-update',
      'X-GitHub-Api-Version':'2022-11-28'},redirect:'manual'
  });
}
async function release(env, tag) {
  const r=await gh(env,tag?'/releases/tags/'+encodeURIComponent(tag):'/releases/latest');
  if(!r.ok)throw new Error('no published release');
  const v=await r.json();
  if(v.draft||!TAG_RE.test(v.tag_name))throw new Error('invalid release');
  return v;
}
async function asset(env,id){
  if(!Number.isSafeInteger(id)||id<=0)throw new Error('bad release asset ID');
  const r=await gh(env,'/releases/assets/'+id,'application/octet-stream');
  if(r.status===302||r.status===307){
    const dest=new URL(r.headers.get('Location')??'');
    if(dest.protocol!=='https:')throw new Error('unsafe release redirect');
    // GitHub hands out a signed download URL; never forward the GitHub bearer token.
    return fetch(dest,{redirect:'follow'});
  }
  return r;
}
async function manifest(env,rel) {
  const meta=rel.assets.find(a=>a.name==='android-update.json')??rel.assets.find(a=>a.name==='update.json');
  if(!meta||meta.size>32768)throw new Error('release lacks update manifest');
  const r=await asset(env,meta.id);
  if(!r.ok)throw new Error('manifest download failed');
  const m=await r.json();
  if(m.tag!==rel.tag_name||!Number.isSafeInteger(m.versionCode)||m.versionCode<=0||
    typeof m.asset!=='string'||!m.asset.endsWith('.apk')||
    !/^[a-f0-9]{64}$/.test(m.sha256??'')||(m.sha1!=null&&!/^[a-f0-9]{40}$/.test(m.sha1))||
    !Number.isSafeInteger(m.size)||m.size>200*1024*1024||m.size<=0)
      throw new Error('invalid update manifest');
  const apk=rel.assets.find(a=>a.name===m.asset&&a.size===m.size);
  if(!apk)throw new Error('missing APK asset');
  return {m,apk};
}

export default {
  async fetch(req,env){
    const url=new URL(req.url);
    const token=req.headers.get('Authorization')?.match(/^Bearer (.+)$/)?.[1];
    let users;
    try{users=JSON.parse(env.BACKUP_TOKENS);}catch{return response('Not configured',503);}
    const user=token&&Object.hasOwn(users,token)?users[token]:null;
    if(typeof user!=='string'||!/^[a-zA-Z0-9_-]{1,64}$/.test(user))return response('Unauthorized',401);
    const prefix='private/'+user+'/';
    if(url.pathname==='/update'){
      if(req.method!=='GET')return response('Method not allowed',405);
      try{
        const {m}=await manifest(env,await release(env));
        return new Response(JSON.stringify(m),{headers:JSON_HEADERS});
      }catch{return response('No signed release available',404);}
    }
    if(url.pathname==='/update/apk'){
      if(req.method!=='GET')return response('Method not allowed',405);
      const tag=url.searchParams.get('tag');
      if(!tag||!TAG_RE.test(tag))return response('Invalid tag',400);
      try{
        const {m,apk}=await manifest(env,await release(env,tag));
        if(m.asset!==url.searchParams.get('asset'))return response('Asset mismatch',400);
        const r=await asset(env,apk.id);
        if(!r.ok)return response('APK unavailable',502);
        return new Response(r.body,{headers:{'Content-Type':APK,'Content-Length':String(m.size),'Cache-Control':'no-store'}});
      }catch{return response('APK unavailable',404);}
    }
    if(url.pathname==='/backups'||url.pathname.startsWith('/backups/')){
      try{
        if(url.pathname==='/backups')return req.method==='GET'?await backupList(env.BACKUPS,prefix,url):response('Method not allowed',405);
        return await backupItem(req,env.BACKUPS,prefix,url.pathname.slice('/backups/'.length));
      }catch{return response('Backup service unavailable',503);}
    }
    if(url.pathname!=='/backup')return response('Not found',404);
    if(req.method==='GET'){
      const data=await env.BACKUPS.get(prefix+'latest.xlsx');
      if(!data)return response('No backup',404);
      return new Response(data.body,{headers:{'Content-Type':MIME,'Cache-Control':'no-store','Content-Disposition':'attachment; filename="ledger.xlsx"'}});
    }
    if(req.method==='PUT'){
      if(Number(req.headers.get('Content-Length')||0)>LIMIT)return response('Too large',413);
      const bytes=await req.arrayBuffer();
      if(bytes.byteLength>LIMIT)return response('Too large',413);
      const b=new Uint8Array(bytes);
      if(b.length<4||b[0]!==0x50||b[1]!==0x4b)return response('Expected XLSX',400);
      const version=new Date().toISOString().replace(/[:.]/g,'-')+'-'+crypto.randomUUID();
      const opts={httpMetadata:{contentType:MIME,cacheControl:'no-store'}};
      await env.BACKUPS.put(prefix+'versions/'+version+'.xlsx',bytes,opts);
      await env.BACKUPS.put(prefix+'latest.xlsx',bytes,opts);
      return new Response(JSON.stringify({saved:true,version}),{status:201,headers:JSON_HEADERS});
    }
    return response('Method not allowed',405);
  }
};
