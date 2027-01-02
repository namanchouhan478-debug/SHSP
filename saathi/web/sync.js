'use strict';
// ---------------------------------------------------------------- one memory: what she is told on the phone she also knows on the office computer, and the other way round.
// It lies in the school's own database (saathi_sync) and is reached only with the machine's code. Faces, pictures and sounds never go there.
//  n = something to remember, m = an old question, y = her own thinking, t = a task for a teacher, l = something learnt, p = what she knows about a person
const SYU=SHU.replace('saathi_device','saathi_sync');let SCUR=0,GONE=[],TASKS=[],PM={},syBusy=false,syAt=0,syBad=0,syOk=0,FXAT=0;
const SK={n:{g:()=>NOTES,s:v=>NOTES=v,to:x=>({t:x.t}),fr:(d,r)=>({at:d.at||r.at,w:r.w||0,t:String(d.t||'')}),max:60},
 m:{g:()=>MEM,s:v=>MEM=v,ok:x=>x.w,to:x=>({q:x.q,i:x.i,a:x.a}),fr:(d,r)=>({at:d.at||r.at,w:r.w||0,q:String(d.q||''),i:d.i||{f:'say'},...(d.a?{a:String(d.a)}:{})}),max:600},
 y:{g:()=>DIARY,s:v=>DIARY=v,to:x=>({k:x.k,q:x.q,a:x.a,m:x.m}),fr:(d,r)=>({at:d.at||r.at,k:String(d.k||''),q:String(d.q||''),a:String(d.a||''),m:d.m||{}}),max:200},
 t:{g:()=>TASKS,s:v=>TASKS=v,w:x=>x.to,to:x=>({...x,id:undefined,u:undefined,p:undefined}),fr:d=>({...d}),max:300},
 w:{g:()=>WATCH,s:v=>WATCH=v,w:x=>x.by,to:x=>({...x,id:undefined,u:undefined,p:undefined}),fr:d=>({...d}),max:120},
 l:{g:()=>LES,s:v=>LES=v,to:x=>({...x,id:undefined,u:undefined,p:undefined}),fr:(d,r)=>({...d,w:r.w||0}),max:800}};
const sid2=(k,x)=>{if(!x.id)x.id=k+':'+(x.at||Date.now()).toString(36)+Math.random().toString(36).slice(2,7);return x.id},verOf=x=>x.u||x.at||1;
// a thing was changed: it gets a new time, so the other device takes it over
const touch=x=>{x.u=Date.now();save();syAt=Math.min(syAt,now()+1500);return x};
// forgotten here = forgotten everywhere
const forgetIds=(k,l)=>{for(const x of l)if(x.id)GONE.push({id:x.id,k,at:Date.now()});GONE=GONE.slice(-2000);syAt=0};
const pm=id=>{if(!id)return{};const x=PM[id]=PM[id]||{id:'p:'+id,w:id};return x};
function syUp(){const U=[];for(const g of GONE.slice(0,60))U.push({id:g.id,k:g.k,at:g.at,g:true});
 for(const k of['t','w','n','l','y','m']){const K=SK[k];for(const x of K.g()){if(U.length>=100)break;if(K.ok&&!K.ok(x))continue;if(x.p===verOf(x))continue;sid2(k,x);const d=K.to(x);if(x.at)d.at=x.at;const w=K.w?K.w(x):x.w;U.push({id:x.id,k,...(w?{w:+w}:{}),at:verOf(x),d})}}
 for(const x of Object.values(PM))if(x.u&&x.p!==x.u&&U.length<110)U.push({id:x.id,k:'p',...(+x.w?{w:+x.w}:{}),at:x.u,d:{...x,id:undefined,u:undefined,p:undefined}});return U}
function syIn(rows){let ch=false;for(const r of rows){if(r.k==='p'){const i0=String(r.id).slice(2),id=/^\d+$/.test(i0)?+i0:i0;if(!i0)continue;const o=PM[id];if(r.d&&r.d.fk<0&&P.some(p=>p.tid===id)&&!(o&&o.fk>-r.d.fk)){P=P.filter(p=>p.tid!==id);T=[];L=null;ppl();ch=true}if(r.g){if(o){delete PM[id];ch=true}continue}if(o&&(o.u||0)>=r.at)continue;PM[id]={...r.d,id:r.id,w:id,u:r.at,p:r.at};ch=true;continue}
  const K=SK[r.k];if(!K)continue;const l=K.g(),i=l.findIndex(x=>x.id===r.id);if(r.g){if(i>=0){l.splice(i,1);ch=true}continue}if(GONE.some(g=>g.id===r.id))continue;if(i>=0&&verOf(l[i])>=r.at)continue;const x=K.fr(r.d||{},r);x.id=r.id;x.u=r.at;x.p=r.at;if(i>=0)l[i]=x;else l.push(x);ch=true}
 if(ch)for(const k of Object.keys(SK)){const K=SK[k],l=K.g().slice().sort((a,b)=>(a.at||a.u||0)-(b.at||b.u||0));K.s(l.slice(-K.max))}return ch}
