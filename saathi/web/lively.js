'use strict';
// ---------------------------------------------------------------- talking with her should be quick and pleasant
// 1. The commonest questions are understood right here, without the AI: only when the whole sentence fits, otherwise the AI looks at it.
const KIDW='(?:बच्चे|बच्चा|बच्चों|विद्यार्थी|स्टूडेंट|स्टूडेंट्स|छात्र)',SCHW='(?:(?:हमारे |अपने |पूरे )?(?:स्कूल|विद्यालय) में )?',ENDW='(?: (?:है|हैं|थे|था|बताओ|बताइए|जी))*';
const CLW='(?:(?:कक्षा|क्लास) \\S+|\\S+ (?:कक्षा|क्लास)|नर्सरी|एलकेजी|यूकेजी|एल के जी|यू के जी|\\d{1,2} ?(?:th|वी|वीं))(?: (?:क्लास|कक्षा))? ';
const QK=[
 [`${SCHW}(?:कुल |टोटल )?(?:कितने|कितना) ${KIDW}(?: पढते)?${ENDW}`,{f:'count'}],
 [`${CLW}(?:में )?(?:कुल )?(?:कितने|कितना) ${KIDW}(?: पढते)?${ENDW}`,{f:'count'},1],
 [`(?:आज )${SCHW}(?:कितने|कितना) ${KIDW}? ?(?:आए|आये|आया|उपस्थित|प्रेजेंट)${ENDW}`,{f:'attendance'}],
 [`आज की (?:उपस्थिति|अटेंडेंस|हाजिरी)(?: कितनी| क्या)?${ENDW}`,{f:'attendance'}],
 [`(?:स्कूल|विद्यालय) (?:अब )?कब (?:खुलेगा|लगेगा|चालू होगा|खुल रहा)${ENDW}`,{f:'holiday',when:'open'}],
 [`(?:क्या )?आज (?:स्कूल |विद्यालय )?(?:की |में )?(?:छुट्टी|अवकाश)(?: है)?(?: क्या)?${ENDW}`,{f:'holiday',when:'today'}],
 [`अगली (?:छुट्टी|छुट्टियां) कब${ENDW}`,{f:'holiday',when:'next'}],
 [`आज (?:का |स्कूल का |का पूरा )(?:पूरा )?(?:हाल|रिपोर्ट)(?: क्या)?(?: सुनाओ)?${ENDW}`,{f:'brief'}],
 [`(?:(?:किन|कौन से|कौन कौन से|कौनसे|किस) (?:बच्चों|बच्चे|विद्यार्थियों) (?:पर|का) (?:ज्यादा |खास |सबसे ज्यादा )?ध्यान (?:देना|रखना|दे|दूं)(?: चाहिए| होगा| पडेगा| की जरूरत)?(?: है)?(?: और क्यों| और क्यूं)?)${ENDW}`,{f:'focus'}],
 [`(?:मेरा|मेरे|मेरी) (?:कितना |कितने |कौन सा |क्या |कुछ )?काम (?:कितना |कितने |क्या )?(?:बाकी|पेंडिंग)(?: क्या)?${ENDW}`,{f:'my_work'}],
 [`(?:स्कूल का )?टॉपर कौन${ENDW}`,{f:'top',part:'marks'}],
].map(x=>[RX(new RegExp('^'+x[0]+'$')),x[1],x[2]]);
// who made her, the fingerprint machine and SHSP: always the same true answer, never left to the AI
const MAKER={saathi:null,
 finger:['स्कूल की फिंगरप्रिंट मशीन श्री नमन चौहान ने खुद बनाई है। उसी से शिक्षकों की हाज़िरी लगती है।','वह मशीन भी श्री नमन चौहान की बनाई हुई है। उँगली रखिए, और हाज़िरी अपने आप एस एच एस पी में पहुँच जाती है!'],
 shsp:['एस एच एस पी, यानी स्कूल का सॉफ्टवेयर, श्री नमन चौहान ने तैयार किया है।','स्कूल का यह सॉफ्टवेयर भी श्री नमन चौहान ने बनाया है। मैं अपनी सारी जानकारी वहीं से लेती हूँ।']};
