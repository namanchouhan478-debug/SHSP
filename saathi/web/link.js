'use strict';
// ---------------------------------------------------------------- SHSP: settings, work left, notices, answers and "learn this face" come from the school's software.
// Faces never go there: SHSP is only told which teachers are learnt.
const SHU='https://ujnzzusksdaecruoazvc.supabase.co/rest/v1/rpc/saathi_device';
let TL=[],QA=[],LK={ok:false,msg:'',qv:'',at:-1e9,wait:0,busy:false,job:false},bootAt=Date.now(),lastErr='',greeted=0;
async function shsp(action,data){const r=await fetch(SHU,{method:'POST',signal:AbortSignal.timeout(12000),headers:{'Content-Type':'application/json',apikey:AIP},body:JSON.stringify({p_key:C.shcode,p_action:action,p_data:data||{}})});const j=await r.json().catch(()=>null);
 if(!r.ok||!j||!j.ok)throw Object.assign(Error((j&&j.message)||'HTTP '+r.status),{code:j&&j.code});return j}
const info=()=>({fw:H.ver||'',up:Math.round((Date.now()-bootAt)/60000),uno:!!H.uno,lcd:!!H.lcd,cam:running&&!window.camLost(),mute:!!C.mute,vol:+C.vol,dm:Math.round(avg(S.dm)),ms:Math.round(avg(S.ms)),faces:facesAll(),other:P.filter(p=>!p.tid).length,hi:greeted,ai:day.d===today()?day.ai||0:0,aion:C.aicode.length>=8,mic:earBad||'ok',ear:{on:!!EAR,...EST},one:!!C.one,hv:(C.voice==='alpha'&&now()>alphaBad?'Alpha, ':'')+(C.voice!=='google'&&H.mouth||(hiVoice()||{}).name||''),err:lastErr.slice(0,160),upd:(H.up||'').slice(0,120),health:healthNow().map(x=>x[2]).slice(0,6),sync:syOk?Math.round((Date.now()-syOk)/60000):-1,gf:P.reduce((a,p)=>a+(p.g?p.d.length-p.g:0),0),rl:rlBad(),fix:GD.fix,les:LES.filter(x=>x.ty==='q'&&x.n>1).length,wds:LES.filter(x=>x.ty==='w'&&x.n>1).length});
const sameName=(a,b)=>ST(low(a))===ST(low(b)),teacherOf=n=>TL.find(t=>sameName(t.n,n))||(TL.filter(t=>low(t.n).split(' ')[0]===low(n)).length===1?TL.find(t=>low(t.n).split(' ')[0]===low(n)):null);
function applySet(j){if(!j.set||String(j.sv)===String(C.sv)&&C.open===(j.set.open===true))return;C.sv=j.sv;const o=JSON.stringify(C);for(const k of['again','dop','far','sun','wake','vol','mute','kaam','mot','late','hat','puch','saath','soch','seekh','recep','parent','boss','msgs','fees'])if(k in j.set)C[k]=j.set[k];C.open=j.set.open===true;if(C.mute)hush();vol();mute();fillSet();save();if(JSON.stringify(C)!==o)lcd('Settings changed','from SHSP',3000)}
function applyHello(j){TL=j.teachers||[];if(j.facts){FX=j.facts;FXAT=Date.now()}QA=(j.qa||[]).map(x=>({...x,w:x.q.map(words)}));LK.qv=j.qv;LK.at=now();let ch=false;
 for(const p of P){const t=p.tid?TL.find(t=>t.id===p.tid):teacherOf(p.n);if(t&&!p.tid){p.tid=t.id;ch=true}if(t&&t.k!=null&&p.k!==t.k){p.k=t.k;ch=true}}if(ch){save();ppl()}
 $('nl').innerHTML=TL.map(t=>`<option value="${esc(t.n)}"></option>`).join('')||$('nl').innerHTML}
async function tick(){if(LK.busy||!C.shcode||!running||now()<LK.wait)return;LK.busy=true;try{let j;const need=now()-LK.at>300000;const lg=LOGQ.slice(0,10);j=await shsp(need?'hello':'ping',{sv:C.sv||0,info:info(),log:lg});LOGQ.splice(0,lg.length);if(need)applyHello(j);else if(j.qv!==LK.qv)LK.at=-1e9;LK.ok=true;LK.msg='Connected to SHSP'+(TL.length?', '+TL.length+' teachers':'');applySet(j);if(j.jobs&&j.jobs.length&&!LK.job)jobs(j.jobs)}
 catch(e){LK.ok=false;const m=e.message||'';LK.msg=/code not valid/i.test(m)?'The machine code is not correct.':/turned off/i.test(m)?'Saathi is turned off in SHSP.':/find the function|schema cache/i.test(m)?'The Saathi part is not live in SHSP yet.':'Could not reach SHSP. It will try again by itself.';LK.wait=now()+(e.code?30000:12000)}
 LK.busy=false;$('sht').textContent=C.shcode?LK.msg:'Not connected to SHSP yet.';$('ps').className='pl '+(C.shcode?LK.ok?'on':'bad':'')}
