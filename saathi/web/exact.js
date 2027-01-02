'use strict';
// ---------------------------------------------------------------- just what was asked. More only when it is asked for ("detail", "पूरी जानकारी"), a summary only when a summary is asked for.
const DETR=RX(/डिटेल|डीटेल|विस्तार|सब कुछ|सबकुछ|सारी (जानकारी|बात|डिटेल)|पूरी (जानकारी|बात|रिपोर्ट|समरी|सूची|लिस्ट)|पूरा (हाल|ब्यौरा|ब्योरा|रिजल्ट|रिजल्ट)|सभी (विषय|सब्जेक्ट)|सारे (विषय|सब्जेक्ट)|सबके नाम|विषय के हिसाब|detail/);
const ABOUTR=RX(/के बारे (में|मे)|समरी|सारांश|summary|कैसा पढ|कैसी पढ|पढने में कैस|पढाई में कैस|पढाई कैस|क्या हाल|हाल क्या/);
const has=(o,r)=>RX(r).test(norm((o.q||'')+' '+(o.q2||'')));
// which test: "टेस्ट 3", "3rd test", "तीसरे टेस्ट", "थर्ड टेस्ट", "हाफ ईयरली"; the phone often writes "text" for "test"
const TW='(?:टेस्ट|टेक्स्ट|टैस्ट|टेस्टों|टेस|यूनिट टेस्ट|test|text|परीक्षा|एग्जाम|एक्जाम)',ONUM=[['1st','first','पहले','पहला','पहली','फर्स्ट','एक','वन','1'],['2nd','second','दूसरे','दूसरा','दूसरी','सेकंड','सेकेंड','दो','टू','2'],['3rd','third','तीसरे','तीसरा','तीसरी','थर्ड','तीन','थ्री','3'],['4th','fourth','चौथे','चौथा','चौथी','फोर्थ','चार','फोर','4']];
function examOf(q,bare){const t=norm(q);if(RX(/अर्ध ?वार्षिक|हाफ|छमाही|half/).test(t))return'half';if(RX(/वार्षिक|एनुअल|फाइनल|annual|final/).test(t))return'annual';
 for(let i=0;i<4;i++)if(RX(new RegExp(`${TW}( नंबर| नं)? ?(${ONUM[i].map(ST).join('|')})( |$)`)).test(t))return'test'+(i+1);
 for(let i=0;i<4;i++){const w=ONUM[i].map(ST).join('|'),od=ONUM[i].filter(x=>!/^(\d|एक|वन|दो|टू|तीन|थ्री|चार|फोर)$/.test(x)).map(ST).join('|');if(RX(new RegExp(`(^| )(${od})( वाले| वाला)? ${TW}`)).test(t)||bare&&RX(new RegExp(`^(साथी )?(${w})( वाले| वाला| नंबर| के| का| में| नंबर वाले)*$`)).test(t))return'test'+(i+1)}
 if(RX(new RegExp(`(सभी|सारे|सारी|हर|सब|चारों|तीनों)( के)? ?${TW}|^(सभी|सारे|सबके|सब|सब के|सारी)( के| बताओ)*$`)).test(t))return'all';if(RX(new RegExp(`(आखिरी|लास्ट|पिछले|पिछली|हाल के|अभी वाले|नए|लेटेस्ट|last|latest)( वाले)? ${TW}`)).test(t)||bare&&RX(/^(आखिरी|लास्ट|पिछले|नए|लेटेस्ट)( वाले| वाला| के| का)*$/).test(t))return'last';return''}
