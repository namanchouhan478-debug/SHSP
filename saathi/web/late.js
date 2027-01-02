'use strict';
// ---------------------------------------------------------------- a teacher who came late is told so: once a day, politely, and only when nobody else is in front
const LT={};const ordHi=n=>['','पहली','दूसरी','तीसरी','चौथी','पाँचवीं','छठी','सातवीं','आठवीं','नौवीं','दसवीं'][n]||n+'वीं';
function lateText(n,r){const at=hmSay(r.in).replace(/^(सुबह|दोपहर|शाम) /,''),a=`${n}, आज आपकी हाज़िरी ${at} लगी है, यानी ${r.min} मिनट की देर।`;
 return a+' '+(r.n>=5?`इस महीने यह ${ordHi(r.n)} बार है। समय पर आना ज़रूरी है, बच्चे आपका इंतज़ार करते हैं।`:r.n>=3?`इस महीने यह ${ordHi(r.n)} बार है। कृपया समय का ध्यान रखिए।`:pickV('late',['कल थोड़ा जल्दी आने की कोशिश कीजिए।','कोई बात नहीं, कल समय पर मिलते हैं।','कृपया कल से समय का ध्यान रखिए।']))}
async function lateTick(){if(SG||C.late===false||LM||asking||talking||E||!running||C.mute)return;const h=new Date().getHours();if(h<7||h>=16)return;
 const V=T.filter(x=>x.seen&&now()-x.seen<1500);if(V.length!==1||!V[0].name||feet(V[0].box)>+C.far||now()-V[0].born<1500)return;   // alone, known, near
 const p=P.find(q=>q.n===V[0].name);if(!p||!p.tid)return;fresh();day.late=day.late||{};if(day.late[p.n])return;if(due(p.n)&&!V[0].said)return;      // the greeting comes first
 if(LT[p.n]&&now()-LT[p.n]<90000)return;LT[p.n]=now();if((C.boss||[]).includes(p.tid))return;const r=await look({f:'arrive'});if(!r.ok)return;const end=()=>{day.late[p.n]=1;save()};
 if(r.off||r.in&&!r.late){end();if(r.off)return;const f=find(p.n),hi=(f?f[1]:p.n)+' जी',s=await praise(p,hi),w=T.filter(x=>x.seen&&now()-x.seen<1500);if(s&&!asking&&!talking&&w.length===1&&w[0]===V[0]){hist(lat(p),'praised');lcd('Well done',lat(p),7000);await speak([{t:s,p:true}])}return}if(!r.in&&!r.nofp)return;if(asking||talking)return void(LT[p.n]=0);
 const w=T.filter(x=>x.seen&&now()-x.seen<1500);if(w.length!==1||w[0]!==V[0]){LT[p.n]=0;return}end();const n=lat(p),f=find(p.n),hi=(f?f[1]:p.n)+' जी';
 if(r.in){hist(n,'came '+r.min+' min late');lcd('In at '+r.in,'Late '+r.min+' min',7000);await speak([{t:lateText(hi,r),p:true}])}
 else{hist(n,'no fingerprint today');lcd('Finger not','marked today',7000);await speak([{t:`${hi}, आज आपकी फिंगरप्रिंट हाज़िरी अभी नहीं लगी है। कृपया लगा दीजिए।`,p:true}])}}
setInterval(()=>lateTick().catch(e=>console.error(e)),2500);
