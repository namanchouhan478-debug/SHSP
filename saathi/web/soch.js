'use strict';
// ---------------------------------------------------------------- her own thinking: "why is it falling?", "what would you do?", and two or three thoughts of her own each day.
// Numbers go to the AI without any name: for a child only class, months, marks and counts. The names stay on this machine. Works only when the admin has ticked it in SHSP (C.soch).
let DIARY=[],THO={at:0,fd:'',l:[],said:''};
const WDAY=['','सोमवार','मंगलवार','बुधवार','गुरुवार','शुक्रवार','शनिवार','रविवार'],pcH=(p,w)=>Math.round(100*p/w);
// a child as numbers. Nothing that says who it is: no name, father, roll number, section, bus, fee, and not SHSP's own summary either (a name may stand in it)
function kidNums(s){return{kaksha:cn(s.so),pariksha:[...(s.exams||[])].reverse().map(e=>({naam:exH(e.n),pratishat:e.pc==null?null:Math.round(e.pc),vishay:Object.fromEntries((e.sub||[]).filter(x=>x.g==null).map(x=>[sjn(x.s),x.ab?'अनुपस्थित':x.m==null||!+x.x?null:pcH(x.m,x.x)]))})),upasthiti:[...(s.months||[])].reverse().slice(-6).map(x=>({mahina:mon(x.m),pratishat:pcH(x.p,x.w)})),shikayat:s.comp||0,shikayat_kiski:(s.kinds||[]).map(k=>({baat:kindHi(k.k),kitni:k.v})),achhe_kaam:s.good||0,kamzor_vishay:s.prog?s.prog.weak.map(sjn):[]}}
function clsNums(r){const row=x=>({kaksha:cn(x.c),bachche:x.kids,upasthiti:(x.att||[]).filter(y=>y.v>0).map(y=>({mahina:mon(y.m+'-01'),pratishat:y.v})),pariksha:(x.ex||[]).filter(y=>y.v!=null).map(y=>({naam:exH(y.n),ausat:y.v,tetis_se_kam_wale:y.f33})),upasthiti_75_se_kam:x.u75,upasthiti_50_se_kam:x.u50,shikayat_30_din:x.comp,shikayat_usse_pehle_30_din:x.comp0});
 const o={kakshayen:(r.cls||[]).map(row)};if(r.sub)o.vishay=r.sub.map(x=>({pariksha:exH(x.n),ausat:Object.fromEntries(Object.entries(x.s||{}).map(([k,v])=>[sjn(k),v])),chhute_parche:x.miss}));if(r.kinds)o.shikayat_kiski=r.kinds.map(k=>({baat:kindHi(k.k),kitni:k.n}));if(r.wday)o.din_ke_hisab_se_upasthiti=r.wday.map(x=>({din:WDAY[x.w],pratishat:x.v}));return o}
