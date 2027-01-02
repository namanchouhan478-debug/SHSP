'use strict';
// ---------------------------------------------------------------- learnt from the questions that were really asked at the school (the list in SHSP, 1 and 2 January)
// Everything here is answered at once, without the AI. What does not fit goes on to the AI as before.
const TCLEAN=q=>fixw(norm(q)).replace(WAKE,' ').replace(/[-–.:]/g,' ').replace(/\s+/g,' ').trim();
// the weather at the school. Another town is a question for the AI.
const weatherQ=t=>RX(/मौसम|तापमान|टेंपरेचर|टेम्परेचर|टेंप्रेचर|temperature|(कितनी|कितना|ज्यादा) (गर्मी|ठंड|ठंडी|सर्दी) (है|हो|पड)|बारिश (होगी|आएगी|होने|आने|हो सकती|होगा)/i).test(t)&&wc(t)<=10&&!RX(/समझा|परिभाषा|किसे कहते|क्या होता|बच्च|क्यों|नापते|मापते|प्रकार|वजह|कारण|कौन|कितने|विभाग|विज्ञान/).test(t)&&!(m=>m&&!RX(/^(आज|अभी|कल|यहां|बाहर|स्कूल|विद्यालय|गांव|क्या|पीरझलार|पीरझालर|बडनगर|कैसा|का)$/).test(m[1]))(t.match(RX(/(\S+) (?:का|में|की) (?:(?:आज|अभी|कल) )*(?:का )?(?:मौसम|तापमान|टेंपरेचर|टेम्परेचर)/)));
const PARTIAL=RX(/^(क्या|मुझे|और|मैं|वह|वो|यह|ये|तो|कि|का|की|के|में|हम|आप|तुम|उसका|उसकी|इसका|इसकी|जो|फिर|मतलब|कौन|किस|कितने|कितना|कितनी|कब|कैसे|कहां|बताओ|बताइए)( (क्या|है|हैं|तो|को|का|की|के))?$/);
// ready words about herself. Two or three ways each, so that she does not repeat herself.
const SELF=[
 [/^(हेलो|हैलो|हाय|हाई|नमस्ते|नमस्कार|राम राम|प्रणाम|गुड मॉर्निंग|गुड मोर्निंग|गुड आफ्टरनून|जय श्री राम|hello|hi)( (साथी|जी|मैडम|मैम))?$/,'t_hi',['नमस्ते! जी, बताइए।','नमस्ते जी! मैं सुन रही हूँ।','जी, नमस्ते! क्या जानना है?']],
 [/^(आपका|आप का|तुम्हारा|तेरा|इसका) (शुभ )?नाम( क्या)?( है)?( बताओ| बताइए)?$|^(आप|तुम) कौन (हो|हैं)$/,'t_name',['मेरा नाम साथी है।','मैं साथी हूँ, इस विद्यालय की सहायक।']],
 [/^(आप |तुम )?(अभी )?क्या कर (रहे|रही|रहा) (हो|हैं|है)( अभी)?$/,'t_do',['आपका ही इंतज़ार कर रही थी। बताइए, क्या देखूँ?','स्कूल का हिसाब संभाल रही हूँ। आप बताइए?','बस, कान लगाकर बैठी हूँ। पूछिए!']],
 [/(सोए|सोई|सोते|सोती|नींद (आई|आती|ली)).*(नहीं|क्या|हो|थे|थी|या)|(तुम|आप).*(सोते|सोती)/,'t_sleep',['मुझे नींद नहीं आती, पर रात में काम न हो तो चुपचाप आराम करती हूँ।','मशीन हूँ, सोती नहीं। हाँ, रात में अपनी जाँच ज़रूर कर लेती हूँ।']],
 [/(सच में|वाकई|कितनी|कितने)?.*(स्मार्ट|होशियार|समझदार|इंटेलिजेंट) (हो|हैं|है)( क्या)?$/,'t_smart',['स्कूल के हिसाब में तो पक्की हूँ! बाकी बातों में अभी सीख रही हूँ।','आँकड़े मुझे याद रहते हैं, समझ आप सब से सीखती हूँ।']],
 [/(इतना|इतनी|इतने).*(नॉलेज|ज्ञान|जानकारी|पता|याद).*(कैसे|कहां)|(नॉलेज|जानकारी|ज्ञान) कहां से/,'t_know',['स्कूल की हर बात मैं एस एच एस पी से उसी समय पढ़कर बताती हूँ। बाकी सवालों में एआई मेरी मदद करता है।']],
 [/^(क्या )?(आप|तुम) (मुझे |मेरी बात |मेरी आवाज )?सुन (रही|रहे|पा रही|पा रहे) (हो|हैं)( क्या)?$/,'t_hear',['जी, साफ़ सुन रही हूँ। बताइए।','जी हाँ, सुन रही हूँ। पूछिए।']],
 [/^(क्या )?(आप|तुम)? ?(किसी को |घर पर |घर |पेरेंट्स को |बच्चों के घर )?(मैसेज|व्हाट्सएप|व्हाट्सऐप|संदेश) (भी )?(भेज|कर) (सकते|सकती) (हो|हैं)( क्या)?$/,'t_msg',['जी हाँ! ऐसे कहिए: कक्षा पाँच की राधा के घर मैसेज भेजो कि कल कॉपी लाएँ। पहले पढ़कर सुनाऊँगी, आपके हाँ कहने पर ही जाएगा।','जी, भेज सकती हूँ। बच्चे का नाम, कक्षा और बात बोल दीजिए। आपकी हाँ के बिना कुछ नहीं जाता।']],
 [/^(बहुत |एकदम |वाह )?(शाबाश|बढिया|अच्छा काम|अच्छे|वाह|गुड|वेरी गुड|सही जवाब|सही है|सही बताया|मस्त)( साथी| है| हो)?$|^(तुम|आप) (बहुत |कितनी )?(अच्छी|होशियार|बढिया|समझदार|सुंदर|प्यारी) (हो|हैं)$/,'t_praise',['धन्यवाद! सुनकर अच्छा लगा।','शुक्रिया जी! आपकी तारीफ़ से जोश आ जाता है।','धन्यवाद! और कुछ देख दूँ?']],
 [/^(हां|हां जी|जी हां|ठीक है|अच्छा ठीक है|ठीक है जी|ओके|अच्छा|अच्छा जी|हम्म|जी)$/,'t_ok',['जी।','जी, और कुछ हो तो बताइए।','जी, मैं यहीं हूँ।']],
].map(x=>[RX(x[0]),x[1],x[2]]);
const NECKR=RX(/(गर्दन|मुंडी|(अपना|आपका|तुम्हारा|तेरा) (सिर|सर)).*(घुमा|घूम|हिला|मोड|मुड)|(घुमा|हिला|मोड).*(गर्दन|मुंडी)|^(आप |तुम )?कैसे (घूमती|मुडती|हिलती) (हो|है|हैं)/);
const neckSay=()=>window.PHONE?'इस फ़ोन में सिर्फ़ मेरा चेहरा है, गर्दन नहीं। मशीन में दो छोटी मोटर लगती हैं, एक दाएँ बाएँ के लिए, एक ऊपर नीचे के लिए। कैमरे में आपका चेहरा जिधर जाता है, गर्दन उधर मुड़ जाती है।':H.uno?'मेरी गर्दन में दो छोटी मोटर हैं, एक दाएँ बाएँ के लिए, एक ऊपर नीचे के लिए। कैमरे में आपका चेहरा जिधर जाता है, मैं उधर मुड़ जाती हूँ।':'अभी मेरी मोटर नहीं जुड़ी हैं। जुड़ने पर दो छोटी मोटर गर्दन घुमाती हैं, और कैमरे में चेहरा जिधर जाता है, मैं उधर देखती हूँ।';
const GOONR=RX(/^(साथी )?(हां )?(आगे|आगे का|आगे की|बाकी|बाकी का|और|फिर|पूरा|पूरी बात|जारी)( (बताओ|बताइए|सुनाओ|सुनाइए|बोलो|बोलिए|रखो|बता दो|बोल))$|^(continue|go on)$/i);
// what is said back at once
function trainSay(q){if(lang(q)==='en'&&!/^(hello|hi|continue|go on)$/i.test(q.trim()))return null;const t=TCLEAN(q),n=wc(t);if(!t)return null;
 if(GOONR.test(t)&&RESTT.t&&now()-RESTT.at<60000&&(!RESTT.w||RESTT.w===(asker().id||0))){const r=RESTT.t;if(window.PHONE&&now()-RESTT.at<12000){C.cutd=Math.min(6,(+C.cutd||0)+1.5);save()}RESTT={t:'',at:-1e9};return{t:r,p:1}}   // stopped, and at once asked to go on: it was no person, so she is a little harder to stop from now on
 if(n<=9&&NECKR.test(t)&&!RX(/दर्द|बच्च|विद्यार्थी/).test(t))return{t:neckSay()};
 if(n<=8)for(const[r,k,l]of SELF)if(r.test(t)){if(k==='t_ok'&&(OFF||PEND||now()<expect))return null;return{t:pickV(k,l)}}
 // one word that says nothing by itself: no guess, no AI
 if(n<=2&&PARTIAL.test(t)&&!(t===ST('बताओ')||t===ST('बताइए')))return{t:pickV('t_part',['जी, पूरा सवाल बोलिए।','इतना ही सुनाई दिया। पूरा सवाल बताइए।','जी? एक बार पूरा बोलिए।']),ex:1};return null}