const subjOf=q=>{const t=norm(q);const s=SUBJ.find(x=>RX(new RegExp(x[1])).test(t));return s?s[0]:''};
// what the words themselves say counts more than what the AI made of them
function prepare(o){const q=o.q||'';if(!q)return o;if(DETR.test(norm(q)))o.full=true;
 if(o.f==='student'&&C.soch===true&&RX(/क्यों|वजह|कारण|क्या (करें|करूं|करना चाहिए|किया जाए)|कैसे सुध|तुम्हारी राय|आपकी राय|क्या लगता/).test(norm(q)))return o.f='think',o.part='',o.a=o.a||'',o;
 if(o.f==='student'){const ex=examOf(q),sb=subjOf(q);if(ex){if(ex==='last')o.last=1;else o.when=ex;const m=ex.match(/test(\d)/);if(m&&!o.pk&&!o.loc&&!o.ctx&&o.c===+m[1]+3&&!RX(/कक्षा|क्लास|class/).test(norm(q)))o.c=-1}if(sb)o.s=sb;
  if(!ABOUTR.test(norm(q))&&(ex||sb)&&RX(/नंबर|अंक|मार्क|स्कोर|कितने (आए|मिले|लाए|लाई|लाया)|पास|फेल|रिजल्ट/).test(norm(q)))o.part='marks';
  if(RX(/मम्मी|माता|(^| )मां( |$)|मदर|mother|डेट ऑफ|बर्थ ?डेट|जन्म|पिता|पापा|फादर|father|रोल ?न/).test(norm(q)+' ')&&!RX(/समरी|सारांश|डिटेल|कैसा पढ|कैसी पढ|नंबर आए|शिकायत|फीस/).test(norm(q)))o.part='general',o.full=false;
  // one clear word decides, whatever the AI thought: "नंबर" is marks, not the whole story
  const t=norm(q);if(!ABOUTR.test(t)&&!o.full&&/^(summary|general|all|)$/.test(o.part||'')){const w=[['marks',/(नंबर|अंक|मार्क्स|मार्क|रिजल्ट)( |$)/],['complaints',/शिकायत|कंप्लेंट|कंप्लेन|तारीफ/],['fees',/फीस/],['attendance',/उपस्थिति|अटेंडेंस|हाजिरी|कितने दिन/],['bus',/(^| )बस (से|का|की|में|कौन)/]].find(x=>RX(x[1]).test(t));if(w&&!(w[0]==='marks'&&RX(/(रोल|फोन|मोबाइल|मोबाईल|व्हाट्सएप|दाखिला|एडमिशन) ?नंबर/).test(t)))o.part=w[0]}
  if(ABOUTR.test(norm(q))&&/^(general|all|)$/.test(o.part||''))o.part='summary'}
 return o}
// one name when one was asked for ("टॉपर कौन है"), otherwise three
const howMany=o=>{const t=norm(o.q||''),m=t.match(/(?:टॉप|top|पहले|सबसे) ?(\d{1,2})/);return o.full?15:m?Math.min(15,Math.max(1,+m[1])):!o.q||RX(/कौन कौन|कौन से|किन|किनक|बच्चों|बच्चे|नाम|टॉप(?!र( |$))|लिस्ट|सूची|विद्यार्थियों/).test(t)?3:1};
// she asked "which test?" or "which Nisha?": a short answer is enough
let PEND=null;
function pended(q){const p=PEND;PEND=null;if(!p||now()>p.till||wc(norm(q))>6)return null;const o={...p.o,q:p.o.q||''};
 if(p.ask==='exam'){const e=examOf(q,true),s=subjOf(q);if(!e&&!DETR.test(norm(q)))return null;if(e==='last')o.last=1;else if(e)o.when=e;else o.full=true,o.last=1;if(s)o.s=s;return o}
 if(p.ask==='sure'){const t=norm(q).replace(WAKE,' ').trim();if(YESR.test(t)||RX(/^(हां|जी|सही|वही|यही)( .*)?$/).test(t)&&wc(t)<4){NMOK.set(nmz(p.was).split(' ')[0],nmz(o.names[0]).split(' ')[0]);return o}return NOR.test(t)||RX(/^नहीं( |$)/).test(t)&&wc(t)<4?{...BASE(),f:'maker',a:'ठीक है। पूरा नाम और कक्षा एक बार फिर बताइए।'}:null}
 const c=classOf(norm(q));const ok=x=>x!==null&&x>=0&&(!p.cls||p.cls.includes(x)),b=ok(c)?c:bare(norm(q));if(!ok(b))return null;o.c=b;if(o.names&&o.names[0])pmKid(o.names[0],o.c);o.pk=1;return o}
