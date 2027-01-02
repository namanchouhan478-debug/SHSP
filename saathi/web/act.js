'use strict';
// ---------------------------------------------------------------- work done by voice: a WhatsApp message to a child's home, a complaint or praise in SHSP.
// Nothing happens before the teacher has heard it read out and has agreed. Only for a teacher whose face is known; never for a stranger.
const SHA=SHU.replace('saathi_device','saathi_act');let ACT=null,SENDS=0;
const ADENY={msgs:'आपको घर पर मैसेज भेजने की अनुमति अभी एस एच एस पी में चालू नहीं है।',likh:'बोलकर शिकायत लिखना अभी एस एच एस पी में बंद है।',nophone:'इनके घर का सही मोबाइल नंबर दर्ज नहीं है, इसलिए मैसेज नहीं जा सकता।',twice:'यही बात अभी थोड़ी देर पहले भेजी या लिखी जा चुकी है।',limit:'आज की सीमा पूरी हो गई है। बाकी एस एच एस पी से कीजिए।',gone:'बहुत देर हो गई, इसलिए यह रद्द हो गया। कृपया फिर से कहिए।',wa:'मैसेज नहीं गया। व्हाट्सऐप अभी जुड़ा नहीं है।',face:'यह काम मैं केवल विद्यालय के शिक्षकों के कहने पर करती हूँ। कृपया मेरे सामने देखिए, फिर कहिए।',stranger:'अभी कोई और भी सामने है। यह काम मैं तभी करूँगी जब केवल विद्यालय के शिक्षक सामने हों।'};
const aerr=e=>ADENY[e]||DENY[e]||DENY.code,AW=o=>o.f==='msg'?'msg':o.part==='good'?'good':'comp',ATTL=75000;
async function actCall(p){const w=asker();if(w.e)return w;try{const r=await fetch(SHA,{method:'POST',signal:AbortSignal.timeout(12000),headers:{'Content-Type':'application/json',apikey:AIP},body:JSON.stringify({p_key:C.shcode,p_who:w.id,p})}),j=await r.json().catch(()=>null);return r.ok&&j?{...j,who:w.id}:{e:'code'}}catch(e){return{e:'net'}}}
// step 1: who and what. Reads it out and asks.
async function act(o,k){const kind=AW(o);ACT=null;for(let i=0;i<12&&asker().e;i++)await sleep(250);const w=asker();if(w.e)return{t:aerr(w.e)};
 if(o.part==='class')return{t:'अभी मैं एक बार में एक ही बच्चे के लिए यह काम कर सकती हूँ। पूरी कक्षा को एस एच एस पी से भेजिए।'};if(!(o.names||[]).length){const who=(say,n)=>askNext(say,q=>{const k=oKid(ST(oRaw(q)));if(k.names.length)return act({...o,names:k.names,c:k.c>=0?k.c:o.c>=0?o.c:-1});const nc=k.c>=0?k.c:numC(q);if(nc>=0)o={...o,c:nc};return n?who(`नाम समझ नहीं आया। ${o.c>=0?cn(o.c)+' के ':''}बच्चे का सिर्फ़ नाम बोलिए।`,n-1):{t:'नाम अब भी साफ़ नहीं सुनाई दिया। कृपया यह एस एच एस पी में लिख दीजिए, या थोड़ी देर बाद फिर कहिए।'}},{any:1});return who('किस बच्चे के लिए? नाम और कक्षा बताइए।',2)}
 const r=await actCall({a:'prep',kind,names:o.names,c:o.c>=0?o.c:'',text:o.a||'',cat:o.when||'',s:o.s||'',...(k?{k}:{})});
 if(r.many){const l=r.many.slice(0,4),one=new Set(l.map(x=>x.so)).size<l.length;ACT={pick:l,one,o,w:w.id,till:now()+ATTL};if(r.count>4&&!one)return{t:`इस नाम के ${r.count} बच्चे हैं। किस कक्षा वाला? कृपया बताइए।`,p:1};return{t:`इस नाम के ${r.count} बच्चे हैं। `+l.map((x,i)=>one?`${['पहला','दूसरा','तीसरा','चौथा'][i]}, ${x.n}, ${cn(x.so)}${x.fa?', पिता '+x.fa:''}`:cn(x.so)).join('; ')+`। ${one?'पहला, दूसरा, कौन सा? कृपया बताइए।':'किस कक्षा वाला? कृपया बताइए।'}`,p:1}}
 if(!r.ok){if(r.e==='text'){ACT={need:1,o,k:k||'',w:w.id,till:now()+ATTL};return{t:kind==='msg'?'मैसेज में क्या लिखूँ? कृपया बताइए।':'क्या लिखूँ? कृपया पूरी बात बताइए।'}}if(r.e==='nobody'&&!(o.again>1))return askNext(`${o.c>=0?cn(o.c)+' में ':''}यह नाम मुझे नहीं मिला। बच्चे का सिर्फ़ नाम फिर से बोलिए।`,q=>{const z=oKid(ST(oRaw(q)));return z.names.length?act({...o,names:z.names,c:z.c>=0?z.c:o.c,again:(o.again||0)+1}):wc(q)>4?null:{t:'नाम साफ़ नहीं सुनाई दिया। कृपया यह एस एच एस पी में लिख दीजिए।'}},{any:1});return{t:(r.n?r.n+': ':'')+aerr(r.e)}}
 ACT={id:r.id,kind,n:r.n,so:r.so,k:r.k,o,tx:r.text,w:w.id,till:now()+ATTL};
 const fa=r.fa?', पिता '+r.fa:'';
 const say=kind==='msg'?`${r.n}, ${cn(r.so)}${fa}। इनके घर यह मैसेज जाएगा: ${r.text} भेजना हो तो कहिए, हाँ भेजो।`:`${r.n}, ${cn(r.so)}${fa}। ${kind==='good'?'तारीफ़':'शिकायत'}, ${kindHi(r.cat)}${r.s?', विषय '+sjn(r.s):''}: ${r.text} दर्ज करनी हो तो कहिए, हाँ लिखो।`;ACT.say=say;return{t:say,p:1}}