// ---- questions
let LASTNM=null;   // the name that was asked last, also when no such child was found: "यह टीचर है"
const TWHAT='शिक्षक एस एच एस पी में ये काम करते हैं: रोज़ अपनी कक्षा की हाज़िरी भरना, शिकायत और अच्छे काम लिखना, हर महीने की मासिक प्रगति भरना, और परीक्षा के अंक भरना।';
function trained(q){if(lang(q)==='en')return null;const hq0=headQ(q);if(hq0)return hq0;const t=TCLEAN(q),n=wc(t);if(!t||n>14)return null;const B=x=>({...BASE(),...x});
 if(weatherQ(t))return B({f:'weather'});
 if(n<=8&&RX(/^(आपके|तुम्हारे|इसके|इस मशीन के) अंदर (क्या|कौन)/).test(t))return B({f:'about',part:'andar'});
 if(n<=6&&LASTNM&&Date.now()-LASTNM.at<90000&&RX(/^(अरे )?(यह|ये|वह|वो|यहां की|यहां के|स्कूल के|स्कूल की)?( तो)?( एक)? ?(टीचर|शिक्षक|शिक्षिका|मैडम|मैम|सर) (है|हैं)( यह| ये| वो| वह)?$/).test(t))return B({f:'teacher',names:LASTNM.n});
 if(RX(/(टीचर|टीचर्स|शिक्षक|शिक्षकों|अध्यापक|स्टाफ)/).test(t)&&!RX(/बाकी|पेंडिंग|नहीं|कंप्लीट|पूरा|सबसे|\d|(^| )(जी|मैम|सर) /).test(t)&&RX(/(क्या क्या|क्या|कौन कौन सा|कौन सा|कौन से) काम (करते|करती|करता|करना|होता|होते|है|हैं|देखते|करने)/).test(t))return B({f:'maker',a:TWHAT});
 if(CTX&&CTX.o.f==='holiday'&&Date.now()-CTX.at<CTXMS&&n<=7&&RX(/(क्लास|कक्षा|क्लासेस|कक्षाओं|सभी|सब|किस किस).*(लिए|छुट्टी|अवकाश)|(सबकी|सभी की) (है|छुट्टी)/).test(t)&&!RX(/कितन|बच्च|टीचर|सबसे/).test(t)&&parse(q).c<0)return B({f:'holiday',when:'today',part:'cls'});
 if(C.soch===true&&RX(/(प्रिंसिपल|प्रधानाचार्य|स्कूल|विद्यालय|मेरे|हमारे).*(के लिए|को|में).*(सुझाव|सलाह|सुधार)|(स्कूल|विद्यालय) (को|में) (क्या|कैसे) (सुधार|बेहतर|अच्छा)/).test(t)&&!RX(/बच्च|टीचर|शिक्षक/).test(t))return B({f:'think'});
 if(RX(/(किस|कौन सी|कैसी) (टाइप|तरह|प्रकार|बात|कैसी)? ?(की )?(ज्यादा )?(शिकायत|कंप्लेंट)/).test(t)&&!RX(/सबसे ज्यादा (शिकायत|कंप्लेंट) किस|किस (बच्च|क्लास|कक्षा|टीचर)/).test(t)){const g=parse(q);if(!g.nm&&!g.bad&&g.cs.length<2&&!g.tags.has('HIS')&&!(CTX&&CTX.o.f==='student'&&n<4))return B({f:'comp_kinds',c:g.c})}
 // "और" in front of a whole new question is only a bridge
 if(n>4&&t.startsWith(ST('और '))&&!ctxOf(q)){const q2=t.slice(ST('और ').length),z=trained(q2)||quick(q2)||local(q2)||localFind(q2);if(z)return z}
 const g=parse(q),T=new Set(g.tags);if(g.bad||g.cs.length>1||!g.nm)return null;
 // "सुनीता मैम के बारे में": a teacher by name
 if(T.has('TCH')&&[...T].every(x=>['TCH','ABOUT','HAAL','TEA','READ','WHO','SUBW','CLS','SCH'].includes(x))){const N=latName(g.nm),f=findTeacher(N);if(f.length===1)return B({f:'teacher',names:[f[0].n]})}
 // "रमेश सर का काम बाकी था क्या", also on a past day
 if((T.has('WORK')||T.has('PROG'))&&(T.has('DUE')||T.has('DONE'))&&[...T].every(x=>['TCH','WORK','PROG','DUE','DONE','D','MANY','WHO'].includes(x))){const N=latName(g.nm),f=findTeacher(N);if(f.length===1)return slots(B({f:'teacher_work',names:[f[0].n],part:T.has('PROG')?'progress':''}),g)}
 // only a child (and the class): "Nisha Rao class 10 ka btao", "राधा वर्मा की डिटेल"
 const full=DETR.test(t);if([...T].every(x=>x==='C'||x==='ABOUT'||x==='HAAL')&&(full||T.size||RX(/ (का|की|के) (बताओ|बताइए|बता दो|सुनाओ)$/).test(t))){if(!T.has('C')&&!full&&!T.has('ABOUT')&&!T.has('HAAL')&&wc(g.nm)<1)return null;return slots(B({f:'student',names:latName(g.nm),nm:g.nm,part:'summary',full}),g)}
 return null}