function maker(q){const t=norm(q);if(!RX(/(किसने|जिसने|कौन ने|किसकी|किसका|नमन.* ने)( |$).*(बना|तैयार|डेवलप)|बना.*(किसने|कौन|जिसने)|(बनाने|बनाने वाल\S*|निर्माता|क्रिएटर|डेवलपर|मालिक).*(कौन|नाम|क्या)|(कौन|नाम).*(बनाने वाल|निर्माता|क्रिएटर|डेवलपर)/).test(t)||wc(t)>12)return null;
 const k=RX(/फिंगर|अंगूठा|अंगूठे|हाजिरी (की|वाली) मशीन/).test(t)?'finger':RX(/एसएचएसपी|एस एच एस पी|सॉफ्टवेयर|ऐप|एप/).test(t)?'shsp':RX(/(^| )(आप|आपको|आपका|आपके|आपकी|तुम|तुम्हें|तुम्हारा|तुम्हारे|तुझे|तेरा|साथी|इसे|इसको|इस मशीन)( |$)/).test(t)||RX(/^(नाम बताओ )?(किसने|जिसने) बनाया( है)?$|^नमन (चौहान )?(जी )?ने (तो )?बनाया( है)?( ना)?$/).test(t)?'saathi':'';
 if(!k)return null;if(k==='saathi')return{t:(RX(/^(?!.*(किसने|जिसने|कौन)).*नमन/).test(t)?'जी हाँ! ':'')+vText('q_kisne')};return{t:pickV('mk'+k,MAKER[k])}}
function quick(q){const mk=maker(q);if(mk)return{ok:true,k:'data',f:'maker',c:-1,s:'',names:[],part:'',when:'',d:'',d2:'',neg:false,full:false,n:0,a:mk.t};const t=norm(q).replace(RX(/(^| )(प्लीज|जरा|मैम|मैडम|सर|यार|अच्छा|ना)(?= |$)/g),' ').replace(/\s+/g,' ').trim();for(const[r,o,k]of QK)if(r.test(t)){const c=k?classOf(t):-1;if(k&&(c===null||c<0))continue;return{ok:true,k:'data',c,s:'',names:[],part:'',when:'',d:'',d2:'',neg:false,full:false,n:0,a:'',...o}}return null}
// 2. Where a list was cut short she offers the rest. "हाँ" is enough to hear it.
let OFF=null,offNo=0;const YESR=RX(/^(साथी )?(हां|हाँ|जी|जी हां|हां जी|हां हां|ओके|ठीक है|बताओ|सुनाओ|हां बताओ|हां सुनाओ|जी बताओ|जी बताइए|हां बताइए|बताइए|सुनाइए|जरूर|हां जरूर|और बताओ|बिल्कुल)( (बताओ|सुनाओ|बताइए))?$/),NOR=RX(/^(साथी )?(नहीं|ना|नहीं नहीं|रहने दो|अभी नहीं|बाद में|नहीं रहने दो|बस|नहीं चाहिए)$/);
// only what was asked: the one thing she still offers is the rest of a list that she has cut short
const nextOf=(o,x)=>o.f==='focus'&&x&&x.more?[{f:'focus',...(o.c>=0?{c:o.c}:{}),full:true,rest:x.n||3},'बाकी बच्चों के नाम भी सुनाऊँ?']:null;
// after two times "no", not again that day
function offer(o,x){OFF=null;if(!x||!x.t||x.par||offNo>=2||/बताऊँ\?|सुनाऊँ\?|बताइए|कृपया|नहीं मिल|दर्ज नहीं|नहीं बता|नहीं हो पाया|अनुमति|केवल/.test(x.t))return'';const z=nextOf(o,x);if(!z)return'';
 if(/^(focus|improved|top)$/.test(z[0].f)&&!mayAll()&&asker().e)return'';OFF={o:{ok:true,k:'data',c:-1,s:'',names:[],part:'',when:'',d:'',d2:'',neg:false,full:false,n:0,a:'',...z[0]},till:now()+30000};return' '+z[1]}
// the answer to her offer: a question to look up, 'no', or null when it was something else
function offered(q){if(!OFF||now()>OFF.till){OFF=null;return null}const t=norm(q);if(YESR.test(t)){const o=OFF.o;OFF=null;offNo=0;return o}if(NOR.test(t)){OFF=null;offNo++;return'no'}OFF=null;return null}
// 3. A word of feeling that belongs to the number, now and then. Never with something sad, about money or about one child's trouble.
function mood(o,t){const m=t.match(/(\d+) प्रतिशत/),v=m?+m[1]:null;if(o.f==='attendance'&&v!==null)return v>=90?pickV('mg',['वाह! ','क्या बात है! ','बहुत बढ़िया! ']):v<65?pickV('ml',['ज़रा ध्यान देने वाली बात है। ','इसमें सुधार की गुंजाइश है। ']):'';
 if(o.f==='top'&&o.part==='marks'&&!o.neg)return pickV('mt',['सितारों से मिलिए! ','ये रहे हमारे चमकते सितारे! ','']);if(o.f==='improved'&&!o.neg)return pickV('mi',['यह सुनकर अच्छा लगेगा! ','मेहनत रंग लाई है! ','']);if(o.f==='holiday'&&/अवकाश है/.test(t))return pickV('mh',['','आराम का दिन है! ','']);return''}
