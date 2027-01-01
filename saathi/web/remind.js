'use strict';
// ---------------------------------------------------------------- reminders: she speaks by herself at the time she was given. Kept on this computer.
const hmSay=t=>{const[h,m]=t.split(':').map(Number),z=h%12||12,w=h<12?'सुबह':h<16?'दोपहर':h<20?'शाम':'रात';return w+' '+(m===0?z+' बजे':m===30?(z===1?'डेढ़':z===2?'ढाई':'साढ़े '+z)+' बजे':m===15?'सवा '+z+' बजे':m===45?'पौने '+(z%12+1)+' बजे':`${z} बजकर ${m} मिनट पर`)},ymd=t=>new Date(t).toLocaleDateString('en-CA');
function remind(o,F){const id=asker().id||0;if(!id&&!mayAll())return{t:'याद दिलाने का काम मैं केवल विद्यालय के शिक्षकों से लेती हूँ। कृपया मेरे सामने देखिए, फिर कहिए।'};
 const T1=F.d,lab=r=>(r.daily?'रोज़ ':r.d===T1?'आज ':r.d===plusD(T1,1)?'कल ':dx(r.d)+' को ')+hmSay(r.t),tm=(String(o.when||'').match(/^(\d{1,2}):(\d\d)$/)||[]).slice(1).map(Number),t=tm.length&&tm[0]<24&&tm[1]<60?String(tm[0]).padStart(2,'0')+':'+String(tm[1]).padStart(2,'0'):'';
 const S=REM.slice().sort((a,b)=>(a.daily?'0':a.d)+a.t<(b.daily?'0':b.d)+b.t?-1:1);
 if(o.part==='list')return{t:S.length?`${S.length} बातें याद दिलानी हैं। `+S.slice(0,8).map(r=>lab(r)+', '+r.s.replace(/[।.]$/,'')).join('; ')+'।':'अभी कुछ याद दिलाना बाकी नहीं है।'};
 if(o.part==='cancel'){const W=norm(o.a||'').split(' ').filter(x=>x.length>2);let l=REM.filter(r=>t?r.t===t:W.length&&W.some(w=>norm(r.s).includes(w)));if(!l.length&&!t&&!W.length&&REM.length===1)l=[REM[0]];if(!l.length)return{t:REM.length?'कौन सा हटाऊँ? कृपया उसका समय बताइए।':'अभी कुछ याद दिलाना बाकी नहीं है।'};REM=REM.filter(r=>!l.includes(r));save();return{t:`ठीक है, हटा दिया। ${lab(l[0])} वाला अब नहीं बोलूँगी।`}}
 if(!t)return{t:'किस समय याद दिलाऊँ? कृपया समय बताइए।'};if(!o.a)return{t:'क्या याद दिलाऊँ? कृपया एक बार फिर पूरा बताइए।'};
 let d=o.d&&o.d>=T1?o.d:T1;const late=x=>new Date(`${x}T${t}:00`).getTime()<=Date.now();if(late(d)&&o.part!=='daily'){if(o.d)return{t:'वह समय तो निकल चुका है। कृपया आगे का समय बताइए।'};d=plusD(d,1)}
 const r={t,d,s:o.a.slice(0,200),daily:o.part==='daily',w:id,done:o.part==='daily'&&late(T1)?T1:''};REM.push(r);REM=REM.slice(-40);save();return{t:`${pickV('rmd',['ठीक है, ','जी, ','पक्का, '])}${lab(r)} याद दिला दूँगी। ${r.s}`}}
// every five seconds: is anything due? Up to 15 minutes late is still said (the computer was asleep, or she was talking).
let remBusy=false;
async function remTick(){if(remBusy||asking||talking||E||!running)return;const n=Date.now(),td=ymd(n),F=fx();
 const r=REM.find(r=>{if(r.daily&&r.done===td)return false;if(r.daily&&F&&((F.off||[0]).includes(new Date(n).getDay())||(F.hol||[]).some(h=>h.d===td)))return false;const at=new Date(`${r.daily?td:r.d}T${r.t}:00`).getTime();return n>=at&&n<at+9e5});
 const old=REM.filter(x=>!x.daily&&x!==r&&new Date(`${x.d}T${x.t}:00`).getTime()+9e5<n);if(old.length){REM=REM.filter(x=>!old.includes(x));for(const x of old)hist(x.s,'→ reminder missed ('+x.t+')');save()}
 if(!r)return;remBusy=true;if(r.daily)r.done=td;else REM=REM.filter(x=>x!==r);save();const s=`ध्यान दीजिए। ${hmSay(r.t).replace(/ पर$/,'')} का समय हो गया है। ${r.s}`.replace('बजे का समय हो गया है','बज गए हैं');hist(r.s,'→ reminder '+r.t);
 try{for(let i=0;i<2;i++){while(asking||talking)await sleep(300);const v=voiceRun+1;big(r.s,'Reminder '+r.t);lcd('Reminder',r.t,15000);await speak([{t:i?'फिर से याद दिला रही हूँ। '+r.s:s}]);if(voiceRun!==v)break;if(!i)await sleep(20000)}}finally{remBusy=false}}
setInterval(()=>remTick().catch(e=>{remBusy=false;console.error(e)}),5000);