const EXR={test1:/test ?1/i,test2:/test ?2/i,test3:/test ?3/i,test4:/test ?4/i,half:/half|अर्ध/i,annual:/annual|(^| )वार्षिक/i},EXN={test1:'टेस्ट 1',test2:'टेस्ट 2',test3:'टेस्ट 3',test4:'टेस्ट 4',half:'अर्धवार्षिक परीक्षा',annual:'वार्षिक परीक्षा'};
function kidMarks(s,o){const n=s.n,E=(s.exams||[]),sb=o.s,sn=sb?sjn(sb):'';if(!E.length)return`${n} के अंक अभी दर्ज नहीं हैं।`;
 const one=x=>x.ab?'अनुपस्थित':x.g||(x.m==null?'अभी नहीं भरे':+x.m),find=e=>(e.sub||[]).find(x=>sid(x.s)===sb);
 const whole=e=>`${n} के ${exH(e.n)} में ${+e.max} में से ${+e.total} नंबर आए${e.pc!=null&&!has(o,/कितने नंबर|कितने अंक/)?', यानी '+Math.round(e.pc)+' प्रतिशत':''}।`,pcOnly=has(o,/प्रतिशत|परसेंट|पर्सेंट|percent/);
 if(o.when==='all'){const l=[...E].reverse();if(sb)return`${n} के ${sn} में: `+l.map(e=>[e,find(e)]).filter(y=>y[1]).map(([e,x])=>`${exH(e.n)} में ${x.ab||x.g||x.m==null?one(x):(+x.x)+' में से '+(+x.m)}`).join('; ')+'।';return`${n}: `+l.filter(e=>e.pc!=null).map(e=>has(o,/नंबर|अंक/)?`${exH(e.n)} में ${+e.max} में से ${+e.total}`:`${exH(e.n)} में ${Math.round(e.pc)} प्रतिशत`).join('; ')+'।'}
 const R=EXR[o.when],e=R?E.find(x=>R.test(x.n)):o.last||o.full||E.length===1?E[0]:null;
 if(R&&!e)return`${n} के ${EXN[o.when]} के अंक अभी दर्ज नहीं हैं।`;
 if(!e){PEND={o:{...o},ask:'exam',till:now()+40000};const l=[...E].reverse().map(x=>exH(x.n));return pickV('wex',['किस परीक्षा के? ','कौन से टेस्ट के बताऊँ? '])+l.slice(0,-1).join(', ')+' या '+l[l.length-1]+'?'}
 if(sb){const x=find(e);if(!x)return`${exH(e.n)} में ${n} का ${sn} का पर्चा दर्ज नहीं है।`;if(x.ab)return`${n} ${exH(e.n)} में ${sn} के पर्चे में अनुपस्थित थे।`;if(x.g)return`${n} को ${exH(e.n)} में ${sn} में ग्रेड ${x.g} मिला।`;if(x.m==null)return`${exH(e.n)} में ${n} के ${sn} के नंबर अभी नहीं भरे गए हैं।`;
  return pickV('km',[`${n} को ${exH(e.n)} में ${sn} में ${+x.x} में से ${+x.m} नंबर मिले।`,`${sn} में ${+x.x} में से ${+x.m}। यह ${n} के ${exH(e.n)} के नंबर हैं।`])}
 if(pcOnly&&!o.full&&e.pc!=null)return`${n} के ${exH(e.n)} में ${Math.round(e.pc)} प्रतिशत आए।`;return whole(e)+(o.full?' '+(e.sub||[]).map(x=>sjn(x.s)+' '+one(x)).join(', ')+'।':'')}
const inMonth=(m,a,b)=>m.slice(0,7)>=a.slice(0,7)&&m.slice(0,7)<=b.slice(0,7);
function kidAtt(s,o,d){const n=s.n,m=s.months||[],sum=l=>[l.reduce((a,x)=>a+x.w,0),l.reduce((a,x)=>a+x.p,0)],F=fx(),off=x=>(F.off||[0]).includes(new Date(x+'T12:00:00').getDay())||(F.hol||[]).some(h=>h.d===x);
 if(o.d2&&o.d!==o.d2){const[w,p]=sum(m.filter(x=>inMonth(x.m,o.d,o.d2)));return w?`${n} ${rlab(o.d,o.d2,d)} ${w} में से ${p} दिन उपस्थित।`:`${n} की ${rlab(o.d,o.d2,d)} उपस्थिति दर्ज नहीं है।`}
 if(s.on)return s.on.s?`${dlab(s.on.d,d)} ${n} ${{p:'उपस्थित',a:'अनुपस्थित',l:'छुट्टी पर'}[s.on.s]} थे।`:`${dlab(s.on.d,d)} ${s.on.hol||off(s.on.d)?'अवकाश था।':'की उपस्थिति दर्ज नहीं है।'}`;
 if(has(o,/आज/)||has(o,/(आया|आई|आए|आये) (है|हैं|क्या)|(आया|आई|आए)$/)&&!has(o,/कितन/))return s.today?`आज ${n} ${{p:'आए हैं।',a:'नहीं आए हैं।',l:'छुट्टी पर हैं।'}[s.today]}`:off(d)?'आज अवकाश है।':'आज की उपस्थिति अभी नहीं भरी गई है।';
 const[w,p]=sum(m);return w?`${n} इस सत्र में ${w} में से ${p} दिन उपस्थित, यानी ${Math.round(100*p/w)} प्रतिशत।`:`${n} की उपस्थिति अभी दर्ज नहीं है।`}