// the complaint is saved; the home can be told too
function homeToo(A){const g=A.kind==='good',a=g?`आपके बच्चे का अच्छा काम: ${A.tx} बहुत शाबाशी।`:`आपके बच्चे के बारे में बताना है: ${A.tx} कृपया घर पर ध्यान दीजिए।`;return act({f:'msg',part:'',names:[A.n],c:A.so,a},A.k)}
// step 2: the answer to her question. null = this was something else
const ANO=/नहीं|मत |मत$|रहने दो|रहने दीजिए|कैंसिल|कैंसल|रद्द|छोड़ो|छोड़ दो|जाने दो/,ANOX=/^(नहीं|नहीं नहीं|नहीं रहने दो|रहने दो|रहने दीजिए|रद्द|रद्द करो|रद्द कर दो|कैंसिल|कैंसिल करो|छोड़ो|छोड़ दो|जाने दो|मत भेजो|मत लिखो|कुछ नहीं|अभी नहीं)$/,AYES=/(^| )(हां|हाँ|जी|हा|यस|ओके|ठीक है|सही है|बिल्कुल)( |$)/;
async function actNext(q){const A=ACT;if(!A)return null;const t=norm(q).replace(WAKE,' ').replace(/\s+/g,' ').trim(),n=t.split(' ').length;
 if(now()>A.till){ACT=null;return null}
 if(A.ask)return askGot(A,q);if(A.h)return A.h(A,q,t);
 const T2=x=>RX(x).test(t);let m;
 if(A.say&&n<=7&&T2(/(फिर से|दोबारा|दुबारा|एक बार और|वापस) (सुना|पढ|बोल|बता|कह)|क्या लिखा( है)?$/))return{t:A.say,p:1,keep:1};
 // one thing more, another child, another class
 if(A.say&&(m=oRaw(q).match(/^(?:हाँ |हां |और |साथ में |इसमें |उसमें |साथ ही )*(?:यह |ये )?(?:भी )?(?:जोड़ दो|जोड़ो|जोड़ दीजिए|लिखो|लिख दो|बोलो)(?: कि)? (.+)$/))&&/(^| )(और|भी|साथ|जोड़)/.test(oRaw(q)))return act({...A.o,a:(A.o.a||'').replace(/[।.]*$/,'।')+' '+polite(m[1])},A.k);
 if(A.say&&n<=8&&(m=t.match(RX(/^(?:नहीं |अरे )*(?:\S+ )?\S+ नहीं (.+)$|^(?:नहीं |अरे )*(?:नाम|बच्चे का नाम) (.+?)(?: है)?$/)))&&!T2(/भेज|लिख|कर/)){const k=oKid((m[1]||m[2]).replace(RX(/ (है|वाला|वाली|की|का|के)$/),''));if(k.names.length)return act({...A.o,names:k.names,c:k.c>=0?k.c:-1})}
 if(A.say&&n<=6&&T2(/^(नहीं )?(कक्षा|क्लास) \S+( (वाला|वाली|की|का|में|है))*$/)){const c=classOf(t);if(c!==null&&c>=0)return act({...A.o,c})}
 if(n<=6&&T2(A.need?ANOX:ANO)&&!T2(/ कि /)){ACT=null;actCall({a:'no'});return{t:pickV('ano',['ठीक है, रद्द कर दिया।','ठीक है, कुछ नहीं भेजा और कुछ नहीं लिखा।','जी, छोड़ दिया।'])}}
 if(A.pick){const c=classOf(t);let i=-1;if(A.one)i=T2(/पहल|एक नंबर|^एक$|^1$/)?0:T2(/दूसर|दो नंबर|^दो$|^2$/)?1:T2(/तीसर|^तीन$|^3$/)?2:T2(/चौथ|^चार$|^4$/)?3:-1;
  if(i<0){const l=A.pick.map((x,j)=>[x,j]).filter(([x])=>c!==null&&c!==undefined&&c>=0&&x.so===c||bare(t)===x.so);if(l.length===1)i=l[0][1]}
  if(i<0){const k=c!==null&&c>=0?c:bare(t);if(k!=null&&k>=0&&!A.pick.some(x=>x.so===k)&&n<=5)return act({...A.o,c:k})}if(i<0||!A.pick[i])return n<=4?{t:A.one?'पहला, दूसरा, कौन सा? कृपया बताइए।':'कौन सी कक्षा? कृपया बताइए।',keep:1}:null;const o=A.o;return act({...o,c:A.pick[i].so},A.pick[i].k)}
 if(A.need){const o={...A.o};o.a=await wordIt(o,q);if(o.f==='note'&&(!o.when||o.when==='other'))o.when=ocat(o.part==='good'?'good':'comp',ST(norm(q)));return act(o,A.k)}
 // a face that turned away for a moment: give the camera a few seconds to find it again
 if(n<=6)for(let i=0;i<14&&A.w!==(asker().id||0);i++)await sleep(250);
 if(A.w!==(asker().id||0))return n<=5&&(T2(AYES)||T2(/भेज|लिख|दर्ज/))?{t:'कृपया मेरे सामने देखकर फिर कहिए।',keep:1}:null;
 if((m=t.match(RX(/^(?:नहीं |बदलो |बदल दो |इसमें |उसमें |ऐसे )*(?:लिखो|लिखिए|बोलो|भेजो|कहो|लिख दो) कि (.+)$/))))return act({...A.o,a:await wordIt(A.o,m[1])},A.k);
 if(n>6||T2(/ कि /))return null;
 if(A.kind==='msg'){if(T2(/भेज (दो|दीजिए|दे|देना)|भेजो|भेजिए|सेंड/)){ACT=null;return send(A)}if(T2(AYES))return{t:'भेजने के लिए कहिए, हाँ भेजो।',keep:1};return null}
 if(T2(AYES)||T2(/लिखो|लिख (दो|दीजिए|लो)|दर्ज|लिखिए|सेव/)){ACT=null;const r=await actCall({a:'save',id:A.id});if(!r.ok)return{t:aerr(r.e),p:1};const s=`${A.n} की ${A.kind==='good'?'तारीफ़':'शिकायत'} एस एच एस पी में दर्ज हो गई।`;if(!(C.msgs||[]).includes(A.w))return{t:s+(A.o.home?' घर पर मैसेज भेजने की अनुमति आपको एस एच एस पी में नहीं है।':''),p:1};if(A.o.home){const z=await homeToo(A);return{...z,t:s+' '+z.t,p:1}}
  return confirm1(s+' इनके घर भी मैसेज भेजूँ?',()=>homeToo(A),null,'',{no:'ठीक है, घर मैसेज नहीं भेजती।'})}
 return null}
