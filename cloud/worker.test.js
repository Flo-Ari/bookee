import test from 'node:test';
import assert from 'node:assert/strict';
import worker from './worker.js';
import {createHash} from 'node:crypto';

test('archive creates once, updates the selected revision atomically and leaves legacy copies restorable',async()=>{
  const objects=new Map();
  let failed=false;
  const put=async(key,body,options={})=>{
    const current=objects.get(key),condition=options.onlyIf;
    if(condition?.get('If-None-Match')==='*'&&current)return null;
    if(condition?.has('If-Match')&&condition.get('If-Match')!==current?.httpEtag)return null;
    if(failed)throw new Error('fixture write failed');
    const bytes=Uint8Array.from(new Uint8Array(body));
    const object={key,uploaded:new Date(),size:bytes.length,body:bytes,
      httpEtag:'"'+createHash('md5').update(bytes).digest('hex')+'"',customMetadata:options.customMetadata};
    objects.set(key,object);
    return object;
  };
  const bucket={put,get:async key=>objects.get(key),head:async key=>objects.get(key),
    list:async({prefix,limit})=>({truncated:false,objects:[...objects.values()]
      .filter(item=>item.key.startsWith(prefix)).sort((a,b)=>a.key.localeCompare(b.key)).slice(0,limit)})};
  const env={BACKUPS:bucket,BACKUP_TOKENS:JSON.stringify({tokenA:'alice',tokenB:'bob'})};
  const request=(path,{method='GET',token='tokenA',headers={},body}={})=>worker.fetch(new Request('https://fixture.example'+path,{
    method,headers:{Authorization:'Bearer '+token,...headers},body,
  }),env);
  const payload=id=>Uint8Array.of(0x50,0x4b,3,4,...Array(18).fill(id));
  const read=async path=>Array.from(new Uint8Array(await (await request(path)).arrayBuffer()));

  await put('private/alice/latest.xlsx',payload(1));
  assert.deepEqual((await (await request('/backups')).json()).items.map(item=>item.id),['latest']);
  const legacyVersion='2026-12-21T11-23-45-123Z-12345678-1234-1234-1234-123456789012';
  await put('private/alice/versions/'+legacyVersion+'.xlsx',payload(1));
  assert.deepEqual((await (await request('/backups')).json()).items.map(item=>item.id),[legacyVersion]);

  const id='b-'+'a'.repeat(32),path='/backups/'+id;
  const create={method:'PUT',headers:{'If-None-Match':'*','X-Backup-Operation':'a'.repeat(32)},body:payload(2)};
  const created=await request(path,create);
  assert.equal(created.status,201);
  const original=await created.json();
  assert.equal((await request(path,create)).status,201);
  assert.equal((await request(path,{token:'tokenB'})).status,404);
  const update=(tag,operation,body)=>request(path,{method:'PUT',headers:{'If-Match':tag,'X-Backup-Operation':operation.repeat(32)},body});
  assert.equal((await update(original.etag,'b',Uint8Array.of(0x50,0x4b))).status,400);
  failed=true;
  assert.equal((await update(original.etag,'b',payload(3))).status,503);
  assert.deepEqual(await read(path),[...payload(2)]);
  failed=false;
  const pair=await Promise.all([update(original.etag,'b',payload(3)),update(original.etag,'c',payload(4))]);
  assert.deepEqual(pair.map(res=>res.status).sort(),[200,412]);
  const won=pair[0].status===200?['b',3]:['c',4];
  assert.equal((await update(original.etag,won[0],payload(won[1]))).status,200);
  assert.deepEqual(await read(path),[...payload(won[1])]);
  const items=(await (await request('/backups')).json()).items;
  assert.deepEqual(items.map(item=>item.id).sort(),[legacyVersion,id].sort());
  assert.deepEqual(await read('/backups/'+legacyVersion),[...payload(1)]);
  assert.deepEqual(await read('/backup'),[...payload(1)]);
});
test('private token, backup, restore, independent user',async()=>{
  const objects=new Map();
  const env={BACKUP_TOKENS:JSON.stringify({tokenA:'alice',tokenB:'bob'}),
    BACKUPS:{put:async(k,v)=>objects.set(k,v),get:async(k)=>objects.has(k)?{body:objects.get(k)}:null}};
  const req=(method,token,body)=>new Request('https://test.example/backup',{method,headers:token?{Authorization:'Bearer '+token}:{},body});
  assert.equal((await worker.fetch(req('GET'),env)).status,401);
  const bytes=new Uint8Array([0x50,0x4b,3,4,1]);
  assert.equal((await worker.fetch(req('PUT','tokenA',bytes),env)).status,201);
  assert.equal(objects.size,2);
  assert.equal((await worker.fetch(req('GET','tokenB'),env)).status,404);
  const res=await worker.fetch(req('GET','tokenA'),env);
  assert.equal(res.status,200);
  assert.deepEqual(new Uint8Array(await res.arrayBuffer()),bytes);
  assert.equal((await worker.fetch(req('PUT','tokenA',new Uint8Array([1,2])),env)).status,400);
});

test('private release proxy validates manifest, strips token on redirect',async(t)=>{
  const env={BACKUP_TOKENS:JSON.stringify({tokenA:'alice'}),GITHUB_REPO:'Flo-Ari/bookee',GITHUB_READ_TOKEN:'secret'};
  const apk=new Uint8Array([1,2,3]);
  const manifest={tag:'v0.1.1',version:'0.1.1',versionCode:2,asset:'pocket-ledger.apk',size:3,sha1:'a'.repeat(40),sha256:'b'.repeat(64)};
  const rel={tag_name:'v0.1.1',draft:false,assets:[{id:10,name:'android-update.json',size:100},{id:11,name:'pocket-ledger.apk',size:3}]};
  t.mock.method(globalThis,'fetch',async(url,opts)=>{
    if(String(url).includes('release-download.example')){
      assert.equal(opts.headers?.Authorization,undefined);
      return new Response(apk);
    }
    assert.equal(opts.headers.Authorization,'Bearer secret');
    if(String(url).endsWith('/releases/latest')||String(url).includes('/releases/tags/'))return Response.json(rel);
    if(String(url).endsWith('/assets/10'))return Response.json(manifest);
    if(String(url).endsWith('/assets/11'))return new Response(null,{status:302,headers:{Location:'https://release-download.example/file'}});
    return new Response('Nope',{status:404});
  });
  const make=(path,token='tokenA')=>new Request('https://test.example'+path,{headers:{Authorization:'Bearer '+token}});
  assert.equal((await worker.fetch(make('/update','bad'),env)).status,401);
  const meta=await worker.fetch(make('/update'),env);
  assert.equal(meta.status,200);assert.deepEqual(await meta.json(),manifest);
  const res=await worker.fetch(make('/update/apk?tag=v0.1.1&asset=pocket-ledger.apk'),env);
  assert.equal(res.status,200);assert.deepEqual(new Uint8Array(await res.arrayBuffer()),apk);
  assert.equal((await worker.fetch(make('/update/apk?tag=v0.1.1&asset=other.apk'),env)).status,400);
});
