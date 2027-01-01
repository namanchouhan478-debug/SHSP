'use strict';
// ---------------------------------------------------------------- exact answers
// The AI server only says what is being asked ({k,f,c,...}). The facts come from SHSP (FX, every 5 minutes) or, for one child and for fees,
// straight from the database at that moment (saathi_look). They are never sent to the AI.
const SHL=SHU.replace('saathi_device','saathi_look');
const cn=i=>(LINES['ci'+i]||'').replace(' में',''),sjn=s=>LINES['sx_'+sid(s)]?LINES['sx_'+sid(s)].replace(' की,',''):/rhyme|poem/i.test(s)?'कविता':/reading/i.test(s)?'पठन':s;
const rs=n=>Math.round(+n||0).toLocaleString('en-IN')+' रुपये',mon=m=>LINES['mo'+(+m.slice(5,7)-1)],exn=n=>String(n).replace(/\s*\(.*\)/,'').replace(/^Test\b/i,'टेस्ट'),andJ=a=>a.length<2?a.join(''):a.slice(0,-1).join(', ')+' और '+a[a.length-1];
// one spelling for names written in many ways
const nmz=p=>{let s=String(p).toLowerCase().replace(/[^a-z ]/g,'');for(const[a,b]of[['chh','c'],['ch','c'],['sh','s'],['kh','k'],['gh','g'],['jh','j'],['th','t'],['dh','d'],['bh','b'],['ph','f'],['w','v'],['z','j'],['x','ks'],['q','k'],['aa','a'],['ee','i'],['oo','u'],['ou','u'],['ai','e'],['y','i']])s=s.split(a).join(b);return s.replace(/(.)\1+/g,'$1').replace(/([^aeiou ])a( |$)/g,'$1$2').trim()};
const near2=(a,b)=>{if(a===b)return 1;const g=s=>{const r=new Set(),t='  '+s+' ';for(let i=0;i<t.length-2;i++)r.add(t.slice(i,i+3));return r},x=g(a),y=g(b);let n=0;for(const k of x)if(y.has(k))n++;return n/(x.size+y.size-n)};
function findTeacher(names){let best=[],m=.5;for(const t of TL){const w=nmz(t.n).split(' ');let v=0;for(const n of names){const q=nmz(n).split(' ').filter(x=>x&&!/^(ji|sir|madam|medam|mam)$/.test(x));if(q.length)v=Math.max(v,avg(q.map(a=>Math.max(...w.map(b=>near2(a,b))))))}if(v>m+.04){best=[t];m=v}else if(v>=m-.04&&v>=.5)best.push(t)}return best}
const fx=()=>{const d=new Date().toLocaleDateString('en-CA'),F=FX;if(!F||!F.cls)return null;return F.d===d||!F.d?{...F,d}:{...F,d,cls:F.cls.map(x=>({...x,att:null,off:null})),staff:(F.staff||[]).map(x=>({...x,s:''}))}};
// who is asking: a teacher whose face is known, with no stranger beside
function asker(){const l=L&&L.name&&now()-L.seen<8000&&P.find(p=>p.n===L.name);if(!l||!l.tid)return{e:'face'};if(T.some(x=>x.name===''&&now()-x.seen<2500&&feet(x.box)<=9))return{e:'stranger'};return{id:l.tid}}
const DENY={face:'यह जानकारी मैं केवल विद्यालय के शिक्षकों को बताती हूँ। कृपया मेरे सामने देखिए, फिर पूछिए।',stranger:'अभी कोई और भी सामने है, इसलिए यह जानकारी मैं नहीं बता सकती।',fees:'फीस की जानकारी आपको बताने की अनुमति अभी एस एच एस पी में चालू नहीं है।',nobody:'इस नाम का कोई विद्यार्थी नहीं मिला। कृपया पूरा नाम और कक्षा बताइए।',name:'कृपया विद्यार्थी का नाम बताइए।',class:'यह कक्षा हमारे विद्यालय में नहीं है।',needclass:'कृपया कक्षा का नाम भी बताइए।',code:'एस एच एस पी से संपर्क नहीं हो पाया।',net:'इंटरनेट नहीं चल रहा है, इसलिए अभी नहीं बता सकती।'};
async function look(p){const w=asker();if(w.e)return w;try{const r=await fetch(SHL,{method:'POST',signal:AbortSignal.timeout(12000),headers:{'Content-Type':'application/json',apikey:AIP},body:JSON.stringify({p_key:C.shcode,p_who:w.id,p})}),j=await r.json().catch(()=>null);return r.ok&&j?j:{e:'code'}}catch(e){return{e:'net'}}}
const NOFX='इसके लिए मुझे एस एच एस पी से जुड़ना होगा।',NODATA='यह जानकारी एस एच एस पी में दर्ज नहीं है।';
// -> {t: text to say, p: private (not kept on the screen or in the list), v: recorded lines instead of text}
async function exactAns(o){const F=fx(),f=o.f,c=o.c>=0?o.c:null;
 if(f==='about'){const m={hello:'hello',intro:'intro'}[o.part]||'q_'+o.part;return m==='intro'?{v:['intro']}:{v:[LINES[m]?m:'q_kya'],t:LINES[m]||LINES.q_kya}}
 if(f==='time'||f==='date'){const r=answer(f==='time'?'कितने बजे हैं':'आज की तारीख क्या है');return{v:r.k,t:r.a}}
 if(f==='qa')return{t:o.a||NODATA};
 if(f==='my_work'){const p=L&&L.name&&P.find(x=>x.n===L.name);return{v:[!p?'dekhkar':p.k==null?'kaamnahi':'k'+Math.min(p.k,11)],t:p&&p.k!=null?'Work left: '+p.k:''}}
 if(!F)return{t:NOFX};
 const K=c===null?null:F.cls.find(x=>x.so===c),d=F.d,day=x=>new Date(x+'T12:00:00').getDay(),hx=x=>(F.hol||[]).find(h=>h.d===x),sun=x=>(F.off||[0]).includes(day(x)),shut=x=>sun(x)||!!hx(x),why=x=>hx(x)||x!==d&&x!==plusD(d,1)?'':'रविवार होने से ';
 if(c!==null&&!K)return{t:DENY.class};const X=K?[K]:F.cls,S=k=>X.reduce((s,x)=>s+(x[k]||0),0),where=K?cn(c)+' में':'विद्यालय में कुल';
 switch(f){
 case'count':return{t:`${where} ${S('t')} विद्यार्थी हैं। ${S('b')} लड़के और ${S('g')} लड़कियाँ।`};
 case'medium':{const m=F.med||{};return{t:`हिंदी माध्यम के ${m.Hindi||0} और अंग्रेज़ी माध्यम के ${m.English||0} विद्यार्थी हैं।`}}
 case'classes':return{t:`विद्यालय में ${F.cls.length} कक्षाएँ हैं, ${cn(F.cls[0].so)} से ${cn(F.cls[F.cls.length-1].so)} तक।`};
 case'biggest':{const s=[...F.cls].filter(x=>x.t).sort((a,b)=>b.t-a.t),a=s[0],b=s[s.length-1];return{t:`सबसे ज़्यादा ${a.t} विद्यार्थी ${cn(a.so)} में हैं, और सबसे कम ${b.t} विद्यार्थी ${cn(b.so)} में।`}}
 case'attendance':{if(shut(d)||K&&K.off)return{t:'आज '+why(d)+'अवकाश है, इसलिए उपस्थिति नहीं भरी गई।'};const A=X.filter(x=>!x.off&&x.t),m=A.filter(x=>x.att);if(!m.length)return{t:(K?cn(c)+' की ':'')+'आज की उपस्थिति अभी नहीं भरी गई है।'};const ab=m.reduce((s,x)=>s+x.att.a+x.att.l,0),tt=m.reduce((s,x)=>s+x.att.t,0),r=A.filter(x=>!x.att);
   return{t:`${K?cn(c)+' में आज':'आज'} ${tt-ab} विद्यार्थी उपस्थित और ${ab} अनुपस्थित हैं।${r.length?' '+andJ(r.slice(0,5).map(x=>cn(x.so)))+(r.length>5?' समेत '+r.length+' कक्षाओं':'')+' की उपस्थिति अभी बाकी है।':''}`}}
 case'teacher_count':return{t:`विद्यालय में ${(F.staff||TL).length||TL.length} शिक्षक हैं।`};
 case'teacher_list':return{t:`विद्यालय में ${TL.length} शिक्षक हैं: ${andJ(TL.map(t=>t.n))}।`};
 case'staff':{if(shut(d))return{t:'आज '+why(d)+'विद्यालय में अवकाश है।'};const s=F.staff||[],came=s.filter(x=>/^(in|full|half|out_missing)$/.test(x.s)),not=s.filter(x=>/^(not_in|absent|leave)$/.test(x.s));if(!came.length)return{t:'आज किसी शिक्षक की उपस्थिति अभी दर्ज नहीं हुई है।'};const l=o.neg?not:came;if(o.neg&&!l.length)return{t:'आज सभी शिक्षक आ चुके हैं।'};
   if(asker().e)return{t:`आज ${came.length} शिक्षक आ चुके हैं${not.length?', और '+not.length+' अभी नहीं आए हैं':''}। नाम मैं केवल शिक्षकों को बताती हूँ।`};return{t:o.neg?`${l.length} शिक्षक अभी नहीं आए हैं: ${andJ(l.map(x=>x.n))}।`:`${l.length} शिक्षक आ चुके हैं: ${andJ(l.map(x=>x.n))}।`,p:1}}
 case'class_teacher':return{t:!K?DENY.needclass:K.ct?`${cn(c)} के कक्षा शिक्षक ${K.ct} हैं।`:NODATA};
 case'teaches':{if(!K)return{t:DENY.needclass};const l=(F.teach||[]).filter(x=>x.c===c&&(!o.s||sid(x.s)===o.s));if(!l.length)return{t:NODATA};const g={};for(const x of l)(g[x.s]=g[x.s]||new Set()).add(x.t);return{t:o.s?`${cn(c)} को ${sjn(l[0].s)}, ${andJ(uniq(l.map(x=>x.t)))} पढ़ाते हैं।`:`${cn(c)} में ${Object.entries(g).map(([s,t])=>sjn(s)+' '+andJ([...t])).join(', ')}।`}}
 case'teacher':{const t=findTeacher(o.names||[]);if(!t.length)return{t:'इस नाम के शिक्षक नहीं मिले।'};if(t.length>1)return{t:`${andJ(t.slice(0,4).map(x=>x.n))} में से किसके बारे में बताऊँ?`};const g={};for(const x of(F.teach||[]).filter(x=>nmz(x.t)===nmz(t[0].n)))(g[x.s]=g[x.s]||[]).push(x.c);const ct=F.cls.filter(x=>x.ct&&nmz(x.ct)===nmz(t[0].n)).map(x=>cn(x.so)),e=Object.entries(g);
   return{t:`${t[0].n} ${e.length?e.map(([s,l])=>sjn(s)+', '+andJ(uniq(l).sort((a,b)=>a-b).map(cn))+' को').join('; ')+' पढ़ाते हैं।':'के विषय एस एच एस पी में दर्ज नहीं हैं।'}${ct.length?' वे '+andJ(ct)+' के कक्षा शिक्षक भी हैं।':''}`}}
 case'holiday':{const w=o.when;if(w==='next'){const h=(F.hol||[]).find(h=>h.d>d&&!sun(h.d));return{t:h?`अगला अवकाश ${dx(h.d)} को है।`:'रविवार के अलावा आगे कोई अवकाश दर्ज नहीं है।'}}
   const x=w==='tomorrow'?plusD(d,1):w==='date'&&o.d?o.d:d,nm=x===d?'आज':x===plusD(d,1)?'कल':dx(x)+' को';if(!shut(x)&&w!=='open')return{t:`${nm} विद्यालय खुला है।`};let y=x,n=0;while(shut(y)&&n++<90)y=plusD(y,1);return{t:(shut(x)?`${nm} ${why(x)}विद्यालय में अवकाश है। `:'')+`विद्यालय ${y===d?'आज':dx(y)+' को'} खुल${y===d?'ा है':'ेगा'}।`}}
 case'exam':{const l=(F.exam||[]).filter(x=>(c===null||x.c===c)&&(!o.s||sid(x.s)===o.s));if(!l.length)return{t:(K?cn(c)+' की ':'')+'आगे की कोई परीक्षा एस एच एस पी में दर्ज नहीं है।'};return{t:'आगे की परीक्षा: '+l.slice(0,3).map(e=>`${cn(e.c)}, ${sjn(e.s)}, ${dx(e.d)}`).join('; ')+'।'}}
 case'phone':{const p=String(F.phone||'').replace(/\D/g,'').slice(-10);return p.length>5?{t:'विद्यालय का फ़ोन नंबर है, '+[...p].map(x=>LINES['n'+x]).join(' ')+'।'}:{t:NODATA}}
 case'school':case'address':return{v:['q_school'],t:LINES.q_school};
 case'bus':return{t:(F.bus||[]).length?`विद्यालय की बस ${F.bus.length} रास्तों पर चलती है: ${andJ(F.bus)}।`:NODATA};
 case'docs':return{t:(F.docs||[]).length?'विद्यालय के रिकॉर्ड में ये कागज़ रखे जाते हैं: '+andJ(F.docs)+'।':NODATA};
 }
 // ---- asked from the database at this moment
 if(f==='student'&&!(o.names||[]).length)return{t:DENY.name};
 const r=await look({f,c,names:o.names,part:o.part||'general'});if(!r.ok)return{t:DENY[r.e]||DENY.code};const H=K?cn(c)+' में ':'';
 if(f==='absent'){if(shut(d))return{t:'आज '+why(d)+'अवकाश है।'};const m=X.filter(x=>x.t&&x.att);if(!m.length)return{t:'आज की उपस्थिति अभी नहीं भरी गई है।'};if(!r.list.length)return{t:H+'आज कोई अनुपस्थित नहीं है।'};const g={};for(const x of r.list)(g[x.so]=g[x.so]||[]).push(x.n);return r.list.length>25?{t:`आज ${r.list.length} विद्यार्थी अनुपस्थित हैं। नाम सुनने के लिए कक्षा बताइए।`}:{t:`${H}आज ${r.list.length} अनुपस्थित हैं। `+Object.entries(g).map(([k,l])=>(K?'':cn(k)+': ')+andJ(l)).join('। ')+'।',p:1}}
 if(f==='complaints')return{t:`${H}आज ${r.today}, इस महीने ${r.month}, और इस सत्र में ${r.year} शिकायतें दर्ज हैं। अच्छे काम की ${r.good} बातें दर्ज हैं।`,p:1};
 if(f==='class_fee'){const n=r.heads.filter(x=>!/bus/.test(x.k)),b=r.heads.find(x=>/bus/.test(x.k));return{t:n.length?`${cn(c)} की सालाना फीस ${rs(n.reduce((s,x)=>s+ +x.a,0))} है।${n.length>1?' इसमें '+andJ(n.map(x=>({tuition:'पढ़ाई',admission:'प्रवेश या वार्षिक शुल्क',exam:'परीक्षा शुल्क'}[x.k]||x.n)+' '+rs(x.a)))+'।':''}${b?' बस की फीस अलग है।':''}`:NODATA}}
 if(f==='fees_got')return{t:`आज ${rs(r.day)}, और इस महीने ${rs(r.month)} फीस जमा हुई है।`,p:1};
 if(f==='fees_total')return{t:`${H}${r.kids} विद्यार्थियों की ${rs(r.due)} फीस अभी बाकी है। इस महीने ${rs(r.month)} जमा हुई है।`,p:1};
 if(r.many){const l=r.many.slice(0,4);return{t:`इस नाम के ${r.count} विद्यार्थी मिले। ${l.map(x=>`${x.n}, ${cn(x.so)}, पिता ${x.fa}`).join('; ')}। किसके बारे में बताऊँ?`,p:1}}
 const s=r.st,pt=o.part||'general',Q=[],cl=cn(s.so)+(s.sec?' '+s.sec:'');
 if(pt==='general'||pt==='all'||!/^(attendance|marks|fees|complaints|bus)$/.test(pt))Q.push(`${s.n}, ${cl} में है।${s.roll?' रोल नंबर '+s.roll+'।':''}${s.father?' पिता का नाम '+s.father+' है।':''}`);else Q.push(`${s.n}, ${cl}।`);
 if(pt==='attendance'||pt==='all'){const m=s.months||[],w=m.reduce((a,x)=>a+x.w,0),p=m.reduce((a,x)=>a+x.p,0);if(s.today)Q.push({p:'आज उपस्थित है।',a:'आज अनुपस्थित है।',l:'आज छुट्टी पर है।'}[s.today]);else Q.push(shut(d)?'आज अवकाश है।':'आज की उपस्थिति अभी नहीं भरी गई है।');if(m[0])Q.push(`${mon(m[0].m)} में ${m[0].w} दिन में से ${m[0].p} दिन उपस्थित।`);if(w&&m.length>1)Q.push(`पूरे सत्र में ${w} में से ${p} दिन, यानी ${Math.round(100*p/w)} प्रतिशत।`);if(!w)Q.push('महीनों की उपस्थिति दर्ज नहीं है।')}
 if(pt==='marks'||pt==='all'){const E=s.exams||[],R={test1:/test ?1/i,test2:/test ?2/i,test3:/test ?3/i,test4:/test ?4/i,half:/half|अर्ध/i,annual:/annual|वार्षिक परीक्षा \(Annual/i}[o.when],e=R?E.find(x=>R.test(x.n)):E[0];if(!e)Q.push(R?'इस परीक्षा के अंक दर्ज नहीं हैं।':'अंक दर्ज नहीं हैं।');else{Q.push(`${exn(e.n)} में ${+e.max} में से ${+e.total} अंक${e.pc!=null?', यानी '+Math.round(e.pc)+' प्रतिशत':''}।`);if(pt==='marks')Q.push((e.sub||[]).map(x=>sjn(x.s)+' '+(x.ab?'अनुपस्थित':x.g||(x.m==null?'बाकी':+x.m))).join(', ')+'।')}}
 if(pt==='fees'||pt==='all'&&s.fee){if(s.nofee)return{t:DENY.fees};const e=s.fee;Q.push(+e.due>0?`अभी ${rs(e.due)} फीस बाकी है।`:'अभी कोई फीस बाकी नहीं है।',`साल की कुल फीस ${rs(e.total)}, जमा ${rs(e.paid)}।`)}
 if(pt==='complaints'||pt==='all')Q.push(s.comp?`इस सत्र में ${s.comp} शिकायतें हैं।${s.last&&pt!=='all'?' आखिरी '+dx(s.last.d)+' को, '+s.last.c+' की।':''}`:'इस सत्र में कोई शिकायत नहीं है।',s.good?`अच्छे काम की ${s.good} बातें दर्ज हैं।`:'');
 if(pt==='bus'||pt==='all'&&s.bus)Q.push(s.bus?`बस का रास्ता ${s.bus.r}${s.bus.s?', स्टॉप '+s.bus.s:''}।`:'बस से नहीं आता, या बस दर्ज नहीं है।');
 return{t:Q.filter(Boolean).join(' '),p:1}}
// ---- what was asked, for the admin's page in SHSP (7 days). Answers about a child or money are not written there.
const LOGQ=[];const logq=(q,f,a,p)=>{LOGQ.push({q:q.slice(0,200),f,a:p?'(private)':String(a||'').slice(0,300),w:(asker().id||'')+''});if(LOGQ.length>30)LOGQ.shift()};
// ---- the conversation: the AI understands, the school's data answers
let CH=[];const brainOn=()=>!!C.shcode&&LK.ok&&navigator.onLine;
const local1=q=>{const t=norm(q),k=answer(q).k[0],n=t.split(' ').length,sch=RX(/स्कूल|विद्यालय|छुट्टी|परीक्षा|कक्षा|बच्च|फीस|बस |खुल|बंद होगा/).test(t);if(/^(V|MUTE|UNMUTE)/.test(k)||/^(FILM|INTRO)$/.test(k))return n<=8;if(sch)return false;if(k==='javab')return true;if(k==='abhi')return RX(/बज|(समय|टाइम).*(क्या|बता|कितना)|क्या (समय|टाइम)/).test(t)&&n<=7;if(k==='aaj')return RX(/तारीख|डेट|कौन सा दिन|कौनसा दिन|क्या वार/).test(t)&&n<=7;return false};
// true = answered, false = it was not said to Saathi
async function brain(q,woke){fresh();if((day.ai||0)>=+C.ailim){note('The '+C.ailim+' AI questions for today are used up.');return null}
 if(woke){big(q,'thinking...');lcd('Thinking...','',20000)}let done=false;const w=woke?sleep(3200).then(()=>done?0:speak(['eksec'])):Promise.resolve();
 CH=CH.filter(x=>now()-x.at<150000).slice(-3);const r=await cloud({q,woke,hist:CH.map(x=>x.t)},17000);done=true;
 if(r.err){if(woke)note(AE[r.err]||'No answer from AI ('+r.err+').');return null}day.ai=(day.ai||0)+1;save();
 if(!r.ok||r.k==='none'){if(!woke)return false;await quietWait(w);lcd('Once more','please',3000);await speak(['samajh']);logq(q,'none','');return true}
 const x=r.k==='say'?{t:r.a}:r.f==='weather'?{w:1}:await exactAns(r);CH.push({at:now(),t:q+' ['+(r.k==='say'?'ज्ञान':[r.f,(r.names||[]).join('/'),r.part,r.c>=0?'c='+r.c:'',r.s,r.when].filter(Boolean).join(' '))+']'});
 await quietWait(w);if(x.w){await weather(q);logq(q,'weather','');return true}
 logq(q,r.k==='say'?'AI':r.f,x.t,x.p);if(x.p)hist(q,'→ answered');else if(x.t)hist(q,'→ '+x.t);big(q,x.t||'');lcd('Answer','speaking',60000);
 if(x.v)await speak(x.v);else{const v=await voiceOf(x.t);if(v.length)await speak(v);else{note('The answer is on the screen. Chrome has no Hindi voice.');await sleep(6000)}}
 if(/(बताऊँ\?|बताइए।)$/.test(x.t||''))expect=now()+25000;if(x.p)big('...');lcdHold=now()+800;return true}
const quietWait=async w=>{while(talking)await sleep(30)};