// a class said without the word "class": "नौवीं", "9", "दसवीं वाला"
const bare=t=>{const w=['','पहली|फर्स्ट|एक|1','दूसरी|सेकंड|दो|2','तीसरी|थर्ड|तीन|3','चौथी|फोर्थ|चार|4','पांचवी|पाँचवीं|पांचवीं|फिफ्थ|पांच|5','छठी|छठवीं|सिक्स्थ|छह|6','सातवीं|सातवी|सेवंथ|सात|7','आठवीं|आठवी|एट्थ|आठ|8','नौवीं|नौवी|नवीं|नाइंथ|नौ|9','दसवीं|दसवी|टेंथ|दस|10'];for(let i=10;i;i--)if(RX(new RegExp('(^| )('+w[i]+')(वीं|वी|th)?( |$)')).test(t))return i+3;return-1};
// a few spoken words become one polite sentence; without the AI they go as they were said
async function wordIt(o,s){const g=AW(o);const r=await think(`${(o.names||[])[0]||''} ${g==='msg'?'के घर मैसेज भेजो कि':g==='good'?'की तारीफ लिखो कि':'की शिकायत लिखो कि'} ${s}`,true).catch(()=>null);if(r&&r.ok&&r.k==='data'&&/^(msg|note)$/.test(r.f)&&r.a){if(r.when)o.when=r.when;return r.a}return polite(s)}
// the message goes in the background; she tells how it ended
function send(A){SENDS++;const no=SENDS;(async()=>{let r;try{const x=await fetch(AIU.replace('class-ai','saathi-send'),{method:'POST',signal:AbortSignal.timeout(75000),headers:{'Content-Type':'application/json',apikey:AIP,'x-saathi-key':C.shcode},body:JSON.stringify({id:A.id,who:A.w})});r=await x.json().catch(()=>({e:'code'}))}catch(e){r={e:e.name==='TimeoutError'?'maybe':'net'}}
  const t=r.ok?`${A.n} के घर मैसेज चला गया।`:r.e==='maybe'?`${A.n} के घर का मैसेज शायद चला गया है। व्हाट्सऐप ने जवाब देर से दिया, कृपया एक बार देख लीजिए।`:`${A.n} के घर ${r.e==='net'?'मैसेज नहीं गया, इंटरनेट नहीं चल रहा है।':aerr(r.e)}`;
  for(let i=0;i<200&&(asking||talking);i++)await sleep(150);hist('Message',r.ok?'→ sent':'→ '+(r.e||'not sent'));lcd(r.ok?'Message sent':'Message',r.ok?'':'not sent',5000);if(!C.mute)await speak([{t,p:true}])})().catch(e=>console.error(e));
 return{t:pickV('asend',['ठीक है, भेज रही हूँ।','जी, अभी भेजती हूँ।','भेज रही हूँ, एक पल।'])}}