// one child, one point. null = the longer form is wanted
function kidShort(s,o,d){const n=s.n,pt=o.part||'general',cl=cn(s.so)+(s.sec?' '+s.sec:'');if(pt==='marks')return kidMarks(s,o);if(o.full)return null;
 if(pt==='attendance')return kidAtt(s,o,d);
 if(pt==='fees'){if(s.nofee)return DENY.fees;const e=s.fee;if(!e)return null;if(has(o,/जमा|भरी|भर दी|दी है/)&&!has(o,/बाकी|पेंडिंग/))return`${n} की ${rs(e.paid)} फीस जमा हो चुकी है।`;if(has(o,/कुल|टोटल|साल/)&&!has(o,/बाकी|पेंडिंग/))return`${n} की साल की कुल फीस ${rs(e.total)} है।`;return+e.due>0?`${n} की ${rs(e.due)} फीस बाकी है।`:`${n} की कोई फीस बाकी नहीं है।`}
 if(pt==='complaints'){if(has(o,/तारीफ|अच्छे काम|शाबाश/))return s.good?`${n} के अच्छे काम की ${s.good} ${s.good>1?'बातें दर्ज हैं':'बात दर्ज है'}।`:`${n} के अच्छे काम की कोई बात अभी दर्ज नहीं है।`;return s.comp?`${n} की इस सत्र में ${s.comp} ${s.comp>1?'शिकायतें हैं':'शिकायत है'}।${s.last&&has(o,/किस बात|क्या शिकायत|क्या कंप्लेंट|कौन सी|किसलिए|आखिरी/)?` आखिरी ${dx(s.last.d)} को, ${kindHi(s.last.c)} वाली।`:''}`:`${n} की कोई शिकायत नहीं है।`}
 if(pt==='bus')return s.hid?'बस की जानकारी मैं केवल विद्यालय के शिक्षकों को बताती हूँ।':s.bus?`${n} की बस का रास्ता ${s.bus.r}${s.bus.s?', स्टॉप '+s.bus.s:''}।`:`${n} बस से नहीं आते, या बस दर्ज नहीं है।`;
 if(pt==='general'){if(has(o,/रोल/))return s.roll?`${n} का रोल नंबर ${s.roll} है।`:`${n} का रोल नंबर दर्ज नहीं है।`;const mo=has(o,/मम्मी|माता|(^| )मां( |$)|मदर|mother/),fa=has(o,/पिता|पापा|फादर/),NOW='यह जानकारी अभी मेरे पास नहीं आ रही है।';
  if(has(o,/डेट ऑफ|बर्थ|जन्म|birth|dob/))return s.dob?`${n} की जन्म तारीख ${+s.dob.slice(8)} ${mon(s.dob)} ${s.dob.slice(0,4)} है।`:s.hid?'जन्म तारीख मैं केवल विद्यालय के शिक्षकों को बताती हूँ।':'dob'in s?`${n} की जन्म तारीख दर्ज नहीं है।`:NOW;
  if(mo&&fa)return s.hid?'यह जानकारी मैं केवल विद्यालय के शिक्षकों को बताती हूँ।':`${n} के पिता ${s.father||'का नाम दर्ज नहीं'}${s.father?' हैं':' है'}, और माता ${s.mother||'का नाम दर्ज नहीं'}${s.mother?' हैं':' है'}।`;
  if(mo)return s.mother?`${n} की माता का नाम ${s.mother} है।`:s.hid?'माता का नाम मैं केवल विद्यालय के शिक्षकों को बताती हूँ।':'mother'in s?`${n} की माता का नाम दर्ज नहीं है।`:NOW;
  if(fa)return s.father?`${n} के पिता का नाम ${s.father} है।`:null;return`${n}, ${cl} में है।`}
 return null}