// ---- answers that are new. null = the old way
async function trainAns(o,F,d){const f=o.f,q=norm((o.q||'')+' '+(o.q2||'')),pastD=o.d&&(o.d<d||o.d2&&o.d2!==o.d);
 if(/^(student|teacher)$/.test(f)&&(o.names||[]).length)LASTNM={n:o.names,at:Date.now()};
 if(f==='holiday'&&o.part==='cls'){const off=F.cls.filter(x=>x.off).map(x=>cn(x.so)),hol=(F.hol||[]).some(h=>h.d===d)||(F.off||[0]).includes(new Date(d+'T12:00:00').getDay());return{t:hol?'यह छुट्टी पूरे विद्यालय की है, सभी कक्षाओं के लिए।':off.length?`आज ${andJ(off)} की छुट्टी है। बाकी कक्षाएँ खुली हैं।`:'आज किसी कक्षा की छुट्टी नहीं है, विद्यालय खुला है।'}}
 if(f==='teacher_work'){const e=asker().e&&!mayAll()?DENY[asker().e]:'';
  if(o.part==='done'){if(e)return{t:e};const A=TL.filter(t=>t.k!=null),z=A.filter(t=>!t.k);if(!A.length)return{t:NODATA};return{t:z.length===A.length?`सभी ${A.length} शिक्षकों का काम पूरा है।`:z.length?`${z.length} शिक्षक${z.length>1?'ों':''} का सारा काम पूरा है: ${andJ(z.slice(0,o.full?30:8).map(t=>t.n))}${z.length>8&&!o.full?' और '+(z.length-8)+' और':''}।`:'अभी किसी शिक्षक का सारा काम पूरा नहीं है।',p:1}}
  if(pastD){if(e)return{t:e};const day=o.d2&&o.d2<d?o.d2:o.d,r=await ext({a:'work',d:day}),lab=dx(day)+' तक';if(!r.ok)return{t:r.e==='what'?'पिछले दिनों का हिसाब देखने के लिए एस एच एस पी का नया अपडेट चाहिए। आज की स्थिति बता सकती हूँ।':DENY[r.e]||DENY.code};const N=(o.names||[]).length?findTeacher(o.names).map(x=>x.n):null,l=(r.list||[]).filter(x=>!N||N.includes(x.n)),b=l.filter(x=>x.l>0),M=mon(r.m);
   if(!l.length)return{t:NODATA};if(N&&l.length)return{t:b.length?`${lab} ${l[0].n} की ${M} की मासिक प्रगति में ${b[0].l} विषय बाकी ${b[0].l>1?'थे':'था'}।`:`${lab} ${l[0].n} की ${M} की मासिक प्रगति पूरी थी।`,p:1};
   return{t:b.length?`${lab} ${b.length} शिक्षक${b.length>1?'ों':''} की ${M} की मासिक प्रगति बाकी थी: ${andJ(b.slice(0,o.full?30:6).map(x=>`${x.n} ${x.l} विषय`))}${b.length>6&&!o.full?', और '+(b.length-6)+' शिक्षक':''}।`:`${lab} सभी शिक्षकों की ${M} की मासिक प्रगति पूरी थी।`,p:1}}}
 if(f==='staff'&&(o.part==='late'||RX(/(^| )(लेट|देर से)( |$)/).test(q)&&!o.neg)){if(o.d2&&o.d2!==o.d)return exactAns({...o,f:'top_teacher',part:'late',q:'',n:10});if(asker().e&&!mayAll())return{t:DENY[asker().e]};const day=o.d||d,r=await look({f:'staff',d:day});if(!r.ok)return{t:DENY[r.e]||DENY.code};const U=dlab(day,d),l=(r.list||[]).filter(x=>x.late),any=(r.list||[]).some(x=>/^(in|full|half|out_missing)$/.test(x.s));return{t:l.length?`${U} ${l.length} शिक्षक देर से आए: ${andJ(l.map(x=>x.n+' '+x.in))}।`:any?`${U} कोई शिक्षक देर से नहीं आया।`:(r.list||[]).some(x=>x.s==='off')?`${U} अवकाश ${day===d?'है':'था'}।`:`${U} की शिक्षक उपस्थिति दर्ज नहीं है।`,p:1}}
 // "which teacher is the best": no judgement of a person, only what the records say
 if(f==='top_teacher'&&o.part==='best'){if(asker().e&&!mayAll())return{t:DENY[asker().e]};const A=TL.filter(t=>t.k!=null),z=A.filter(t=>!t.k),r=await look({f:'top_teacher',part:'good',n:3}),g=(r.ok&&r.top||[])[0];return{t:`किसी एक को सबसे अच्छा कहना मेरे हिसाब से ठीक नहीं, रिकॉर्ड बता देती हूँ। ${z.length===A.length?'सभी शिक्षकों का काम पूरा है।':z.length?`${z.length>6?z.length+' शिक्षकों':andJ(z.map(t=>t.n))} का सारा काम पूरा है।`:''}${g?` बच्चों के अच्छे काम सबसे ज़्यादा ${g.n} ने लिखे, ${g.v}।`:''}`.trim(),p:1}}
 if(f==='top_class'&&o.part==='attendance'&&!o.d&&RX(/(^| )आज( |$)/).test(q)){o.d=o.d2=d;o.tod=1}
 if(f==='comp_list'&&!o.d&&!RX(/(^| )आज( |$)|अभी/).test(q)){o.d=plusD(d,-6);o.d2=d;o.wk7=1}
 if(f==='top'&&/^(complaints|good)$/.test(o.part||'')&&!o.d&&RX(/(^| )आज( |$)/).test(q))o.d=d;
 return null}
