'use strict';
// ---------------------------------------------------------------- the same fact, said in a new way each time
// A bag per subject: nothing comes again until every other one has been used.
const BAG={};function pickV(k,l){if(l.length<2)return l[0]||'';let b=BAG[k];if(!b||!b.l.length||b.n!==l.length){const last=b&&b.last;b=BAG[k]={n:l.length,last,l:l.map((_,i)=>i).sort(()=>Math.random()-.5)};if(b.l[0]===last)b.l.push(b.l.shift())}const i=b.l.shift();b.last=i;return l[i]}
const part3=()=>{const h=new Date().getHours();return h<12?'सुप्रभात':h<17?'नमस्कार':'शुभ संध्या'};
const VLINE={
 boliye:['जी, पूछिए।','जी!','हाँ जी, बताइए।','जी, कहिए।','हाज़िर हूँ!','जी, सुन रही हूँ।'],
 samajh:['यह मैं पकड़ नहीं पाई। एक बार फिर बोलिए।','आवाज़ थोड़ी कटी, दोबारा कहिए।','ज़रा पास आकर एक बार फिर बोलिए, मैं सुन रही हूँ।'],
 eksec:['देखती हूँ।','हम्म, एक पल।','अभी बताती हूँ।','बस देख रही हूँ।'],
 theek:['ठीक है।','जी, कर दिया।','हो गया।'],chup:['ठीक है, मैं चुप रहूँगी।','जी, अब नहीं बोलूँगी।'],bolungi:['ठीक है, अब मैं बोलूँगी।','जी, मैं वापस आ गई।'],
 hello:['नमस्ते!','नमस्कार, स्वागत है।','नमस्ते, विद्यालय में आपका स्वागत है।'],ready:['साथी तैयार है।','मैं तैयार हूँ।','नमस्कार, साथी हाज़िर है।'],
 nahipata:['क्षमा कीजिए, इसका जवाब मुझे अभी नहीं आता।','यह मुझे अभी नहीं पता, पर मैं सीख रही हूँ।','इसका पक्का जवाब मेरे पास नहीं है, इसलिए अंदाज़ा नहीं लगाऊँगी।'],
 q_naam:['मेरा नाम साथी है। मैं सरस्वती हाई स्कूल की डिजिटल सहायक हूँ।','मैं साथी हूँ। नाम छोटा है, पर काम सबका याद रखती हूँ।','लोग मुझे साथी कहते हैं। इस कार्यालय में आपकी मदद के लिए हूँ।'],
 q_kisne:['मुझे बनाया है, श्री नमन चौहान ने। उन्होंने मुझे एआई की मदद से तैयार किया है।','मुझे श्री नमन चौहान ने बनाया है। कोड भी उनका, और सपना भी।','मेरे निर्माता श्री नमन चौहान हैं। मेरी आवाज़, आँखें और दिमाग, सब उन्होंने एआई की मदद से जोड़ा है।'],
 q_kyo:[LINES.q_kyo,'ताकि किसी का काम छूटे नहीं। याद दिलाना मेरा काम, और पढ़ाना आपका।','नमन जी चाहते थे कि शिक्षकों का समय कागज़ों में नहीं, बच्चों पर लगे। इसलिए मैं हूँ।'],
 q_naman:[LINES.q_naman,'श्री नमन चौहान सरस्वती हाई स्कूल का प्रबंधन देखते हैं। विद्यालय का सॉफ्टवेयर और मुझे, दोनों उन्होंने तैयार किया है।'],
 q_andar:[LINES.q_andar,'अंदर एक छोटा कंप्यूटर है। कैमरे से देखती हूँ, माइक से सुनती हूँ, और स्पीकर से बोलती हूँ।'],
 q_zinda:['नहीं, मैं एक मशीन हूँ। पर आपकी मदद के लिए हमेशा तैयार हूँ।','मैं मशीन हूँ। न थकती हूँ, न छुट्टी माँगती हूँ।','जी नहीं। दिल नहीं है मेरे पास, बस एक प्रोसेसर है।'],
 q_umar:['मैं सन दो हज़ार सत्ताईस में बनी हूँ। अभी बहुत छोटी हूँ।','उम्र में नर्सरी के बच्चों से भी छोटी हूँ। साल दो हज़ार सत्ताईस में बनी हूँ।'],
 q_kya:['मैं शिक्षकों को चेहरे से पहचानती हूँ, उनके काम याद दिलाती हूँ, और सवालों के जवाब देती हूँ।','विद्यालय की संख्या, छुट्टी, उपस्थिति, कौन क्या पढ़ाता है, सब पूछ सकते हैं। सामान्य ज्ञान भी।','पूछकर देखिए। जैसे, कक्षा दस में कितने बच्चे हैं, या विद्यालय कब खुलेगा।'],
 q_jagah:['बिल्कुल नहीं। शिक्षक की जगह कोई मशीन नहीं ले सकती। मैं केवल उनकी सहायता के लिए हूँ।','मैं याद दिला सकती हूँ, पर बच्चे को समझना केवल शिक्षक जानते हैं।'],
 q_haal:['मैं बहुत अच्छी हूँ। आप कैसे हैं?','बढ़िया! बिजली आ रही है और इंटरनेट चल रहा है, मुझे और क्या चाहिए।','एकदम ठीक। आपका दिन कैसा चल रहा है?'],
 q_thanks:['आपका स्वागत है।','कोई बात नहीं, यही मेरा काम है।','मुझे खुशी हुई। और कुछ पूछना हो तो बताइए।'],
 q_bye:['नमस्ते, फिर मिलेंगे।','ठीक है, आपका दिन शुभ हो।','नमस्ते। ज़रूरत हो तो साथी कहकर बुला लीजिए।'],
 k0:['आपका कोई काम बाकी नहीं है। बहुत बढ़िया!','वाह, आपका सारा काम पूरा है।','आपकी सूची खाली है। शानदार!'],
};
const MOT=['आपका दिन शुभ हो।','आपकी मेहनत से ही बच्चों का भविष्य बनता है।','आज का दिन बहुत अच्छा जाएगा।','एक अच्छा शिक्षक, सौ किताबों के बराबर होता है।','छोटे छोटे कदम ही बड़ी सफलता बनाते हैं।','आज किसी एक बच्चे की तारीफ़ ज़रूर कीजिए, उसका दिन बन जाएगा।','बच्चे आपकी बात भूल सकते हैं, आपका व्यवहार नहीं।','हर कठिन सवाल के पीछे, एक आसान तरीका छुपा होता है।','जो बच्चा सबसे कम बोलता है, आज उससे एक सवाल पूछिए।','धैर्य से पढ़ाया हुआ पाठ, सबसे देर तक याद रहता है।','आपकी एक मुस्कान से, पूरी कक्षा हल्की हो जाती है।','सीखने की कोई उम्र नहीं, सिखाने की कोई सीमा नहीं।'];
const KAAMV=n=>[`आपके ${n} काम बाकी हैं।`,`${n} काम आपका इंतज़ार कर रहे हैं।`,`बस ${n} काम बचे हैं, आज निपट सकते हैं।`,`याद दिला दूँ, ${n} काम अभी बाकी हैं।`];
// recorded line -> words for the one voice
function vText(k){let m;if(VLINE[k])return pickV(k,VLINE[k]);if(/^m[1-6]$/.test(k))return dayLine();if((m=k.match(/^k(\d+)$/))&&+m[1]>1)return pickV('kaam',KAAMV(+m[1]>10?'दस से ज़्यादा':NUMW[+m[1]]));
 if(k.startsWith('p_')){const n=PN[k.slice(2)];return pickV('greet',[`नमस्ते, ${n} जी।`,`${part3()}, ${n} जी।`,`आइए ${n} जी, स्वागत है।`,`${n} जी, नमस्ते।`])}return null}