// what was known on that day, to see later whether something changed
function metric(s,r){if(s){const m=(s.months||[])[0],e=(s.exams||[]).find(x=>x.pc!=null);return{att:m?pcH(m.p,m.w):null,ex:e?Math.round(e.pc):null,comp:s.comp||0}}const l=(r.cls||[]).filter(x=>x.kids),av=f=>{let a=0,n=0;for(const x of l){const v=f(x);if(v!=null){a+=v*x.kids;n+=x.kids}}return n?Math.round(a/n):null},lastv=a=>a&&a.length?a[a.length-1].v:null;return{att:av(x=>lastv((x.att||[]).filter(y=>y.v>0))),ex:av(x=>lastv((x.ex||[]).filter(y=>y.v!=null))),comp:l.reduce((a,x)=>a+(x.comp||0),0)}}
const mTxt=m=>[m.att!=null?`उपस्थिति ${m.att}`:'',m.ex!=null?`अंक ${m.ex}`:'',`शिकायतें ${m.comp}`].filter(Boolean).join(', '),ago=t=>{const n=Math.round((Date.now()-t)/864e5);return n<1?'आज':n===1?'कल':n+' दिन पहले'};
const pastOf=(k,m)=>DIARY.filter(x=>x.k===k).slice(-3).map(x=>`${ago(x.at)} मैंने कहा: "${x.a.slice(0,300)}" (तब ${mTxt(x.m)}; अब ${mTxt(m)})`);
// back to the real name, only here
const named=(t,n)=>n?t.replace(/(यह|वह) (बच्चा|बच्ची|विद्यार्थी)/g,n).replace(/(इस|उस) (बच्चे|बच्ची|विद्यार्थी)/g,n):t;
const SOCHNO='अपनी राय देने की अनुमति अभी एस एच एस पी में चालू नहीं है।',SOCHFACE='स्कूल की बातों पर अपनी राय मैं केवल विद्यालय के शिक्षकों को बताती हूँ। कृपया मेरे सामने देखिए, फिर पूछिए।';
async function thinkAns(o){if(C.soch!==true)return{t:SOCHNO};const w=asker();let s=null,r=null,k='s',name='';const kid=(o.names||[]).length>0;
 if(w.e&&!mayAll()&&!(kid&&C.saath===true&&w.e==='stranger'&&w.by))return{t:w.e==='stranger'?DENY.stranger:SOCHFACE};
 if(o.part==='today')return THO.l.length?{t:(THO.l.length>1?'आज मैंने ये बातें सोचीं। ':'आज मैंने यह सोचा। ')+THO.l.map(x=>x.t).join(' '),p:1}:{t:'अभी तक आज के लिए कुछ खास नहीं सोचा है। कोई सवाल दीजिए, साथ में सोचते हैं।'};
 if(kid){r=await look({f:'student',names:o.names,c:o.c>=0?o.c:null,part:'study'});if(!r.ok)return{t:DENY[r.e]||DENY.code};if(r.many){const l=r.many.slice(0,4);PEND={o:{...o},ask:'class',cls:l.map(x=>x.so),till:now()+40000};return{t:`इस नाम के ${r.count} विद्यार्थी मिले। ${l.map(x=>`${x.n}, ${cn(x.so)}`).join('; ')}। किसके बारे में बताऊँ?`,p:1}}s=r.st;name=s.n;k='kid:'+s.n+'|'+s.so}
 else{let c=o.c>=0?o.c:null;if(c===null&&RX(/(मेर\S*|हमार\S*|अपन\S*) (कक्षा|क्लास)/).test(norm(o.q||''))){const z=ownClass();if(z>=0)c=z}r=await look({f:'think',c},true);if(!r.ok)return{t:r.e==='soch'?SOCHNO:DENY[r.e]||DENY.code};if(c!==null)k='c:'+c}
 const m=metric(s,r),past=pastOf(k,m);
 if(o.part==='past'){const x=DIARY.filter(y=>y.k===k).pop();return{t:x?`${ago(x.at)} मैंने कहा था: ${named(x.a,name)}${/आज/.test(ago(x.at))?'':` तब ${mTxt(x.m)} थी। अब ${mTxt(m)} है।`.replace(/थी। अब/,'का हिसाब था। अब').replace(/ है।$/,' है।')}`:'इस बारे में मैंने पहले कोई सलाह नहीं दी है।',p:1}}
 // the question as the AI has written it, without the name. If a child is meant and the words do not say so, a plain question goes instead.
 let q=String(o.a||'').trim();if(kid&&!/बच्च|विद्यार्थी/.test(q))q='इस बच्चे के आँकड़े देखकर बताओ कि वजह क्या लगती है और क्या करना चाहिए?';if(!q)q=kid?'':o.q||'स्कूल के बारे में तुम्हारी क्या राय है?';
 const z=await cloud({think:{q,d:kid?'एक बच्चा':k==='s'?'पूरा स्कूल':cn(+k.slice(2)),facts:s?kidNums(s):clsNums(r),past,full:!!o.full}},22000);if(z.err)return{t:z.err==='net'||z.err==='door'?DENY.net:'इस पर अभी ठीक से सोच नहीं पाई। थोड़ी देर बाद फिर पूछिए।'};if(!z.ok||!z.a)return{t:'इस पर पक्की राय देने लायक आँकड़े मेरे पास नहीं हैं।'};
 DIARY.push({at:Date.now(),k,q:q.slice(0,200),a:z.a.slice(0,600),m});DIARY=DIARY.filter(x=>Date.now()-x.at<180*864e5).slice(-200);save();return{t:named(z.a,name),p:1}}
// once a day, when nobody is using her: she looks over the whole school by herself. The principal hears it with the morning report, or anybody whom she knows when he asks.
let sochAt=0;async function sochTick(){if(C.soch!==true||!running||!brainOn()||!calm()||asking||now()<sochAt)return;if(Date.now()-THO.at<20*36e5)return;sochAt=now()+1800000;const h=new Date().getHours();if(h<6)return;
 const r=await look({f:'think',c:null},true);if(!r.ok||!(r.cls||[]).length)return;if(r.d===THO.fd&&Date.now()-THO.at<6*864e5){sochAt=now()+6*36e5;return}
 const m=metric(null,r),z=await cloud({think:{auto:true,facts:clsNums(r),past:[...pastOf('s',m),...THO.l.map(x=>`${ago(THO.at)} मैंने सोचा: "${x.t}"`)]}},25000);if(!z.ok||!(z.list||[]).length)return;
 THO={at:Date.now(),fd:r.d,l:z.list.slice(0,3).map(t=>({t:String(t).slice(0,300)})),said:''};DIARY.push({at:Date.now(),k:'s',q:'',a:THO.l.map(x=>x.t).join(' ').slice(0,600),m});save()}
setInterval(()=>sochTick().catch(e=>console.error(e)),60000);
// for the morning report: the newest thoughts, told once
function sochMorning(){if(C.soch!==true||!THO.l.length||THO.said===THO.fd)return'';THO.said=THO.fd;save();return' और मेरी अपनी सोच: '+THO.l.slice(0,2).map(x=>x.t).join(' ')}