setInterval(tick,6000);
const tell=(id,status,msg)=>shsp('job',{id,status,msg,sv:C.sv||0,info:info()}).catch(()=>{});
async function free(ms){const e=now()+ms;while((asking||talking||E)&&now()<e)await sleep(150);return!(asking||talking||E)}
async function jobs(l){LK.job=true;for(const j of l)try{
  if(j.kind==='say'){await tell(j.id,'working','');await free(60000);if(C.mute){lcdRoll(j.text);hist('From SHSP',j.text);await sleep(8000);await tell(j.id,'done','Muted: shown only on the LCD');continue}
   let v=[];await withAsk(async()=>{big('Notice',j.text);lcdRoll(j.text);hist('From SHSP',j.text);v=await voiceOf(j.text);if(v.length)await speak(v);else await sleep(6000);lcdHold=now()+1500});await tell(j.id,v.length?'done':'failed',v.length?'':'No Hindi voice: shown on the LCD only')}
  else if(j.kind==='forget'){const n=P.length;P=P.filter(p=>p.tid!==j.t);faceKnown(j.t,false);T=[];L=null;save();ppl();await tell(j.id,'done',n===P.length?'This face was not learnt':'')}
  else if(j.kind==='learn'){await free(30000);await learn(j)}
 }catch(e){console.error(e);await tell(j.id,'failed',String(e.message).slice(0,150))}LK.job=false}
// a long text moves along the LCD
let rollT=0;function lcdRoll(t){clearInterval(rollT);const s=/^[\x20-\x7e]*$/.test(t)?t:'See the screen';if(s.length<=16){lcd('Notice:',s,20000);return}let i=0;const go=()=>{if(i>s.length){clearInterval(rollT);return}lcd('Notice:',s.slice(i,i+16),20000);i+=2};go();rollT=setInterval(go,650)}
// learning started from a phone: the teacher stands in front, the LCD and the voice guide
let learnEnd=null;async function learn(j){const nv=nameVoice({n:j.n});await tell(j.id,'working','Waiting for '+j.n+' to stand in front');const nm=lat({n:j.n});let t=now()+60000,seen=0;speak([...nv,'dekhkar1']);
 while(now()<t){lcd(nm,'come in front',1500);big(j.n,'please stand in front of the camera, one person only');hold=now()+3000;const c=T.filter(x=>x.seen&&now()-x.seen<1500).sort((a,b)=>area(b.box)-area(a.box));if(c.length&&feet(c[0].box)<=6&&(!c[1]||area(c[1].box)<.45*area(c[0].box))){if(!seen)seen=now();if(now()-seen>1500)break}else seen=0;await sleep(150)}
 if(now()>=t){await tell(j.id,'failed','Nobody stood in front (or more than one person)');lcdHold=0;return}
 await tell(j.id,'working','Learning, about 20 seconds');hush();const r=await new Promise(ok=>{learnEnd=ok;E={n:j.n,tid:j.t,s:0,c:0,d:[],t:0,t0:0};$('en').textContent='Stop';step()});learnEnd=null;await tell(j.id,r.ok?'done':'failed',r.msg)}
// ---- the school's own questions
const STOPW=new Set('है हैं क्या का की के में हो को से कि जी बताओ बताइए बताना कृपया यह ये वह तो ही भी और एक मुझे हमें आप आपका अपना लिए होता होती होते रहा रही था थी साथी पर'.split(' ').map(ST)),words=s=>[...new Set(norm(s).split(' ').filter(w=>w&&!STOPW.has(w)).map(w=>w.replace(/(ों|ें|ीं|ाएं|ियां|े|ी|ा)$/,'')))];
function schoolAnswer(q,min){const w=words(q);if(!w.length)return null;let b=null,m=min;for(const x of QA)for(const a of x.w){if(!a.length)continue;const c=a.filter(y=>w.includes(y)).length,f=2*c/(a.length+w.length);if(f>m){m=f;b=x}}return b}
async function saySchool(q,x){hist(q,'→ '+x.a);big(q,x.a);lcd('Answer','speaking',40000);if(!x.v){if(x.au)try{const u=atob(x.au),a=new Uint8Array(u.length);for(let i=0;i<u.length;i++)a[i]=u.charCodeAt(i);x.v=[await audio().decodeAudioData(a.buffer)]}catch(e){}if(!x.v)x.v=await voiceOf(x.a)}if(x.v.length)await speak(x.v);else{x.v=null;await sleep(5000)}lcdHold=now()+1000}
$('shb').onclick=async()=>{const v=$('shc').value.trim();if(v&&v.toUpperCase()!==C.shcode){C.shcode=v.toUpperCase();SCUR=0;for(const k of Object.keys(SK))for(const x of SK[k].g())delete x.p;for(const x of Object.values(PM))delete x.p}$('shc').value='';C.sv=0;save();LK.at=-1e9;LK.wait=0;$('sht').textContent='Checking...';running?tick():$('sht').textContent='Press START first.'};
$('shx').onclick=()=>{C.shcode='';TL=[];QA=[];FX=null;LK.ok=false;save();tick();$('sht').textContent='Disconnected from SHSP.';$('ps').className='pl'};
