// WebXTID.js — injected into NeoFreeBird's authenticated offscreen x.com webview.
//
// Purpose: get a valid `x-client-transaction-id` for the CreateTweet rewrite (X
// rate-limits requests without one) by reusing the web client's OWN generator, so
// there are no reimplemented algorithm constants to go stale.
//
// The only hardcoded strings here are structural anchors used to LOCATE the client's
// code (the webpack global name and the transaction module's stable feature-flag +
// header strings) — not algorithm secrets.
//
// Exposes on window:
//   __bhtTransactionId(path, method) -> calls the client's own transaction-id
//       generator. `path` is the client-internal form: /graphql/<queryId>/<Operation>.
(function(){
 if(window.__bhtTransactionId)return;

 function withTimeout(p,ms){return Promise.race([p,new Promise(function(_,rej){setTimeout(function(){rej(new Error("timeout"));},ms);})]);}

 // Acquire webpack's require via the chunk-array push trick. The chunk array may not
 // exist yet when we run (bundles still loading), so we pre-create it: webpack's
 // bootstrap does `self[name]=self[name]||[]` then forEach()s existing entries, so our
 // pushed entry is processed (and our callback invoked) once the runtime installs.
 async function getWreq(){
  if(window.__bhtWreq)return window.__bhtWreq;
  var name="webpackChunk_twitter_responsive_web";
  window[name]=window[name]||[];
  var arr=window[name];
  var req=await new Promise(function(resolve,reject){
   var done=false;
   var finish=function(r){ if(!done){ done=true; resolve(r); } };
   try{ arr.push([["__bht_"+Date.now()],{},finish]); }
   catch(e){ reject(e); return; }
   setTimeout(function(){ if(!done){ done=true; reject(new Error("webpack not ready (timeout)")); } },15000);
  });
  window.__bhtWreq=req;
  return req;
 }

 // Find and call the client's transaction-id generator. The transaction module is
 // located by a stable source signature (not its per-build numeric id). Rather than
 // guess which minified export is the generator, we call EVERY function export with
 // (host, path, method) and keep whichever returns a valid token. The winning function
 // is cached on window.__bhtGen for subsequent calls.
 async function realGen(host,path,method){
  if(window.__bhtGen){ return await window.__bhtGen(host,path,method); }
  var req=await getWreq();
  if(!req||!req.m)throw new Error("no req.m");
  var keys=Object.keys(req.m);
  var cands=[];
  for(var i=0;i<keys.length;i++){
   var src;
   try{src=req.m[keys[i]].toString();}catch(e){continue;}
   if(src.indexOf("x-client-transaction-id")!==-1&&src.indexOf("rweb_client_transaction_id_enabled")!==-1){cands.push(keys[i]);}
  }
  if(cands.length===0)throw new Error("txn module not found ("+keys.length+" mods)");
  var lastErr=null;
  for(var c=0;c<cands.length;c++){
   var exp;
   try{exp=req(cands[c]);}catch(e){continue;}
   for(var k in exp){
    var f;
    try{f=exp[k];}catch(e){continue;}
    if(typeof f!=="function")continue;
    try{
     var out=await f(host,path,method);
     if(typeof out==="string"&&out.length>10){
      var dec="";try{dec=atob(out);}catch(e){}
      if(dec.slice(0,2)!=="e:"){ window.__bhtGen=f; return out; }
      lastErr="client:"+dec.slice(0,80);
     }
    }catch(e){}
   }
  }
  throw new Error(lastErr||("generator export not found (cands="+cands.length+")"));
 }

 // X's current web client is an ES-module build (Vite) and has no webpack container any
 // more. The generator lives in a module whose minified names change on every deploy, so
 // it is located by structure: a script that mentions the transaction header + its flag
 // and builds the id from `<url>.hostname, <url>.pathname, <method>.toUpperCase()`.
 function isToken(t){
  if(typeof t!=="string"||t.length<=10)return false;
  var d="";try{d=atob(t);}catch(e){}
  return d.slice(0,2)!=="e:";
 }
 function scriptUrls(){
  var seen={},out=[];
  function add(u){ if(u&&/\.js(\?|$)/.test(u)&&!seen[u]){seen[u]=1;out.push(u);} }
  var i;
  try{ var s=document.scripts; for(i=0;i<s.length;i++)add(s[i].src); }catch(e){}
  try{ var l=document.querySelectorAll('link[rel="modulepreload"],link[rel="preload"][as="script"]'); for(i=0;i<l.length;i++)add(l[i].href); }catch(e){}
  try{ var r=performance.getEntriesByType("resource"); for(i=0;i<r.length;i++)add(r[i].name); }catch(e){}
  return out;
 }
 function looksLikeGenerator(src){
  return src.indexOf("x-client-transaction-id")!==-1 &&
         src.indexOf("rweb_client_transaction_id_enabled")!==-1 &&
         /\w+\.hostname,\w+\.pathname,\w+\.toUpperCase\(\)/.test(src);
 }
 async function findModuleUrl(){
  if(window.__bhtModUrl)return window.__bhtModUrl;
  if(window.__bhtModUrlPromise)return await window.__bhtModUrlPromise;
  window.__bhtModUrlPromise=(async function(){
   var urls=scriptUrls(),next=0,found=null;
   async function worker(){
    while(!found){
     var k=next++; if(k>=urls.length)return;
     try{
      var res=await fetch(urls[k],{credentials:"omit"});
      var text=await res.text();
      if(looksLikeGenerator(text)){found=urls[k];return;}
     }catch(e){}
    }
   }
   await Promise.all([worker(),worker(),worker(),worker(),worker(),worker()]);
   if(!found)throw new Error("generator module not found ("+urls.length+" scripts)");
   window.__bhtModUrl=found;
   return found;
  })();
  try{ return await window.__bhtModUrlPromise; }
  catch(e){ window.__bhtModUrlPromise=null; throw e; }
 }
 async function moduleGen(path,method){
  if(window.__bhtModGen)return await window.__bhtModGen(path,method);
  var url=await findModuleUrl();
  var mod=await import(url);
  var fns=[];
  for(var k in mod){
   var f;try{f=mod[k];}catch(e){continue;}
   if(typeof f!=="function")continue;
   var s="";try{s=Function.prototype.toString.call(f);}catch(e){continue;}
   if(s.length<600&&s.indexOf(".hostname")!==-1&&s.indexOf(".pathname")!==-1&&s.indexOf("toUpperCase")!==-1)fns.push(f);
  }
  if(!fns.length)throw new Error("no generator export ("+Object.keys(mod).length+" exports)");
  var yes=function(){return true;};
  var shapes=[
   function(f,p,m){return f(new URL("https://api.x.com"+p),m,yes);},
   function(f,p,m){return f(new URL("https://x.com"+p),m,yes);},
   function(f,p,m){return f("x.com",p,m);}
  ];
  var last=null;
  for(var a=0;a<fns.length;a++){
   for(var b=0;b<shapes.length;b++){
    try{
     var out=await shapes[b](fns[a],path,method);
     if(isToken(out)){
      var fn=fns[a],shape=shapes[b];
      window.__bhtModGen=function(p,m){return shape(fn,p,m);};
      return out;
     }
    }catch(e){last=String((e&&e.message)||e).slice(0,80);}
   }
  }
  throw new Error(last||"generator returned no token");
 }
 // Start looking right away so the first post doesn't wait for the search.
 setTimeout(function(){ if(!window["webpackChunk_twitter_responsive_web"])findModuleUrl().catch(function(){}); },0);

 window.__bhtTransactionId=async function(path,method){
  var errors=[];
  var attempts=[];
  if(window["webpackChunk_twitter_responsive_web"])attempts.push(function(){return realGen("https://x.com",path,method);});
  attempts.push(function(){return withTimeout(moduleGen(path,method),20000);});
  // The generator sometimes answers with an error token right after the page started
  // (its keys are not loaded yet); a short pause and another try usually fixes that.
  for(var round=0;round<3;round++){
   for(var i=0;i<attempts.length;i++){
    try{
     var t=await attempts[i]();
     if(isToken(t))return t;
     errors.push("bad token");
    }catch(e){
     errors.push(((e&&e.message)?e.message:String(e))||"unknown");
    }
   }
   window.__bhtModGen=null;
   await new Promise(function(r){setTimeout(r,1500);});
  }
  return ("ERR:"+errors.slice(0,3).join(" | ")).slice(0,160);
 };
})();