// 4. Little games and jokes that need no internet help: her own lines, none twice until all were used
const FUN={joke:['एक बच्चे ने कहा, मैम, मैंने होमवर्क किया था, पर कॉपी ने छुट्टी ले ली।','मुझसे किसी ने पूछा, तुम कभी थकती नहीं? मैंने कहा, थकती हूँ, जब बिजली चली जाती है।','गणित की किताब इतनी उदास क्यों रहती है? क्योंकि उसके पास बहुत सारे सवाल हैं।','टीचर ने पूछा, पानी का रासायनिक नाम बताओ। बच्चा बोला, नल खोलकर दिखाऊँ?','एक बच्चा रोज़ देर से आता था। पूछा तो बोला, रास्ते में लिखा है, आगे स्कूल है, धीरे चलें।','मेरी याददाश्त इतनी अच्छी है कि अपना नाम मैं कभी नहीं भूलती। आप ही बार बार याद दिलाते हैं, साथी, साथी।'],
 paheli:[['ऐसी कौन सी चीज़ है जो जितनी बढ़ती है, उतनी कम होती जाती है?','उम्र'],['वह क्या है जिसके दाँत हैं, पर काटती नहीं?','कंघी'],['बिना पैरों के चलती है, बिना रुके चलती है, सबको समय बताती है। कौन?','घड़ी'],['जितना पोंछो, उतना ही गीला होता जाता है। क्या है?','तौलिया'],['दिन में सोता है, रात को चमकता है, कभी पूरा तो कभी आधा। कौन?','चाँद'],['सबके पास होता है, पर इस्तेमाल दूसरे ज़्यादा करते हैं। क्या?','नाम'],['काला हूँ, पर कोयला नहीं। चॉक से मेरी दोस्ती है, हर कक्षा में मिलता हूँ। कौन?','ब्लैकबोर्ड'],['एक डिब्बे में रंग बिरंगे भाई, सब मिलकर करें लिखाई। क्या?','पेंसिल']]};
let RID=null;
function fun(q){const t=norm(q);if(RID&&now()<RID.till){const r=RID;if(t.includes(ST(r.a))){RID=null;return pickV('rok',['बिल्कुल सही! ','वाह, क्या दिमाग है! ','सही पकड़ा! '])+'जवाब है, '+r.a+'। एक और पूछूँ तो कहिए, पहेली सुनाओ।'}if(RX(/नहीं पता|पता नहीं|हार|आप बताओ|तुम बताओ|जवाब|उत्तर|बता दो|बताओ/).test(t)&&wc(t)<7){RID=null;return'जवाब है, '+r.a+'! अगली बार आप ज़रूर बताएँगे।'}if(wc(t)<5&&!RX(/कितन|कौन|कब|क्लास|कक्षा/).test(t)){if(r.n++)
  {RID=null;return'अच्छी कोशिश थी! सही जवाब है, '+r.a+'।'}r.till=now()+40000;return pickV('rno',['पास पहुँच गए, पर यह नहीं। एक बार और सोचिए।','नहीं, थोड़ा और सोचिए। हार मान लें तो कहिए, जवाब बताओ।'])}RID=null}
 if(RX(/चुटकुला|चुटकुले|जोक|हंसाओ|हंसा दो/).test(t)&&wc(t)<8)return pickV('joke',FUN.joke);
 if(RX(/पहेली|पहेलियां|बूझो/).test(t)&&wc(t)<8){const i=+pickV('pah',FUN.paheli.map((_,i)=>String(i)));RID={a:FUN.paheli[i][1],n:0,till:now()+45000};return pickV('pq',['तो सुनिए! ','दिमाग लगाइए! ','यह वाली बूझिए! '])+FUN.paheli[i][0]}return null}
// 5. "my class": the class of the teacher who is asking
function ownClass(){const id=asker().id,F=fx(),t=id&&TL.find(x=>x.id===id),k=t&&F&&F.cls.find(x=>x.ct&&nmz(x.ct)===nmz(t.n));return k?k.so:-1}