// ---- one more true thing about the same subject, worked out from the same data
const pct=(a,b)=>Math.round(100*a/b);
function extra(o,F){const c=o.c>=0?o.c:null,K=c===null?null:F.cls.find(x=>x.so===c),A=F.cls.filter(x=>x.t),T0=A.reduce((s,x)=>s+x.t,0),B=A.reduce((s,x)=>s+x.b,0),G=A.reduce((s,x)=>s+x.g,0),by=[...A].sort((a,b)=>b.t-a.t),E=[],M=F.med||{},days=d=>Math.round((new Date(d+'T12:00:00')-new Date(F.d+'T12:00:00'))/864e5);
 if(o.f==='count'&&!K){E.push(`सबसे ज़्यादा ${cn(by[0].so)} में हैं, ${by[0].t} विद्यार्थी।`,`यानी एक कक्षा में औसत ${Math.round(T0/A.length)} विद्यार्थी।`);if(B!==G)E.push(`${B>G?'लड़के':'लड़कियाँ'} ${Math.abs(B-G)} ज़्यादा हैं।`);if(M.Hindi&&M.English)E.push(`इनमें हिंदी माध्यम के ${M.Hindi} हैं।`);const e=A.filter(x=>x.b===x.g);if(e.length)E.push(`${cn(e[0].so)} में लड़के और लड़कियाँ बराबर हैं।`)}
 if(o.f==='count'&&K&&K.t){const r=by.indexOf(K)+1;E.push(r===1?'यह विद्यालय की सबसे बड़ी कक्षा है।':r===by.length?'यह विद्यालय की सबसे छोटी कक्षा है।':`संख्या में यह ${by.length} कक्षाओं में ${r} नंबर पर है।`);if(T0)E.push(`यानी पूरे विद्यालय के ${pct(K.t,T0)} प्रतिशत।`);if(K.b!==K.g)E.push(`${K.b>K.g?'लड़के':'लड़कियाँ'} ${Math.abs(K.b-K.g)} ज़्यादा हैं।`);else E.push('लड़के और लड़कियाँ बिल्कुल बराबर।');const n=F.cls.find(x=>x.so===c-1);if(n&&n.t&&n.t!==K.t)E.push(`${cn(n.so)} से ${Math.abs(n.t-K.t)} ${K.t>n.t?'ज़्यादा':'कम'}।`);if(K.ct)E.push(`कक्षा शिक्षक ${K.ct} हैं।`)}
 if(o.f==='attendance'){const m=(K?[K]:A).filter(x=>x.att&&x.att.t),t=m.reduce((s,x)=>s+x.att.t,0),ab=m.reduce((s,x)=>s+x.att.a+x.att.l,0);if(t){E.push(`यानी ${pct(t-ab,t)} प्रतिशत उपस्थिति।`);if(!K&&m.length>2){const z=[...m].sort((a,b)=>(b.att.t-b.att.a-b.att.l)/b.att.t-(a.att.t-a.att.a-a.att.l)/a.att.t),w=z[z.length-1];E.push(`सबसे अच्छी उपस्थिति ${cn(z[0].so)} की है।`);if(w.att.a)E.push(`सबसे ज़्यादा ध्यान ${cn(w.so)} पर देना होगा, वहाँ ${w.att.a+w.att.l} नहीं आए।`)}if(!ab)E.push('वाह, सभी आए हैं!')}}
 if(o.f==='teacher_count'&&TL.length)E.push(`यानी हर ${Math.round(T0/TL.length)} विद्यार्थियों पर एक शिक्षक।`,`कुल ${A.length} कक्षाएँ सँभालते हैं।`);
 if(o.f==='holiday'){const h=x=>(F.off||[0]).includes(new Date(x+'T12:00:00').getDay())||(F.hol||[]).some(y=>y.d===x);let y=F.d,n=0;while(h(y)&&n++<90)y=plusD(y,1);if(n>1)E.push(`यानी अभी ${n} दिन और आराम।`,`${n} दिन बाद फिर वही रौनक होगी।`);const w=(F.hol||[]).find(x=>x.d>F.d&&!h(F.d));if(w)E.push(`अगले अवकाश में ${days(w.d)} दिन बाकी हैं।`)}
 if(o.f==='exam'&&(F.exam||[]).length){const n=days(F.exam[0].d);if(n>0)E.push(`तैयारी के लिए ${n} दिन हैं।`,`यानी ${n} दिन बाद।`)}
 if(o.f==='class_teacher'&&K){E.push(`इस कक्षा में ${K.t} विद्यार्थी हैं।`);const l=uniq((F.teach||[]).filter(x=>x.c===c&&nmz(x.t)===nmz(K.ct||'')).map(x=>sjn(x.s)));if(l.length)E.push(`इस कक्षा में ${andJ(l)} भी वही पढ़ाते हैं।`)}
 return E}
