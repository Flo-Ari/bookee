import test from 'node:test';
import assert from 'node:assert/strict';
import worker from './worker.js';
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