// says one answer of this file; the question stays open till it is answered
async function actSay(q,x){hist(q,x.p?'→ answered':'→ '+x.t);big(q,x.p?'...':x.t);lcd('Saathi','speaking',60000);logq(q,'act',x.t,x.p);const v=await voiceOf(x.t,x.p);if(v.length)await speak(v);else await sleep(5000);if(ACT){ACT.till=now()+ATTL;expect=now()+25000;follow=now()+ATTL}lcdHold=now()+800}
// ---------------------------------------------------------------- the morning report: by itself, once, to the persons ticked in SHSP (the principal), when alone in front
let repAt=-1e9;const school1=F=>!!F&&!(F.off||[0]).includes(new Date().getDay())&&!(F.hol||[]).some(h=>h.d===F.d);
async function repTick(){if(SG||!(C.boss||[]).length||asking||talking||E||!running||C.mute||ACT||now()-repAt<20000)return;const h=new Date().getHours(),mi=new Date().getMinutes();if(h<8||h>=14)return;fresh();if(day.rep)return;
 const V=T.filter(x=>x.seen&&now()-x.seen<1500),p=V.length===1&&V[0].name&&P.find(q=>q.n===V[0].name);if(!p||!C.boss.includes(p.tid)||feet(V[0].box)>+C.far||now()-V[0].born<1500||due(p.n)&&!V[0].said)return;
 const F=fx();if(!school1(F))return;repAt=now();if(now()-LK.at>40000){LK.at=-1e9;repAt=now()-11000;return}   // fresh facts first
 const late=h*60+mi>=660,r=await look({f:'brief',d:F.d});if(!r.ok||r.d!==F.d&&!late){repAt=now()+220000;return}
 const s=await look({f:'staff',d:F.d}),E1=['सुबह की रिपोर्ट सुनिए।'],a=r.att||{},here=r.d===F.d;
 if(here&&a.t)E1.push(`आज ${a.t} में से ${a.t-a.a} विद्यार्थी आए, यानी ${Math.round(100*(a.t-a.a)/a.t)} प्रतिशत।${r.low?` सबसे कम ${cn(r.low.so)} में, ${r.low.v} प्रतिशत।`:''}`);else E1.push('विद्यार्थियों की उपस्थिति अभी आधी कक्षाओं में भी दर्ज नहीं हुई है।');
 const wait=here?(F.cls||[]).filter(x=>x.t&&!x.off&&!x.att).length:0;if(wait)E1.push(`${wait} कक्षाओं की उपस्थिति बाकी है।`);
 if(s.ok){const l=s.list||[],came=l.filter(x=>/^(in|full|half|out_missing)$/.test(x.s)),no=l.filter(x=>/^(absent|leave|not_in)$/.test(x.s)),lt=came.filter(x=>x.late);if(came.length||no.length)E1.push(`${came.length} शिक्षक आ चुके हैं${no.length?`, ${no.length} नहीं आए: ${andJ(no.slice(0,6).map(x=>x.n))}${no.length>6?' और अन्य':''}`:', सब आ गए'}।${lt.length?` देर से आए: ${andJ(lt.slice(0,5).map(x=>x.n))}।`:''}`)}
 const k=TL.filter(t=>t.k>0);if(k.length)E1.push(`${k.length} ${k.length>1?'शिक्षकों':'शिक्षक'} का काम बाकी है, सबसे ज़्यादा ${k.sort((x,y)=>y.k-x.k)[0].n} का, ${k[0].k}।`);
 if(r.run)E1.push(`${r.run} विद्यार्थी तीन दिन से लगातार नहीं आए हैं।`);if(r.bday)E1.push(`आज ${r.bday} ${r.bday>1?'विद्यार्थियों':'विद्यार्थी'} का जन्मदिन है।`);if(r.enq)E1.push(`प्रवेश की ${r.enq} पूछताछ पर बात करनी है।`);if(E1.length<5&&!k.length)E1.push('किसी शिक्षक का काम बाकी नहीं है।');
 const plw=await planWeek(p.tid,true).catch(()=>'');if(plw)E1.push(plw);
 const more=await bossMore(p.tid).catch(()=>'');const w=T.filter(x=>x.seen&&now()-x.seen<1500);if(asking||talking||w.length!==1||w[0]!==V[0]){repAt=now()-15000;return}
 day.rep=1;if(plw)planTold(p.tid);save();hist(lat(p),'morning report');big('Morning report');lcd('Morning report','',60000);const v=await voiceOf(E1.join(' ')+more+sochMorning(),true);await speak(v);lcdHold=now()+800;follow=now()+TALKMS}
setInterval(()=>repTick().catch(e=>console.error(e)),3000);
// ---------------------------------------------------------------- the person walks away in the middle of an answer: she stops
// Only if a face was there when she began. A turned head is no reason: no face for 5 seconds and no movement, or no face for 9 seconds.
let HAT=null;function hatTick(){if(!talking||!HAT||C.hat===false){if(!talking)HAT=null;return}if(INFO.lost)return;const g=now()-lastSeen;if(g>9000||g>5000&&now()-moveAt>2500){HAT=null;ACT=null;cutWhy='left';stopTalk();follow=0;expect=0;hist('Stopped','nobody in front')}}
const hatOn=()=>{HAT=now()-lastSeen<2500?{at:now()}:null};
setInterval(hatTick,400);