function extraKid(pt,s){const E=[];const X=s.exams||[],a=X[0],b=X[1];
 if(pt==='marks'&&a){if(b&&a.pc!=null&&b.pc!=null){const d=Math.round(a.pc-b.pc);E.push(d>0?`पिछली परीक्षा से ${d} प्रतिशत बढ़े हैं।`:d<0?`पिछली परीक्षा से ${-d} प्रतिशत कम हुए हैं।`:'पिछली परीक्षा जितने ही हैं।')}const z=(a.sub||[]).filter(x=>!x.ab&&x.m!=null&&+x.x>0).sort((p,q)=>q.m/q.x-p.m/p.x);if(z.length>2){E.push(`सबसे अच्छा विषय ${sjn(z[0].s)} है।`,`सबसे ज़्यादा मेहनत ${sjn(z[z.length-1].s)} में चाहिए।`)}}
 if(pt==='attendance'){const m=s.months||[];if(m.length>1){const g=[...m].sort((p,q)=>q.p/q.w-p.p/p.w)[0];E.push(`सबसे अच्छी उपस्थिति ${mon(g.m)} में रही।`)}const w=m.reduce((x,y)=>x+y.w,0),p=m.reduce((x,y)=>x+y.p,0);if(w)E.push(p/w>=.9?'उपस्थिति बहुत अच्छी है।':p/w<.75?'पचहत्तर प्रतिशत से कम है, घर पर बात करना ठीक रहेगा।':'थोड़ी और नियमितता चाहिए।')}
 if(pt==='fees'&&s.fee&&+s.fee.total>0)E.push(`यानी साल की ${pct(+s.fee.paid,+s.fee.total)} प्रतिशत फीस जमा हो चुकी है।`);
 if(pt==='general'&&s.good)E.push(`अच्छे काम की ${s.good} बातें भी दर्ज हैं।`);if(pt==='general'&&s.bus)E.push(`बस का रास्ता ${s.bus.r} वाला है।`);if(pt==='complaints'&&!s.comp)E.push('यह अच्छी बात है।');return E}