async function syTick(force){if(syBusy||!C.shcode||!LK.ok||!navigator.onLine||!force&&now()<syAt)return;syBusy=true;try{const U=syUp(),sent=new Map(U.map(x=>[x.id,x.at]));const r=await fetch(SYU,{method:'POST',signal:AbortSignal.timeout(15000),headers:{'Content-Type':'application/json',apikey:AIP},body:JSON.stringify({p_key:C.shcode,p_after:SCUR||0,p_up:U})}),j=await r.json().catch(()=>null);
  if(!r.ok||!j||!j.ok){syBad++;syAt=now()+(r.status===404?600000:Math.min(300000,20000*syBad));return}
  for(const k of Object.keys(SK))for(const x of SK[k].g())if(sent.get(x.id)===verOf(x))x.p=verOf(x);for(const x of Object.values(PM))if(sent.get(x.id)===x.u)x.p=x.u;GONE=GONE.filter(g=>sent.get(g.id)!==g.at);
  syIn(j.rows||[]);SCUR=j.cur||SCUR;syBad=0;syOk=Date.now();save();syAt=now()+(j.more||U.length>=100?800:around()?25000:120000)}catch(e){syBad++;syAt=now()+Math.min(300000,20000*syBad)}finally{syBusy=false}}
setInterval(()=>syTick().catch(e=>{syBusy=false;console.error(e)}),1500);
// which teachers have been learnt on any of her devices (never the face itself). Forgotten on one = forgotten on all
const faceKnown=(tid,yes)=>{if(!tid)return;const x=pm(tid);x.fk=yes?Date.now():-Date.now();touch(x)},facesAll=()=>DEMO?(demoOk()?TL.map(t=>t.id):[]):uniq([...P.filter(p=>p.tid).map(p=>p.tid),...Object.values(PM).filter(x=>x.fk>0&&+x.w).map(x=>+x.w)]);
setInterval(()=>{if(running)for(const p of P)if(p.tid&&!(PM[p.tid]||{}).fk)faceKnown(p.tid,true)},5000);
// ---------------------------------------------------------------- what she knows about each teacher: what he asks most, short or long, his language, which child he means by a name
function pmAsk(o,q){const id=asker().id;if(!id||o.k!=='data')return;const x=pm(id),d=today();x.tp=x.tp||{};const k=o.f+(o.c>=0?'|'+o.c:'');x.tp[k]=(x.tp[k]||0)+1;if(/^(attendance|absent|fees_got)$/.test(o.f)&&!o.d){x.dy=x.dy||{};const z=x.dy[k];if(!z||z[1]!==d)x.dy[k]=[z&&Date.now()-new Date(z[1]+'T12:00:00').getTime()<8*864e5?z[0]+1:1,d];const Y=Object.keys(x.dy);if(Y.length>12)delete x.dy[Y[0]]}const K=Object.entries(x.tp);if(K.length>40)x.tp=Object.fromEntries(K.sort((a,b)=>b[1]-a[1]).slice(0,25));
 if(o.f==='student'&&LASTKID&&Date.now()-LASTKID.at<20000)x.last={d,n:LASTKID.n,so:LASTKID.so,part:o.part};else if(/^(focus|subjects|trend|think|result)$/.test(o.f)&&o.c>=0)x.last={d,c:o.c,f:o.f};touch(x)}
const pmFull=()=>{const id=asker().id;return!!id&&(PM[id]||{}).st==='full'};
// "मुझे हमेशा पूरी जानकारी दिया करो" / "मुझे छोटा जवाब दिया करो"
function pmStyle(q){const t=norm(q);if(!RX(/हमेशा|हर बार|दिया कर|बताया कर|बोला कर/).test(t)||wc(t)>12)return null;const id=asker().id,full=RX(/पूरी|पूरा|डिटेल|विस्तार|लंबा|ज्यादा/).test(t),sh=RX(/छोटा|छोटे|छोटी|कम शब्द|संक्षेप|सीधा|शॉर्ट/).test(t);if(!full&&!sh)return null;if(!id)return{t:'आपकी पसंद याद रखने के लिए मुझे आपका चेहरा पहचानना होगा। कृपया मेरे सामने देखिए, फिर कहिए।'};const x=pm(id);x.st=full?'full':'short';touch(x);return{t:full?'ठीक है, आपको हमेशा पूरी जानकारी के साथ बताऊँगी।':'ठीक है, आपको हमेशा छोटा और सीधा जवाब दूँगी।'}}
// one name, several children: the one this teacher meant before
const pmKid=(name,so)=>{const id=asker().id;if(!id||!name)return;const x=pm(id);x.kid=x.kid||{};x.kid[nmz(name).split(' ')[0]]=so;const K=Object.keys(x.kid);if(K.length>60)delete x.kid[K[0]];touch(x)},pmWhich=(name,l)=>{const id=asker().id,k=id&&name&&(PM[id]||{}).kid,so=k&&k[nmz(name).split(' ')[0]];return so!=null&&l.filter(x=>x.so===so).length===1?so:null};
