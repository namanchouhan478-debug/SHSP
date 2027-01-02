'use strict';
// ---------------------------------------------------------------- she asks: when a known teacher stands alone in front, one question a day about something real in SHSP.
// The answer is kept for the admin in "What people asked". If the teacher names a time, she reminds at that time.
const AQ={};let aqBusy=false;
async function askFor(p,F){const tid=p.tid,t=TL.find(x=>x.id===tid)||{},mine=(F.cls||[]).filter(x=>x.ct&&t.n&&sameName(x.ct,t.n)),h=new Date().getHours(),L2=level(tid,t.k);
 if(L2>1)return{q:lvText(hiP(p),t.k,PM[tid].lv.n,L2),raw:1,log:`${t.k} काम ${PM[tid].lv.n} दिन से बाकी, कब तक होगा?`,r:'बाकी काम पूरा करना है।'};
 if(mine.length){const w=await planWeek(tid,false).catch(()=>'');if(w)return{q:`आपकी ${cn(mine[0].so)} में ${w}`,say:1,r:'',done:()=>planTold(tid)}}
 const a=h>=10?mine.filter(x=>x.t&&!x.off&&!x.att):[];
 if(a.length)return{q:`आपकी ${cn(a[0].so)} की आज की उपस्थिति अभी नहीं भरी है। कब तक भर देंगे?`,r:`${cn(a[0].so)} की उपस्थिति भरनी है।`};
 if(mine.length&&h>=9){const r=await look({f:'absent_run',c:mine[0].so,n:3}),l=r.ok?r.list||[]:[];if(l.length)return{q:`आपकी ${cn(mine[0].so)} में ${andJ(l.slice(0,2).map(x=>x.n))}${l.length>2?` और ${l.length-2} और बच्चे`:''} तीन दिन से नहीं ${l.length>1?'आए हैं':'आ रहे हैं'}। क्या घर पर बात हुई?`,log:`${cn(mine[0].so)}: तीन दिन से न आने वाले ${bc(l.length)} के घर बात हुई?`,r:'न आने वाले बच्चों के घर बात करनी है।'}}
 if(t.k>0){const w=t.kp>0?'मासिक प्रगति':t.km>0?'अंक भरने का काम':'';return{q:`आपके ${t.k} काम बाकी हैं${w?`, जैसे ${w}`:''}। कब तक हो जाएगा?`,r:w?`${w} पूरा करना है।`:'बाकी काम पूरा करना है।'}}
 if(h>=+C.dop)return{q:'आज का दिन कैसा रहा? कोई बात प्रधानाचार्य जी तक पहुँचानी हो तो बताइए।',log:'आज का दिन कैसा रहा, कोई बात प्रधानाचार्य जी तक पहुँचानी है?'};
 return null}
async function askTick(){if(aqBusy||SG||C.puch===false||asking||talking||E||!running||C.mute||ACT||now()-lastTalk<2500)return;const h=new Date().getHours();if(h<8||h>=17)return;
 const V=T.filter(x=>x.seen&&now()-x.seen<1500),p=V.length===1&&V[0].name&&P.find(q=>q.n===V[0].name);if(!p||!p.tid||(C.boss||[]).includes(p.tid)||feet(V[0].box)>+C.far||now()-V[0].born<1500||due(p.n)&&!V[0].said)return;
 fresh();day.ask=day.ask||{};if(day.ask[p.n]||AQ[p.n]&&now()<AQ[p.n])return;const F=fx();if(!school1(F))return;
 if(C.late!==false&&!(day.late||{})[p.n]&&now()-V[0].born<12000)return;                       // the word about coming late is first
 aqBusy=true;try{const o=await askFor(p,F);AQ[p.n]=now()+(o?8000:300000);if(!o)return;const w=T.filter(x=>x.seen&&now()-x.seen<1500);if(asking||talking||ACT||w.length!==1||w[0]!==V[0])return;
  day.ask[p.n]=1;save();const f=find(p.n),hi=(f?f[1]:p.n)+' जी';hist(lat(p),'asked a question');big('Question');lcd('A question','for '+lat(p),30000);
  if(o.say){await speak([{t:`${hi}, एक बात बतानी थी। ${o.q}`,p:true}]);o.done();follow=now()+TALKMS;lcdHold=now()+600;return}
  await speak([{t:o.raw?o.q:`${hi}, एक बात पूछनी थी। ${o.q}`,p:true}]);ACT={ask:o,w:p.tid,n:hi,till:now()+30000};follow=now()+30000;lcdHold=now()+600}finally{aqBusy=false}}
// what the teacher said to it. null = it was a question of his own
function askGot(A,q){const t=norm(q).replace(WAKE,' ').replace(/\s+/g,' ').trim(),has=r=>RX(r).test(t);if(has(/कितन|कौन|बताओ|बताइए|कहां|कहाँ|क्या (है|हाल)|मैसेज|शिकायत|याद दिला/))return null;ACT=null;
 logq('(साथी ने पूछा) '+(A.ask.log||A.ask.q),'asked',q);
 const m=t.match(RX(/(\S+) (?:बजे|बजकर)/)),half=m&&t.match(RX(/(साढ़े|सवा|पौने) (\S+) बजे/)),d=new Date();let H=m?+m[1]||W2N[m[1]]||0:0,M=0;if(half&&H){M=half[1]===ST('साढ़े')?30:half[1]===ST('सवा')?15:45;if(M===45)H--}if(H===ST('डेढ़'))H=0;if(H>0&&H<7)H+=12;
 const mn=t.match(RX(/(\S+) (?:मिनट|मिनिट)/)),hr=t.match(RX(/(\S+) (?:घंटे|घंटा)/)),num1=x=>+x||W2N[x]||(x===ST('आधे')?.5:0);let at=0;
 if(H>=7&&H<20){at=new Date(d.getFullYear(),d.getMonth(),d.getDate(),H,M).getTime();if(has(/(^| )कल( |$)/))at+=864e5}else if(mn&&num1(mn[1])>=5)at=Date.now()+num1(mn[1])*6e4;else if(hr&&num1(hr[1]))at=Date.now()+num1(hr[1])*36e5;
 if(A.ask.r&&at>Date.now()+6e4){const z=new Date(at),tm=String(z.getHours()).padStart(2,'0')+':'+String(z.getMinutes()).padStart(2,'0');REM.push({t:tm,d:ymd(at),s:`${A.n}, ${A.ask.r}`,w:A.w,done:''});REM=REM.slice(-40);save();return{t:`ठीक है। ${ymd(at)===ymd(Date.now())?'':'कल '}${hmSay(tm)} याद दिला दूँगी।`}}
 if(has(/नहीं|नही|अभी टाइम|समय नहीं/))return{t:pickV('agn',['ठीक है। समय मिलते ही कर दीजिएगा।','कोई बात नहीं, आज देख लीजिएगा।'])};
 return{t:pickV('agy',['बहुत अच्छा, धन्यवाद।','धन्यवाद, मैंने लिख लिया।','ठीक है जी, धन्यवाद।'])}}
setInterval(()=>askTick().catch(e=>{aqBusy=false;console.error(e)}),2800);