// the main sentence itself in other words (same numbers)
function reword(o,t,F){if(!F||o.f==='count'&&!rich(o))return t;const K=o.c>=0?F.cls.find(x=>x.so===o.c):null,X=K?[K]:F.cls,S=k=>X.reduce((s,x)=>s+(x[k]||0),0),n=S('t'),b=S('b'),g=S('g'),w=K?cn(o.c):'';
 if(o.f==='count'&&n)return pickV('rw'+(K?1:0),K?[t,`${w} में ${n} बच्चे पढ़ते हैं, ${b} लड़के और ${g} लड़कियाँ।`,`${n} विद्यार्थी। ${w} में लड़के ${b} हैं और लड़कियाँ ${g}।`,`${w} की संख्या ${n} है। इनमें ${b} लड़के, ${g} लड़कियाँ।`]:[t,`इस समय ${n} बच्चे हमारे विद्यालय में पढ़ रहे हैं, ${b} लड़के और ${g} लड़कियाँ।`,`${n} विद्यार्थी। लड़के ${b} हैं और लड़कियाँ ${g}।`,`हमारा परिवार ${n} बच्चों का है। ${b} लड़के, ${g} लड़कियाँ।`]);
 if(o.f==='teacher_count'){const m=t.match(/\d+/);if(m)return pickV('rwt',[t,`हमारे यहाँ ${m[0]} शिक्षक पढ़ाते हैं।`,`${m[0]} शिक्षक मिलकर यह विद्यालय चलाते हैं।`])}
 return t}
const OPEN=['','','','','जी, '];let askedF={};
// a fresh opening, the exact fact, and one more true thing that was not said last time
function dress(o,t,kid){if(!t||o.f==='about'||o.f==='maker'||o.f==='qa'||/कृपया|बताऊँ|नहीं मिल|दर्ज नहीं|जुड़ना|अनुमति|नहीं बता|केवल/.test(t))return t;const key=[o.f,o.c,o.s,(o.names||[])[0]||'',o.part,o.rest||'',o.when,norm(o.q||String(Math.random()))].join('|'),F=fx();let E=[];if(rich(o))try{E=kid?extraKid(o.part||'general',kid):F&&!o.d&&!o.d2?extra(o,F):[]}catch(e){console.error(e)}
 const again=askedF[key]&&now()-askedF[key]<120000;askedF={[key]:now()};t=reword(o,t,F);const md=again?'':mood(o,t),op=md||again?md||pickV('again',['ज़रूर, दोबारा सुनिए। ','एक बार और। ','दोबारा बताती हूँ। ']):pickV('open',OPEN);E=E.filter(x=>!t.includes(x));return op+t+(E.length?' '+pickV('x'+key,E):'')+(again||md||kid?'':smile(o,t))}
