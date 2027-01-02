'use strict';
// ---------------------------------------------------------------- the introduction of the school: for guests, parents, an inspection.
// Every line is made from what SHSP holds today, or from what the admin wrote under "Questions and answers". Nothing is praised that is not written there.
let ABT=null;
const uw=(q,m=.7)=>{const x=QA.length?schoolAnswer(q,m):null;return x&&x.a?x.a:''};
const bn=c=>cn(c).replace(/^कक्षा /,''),medT=()=>{const m=(fx()||{}).med||{},h=+m.Hindi||0,e=+m.English||0;return h&&e?'हिंदी और अंग्रेज़ी, दोनों माध्यम में':e?'अंग्रेज़ी माध्यम में':h?'हिंदी माध्यम में':''};
const clsT=()=>{const a=lowCls(),b=topCls();return a<b?`${cn(a)} से ${cn(b)} तक`:''};
const sizeT=()=>{const F=fx()||{},n=(F.cls||[]).reduce((s,x)=>s+(x.t||0),0),t=(F.staff||[]).length;return n?`${n} विद्यार्थी${t?` और ${t} शिक्षक`:''}`:''};
const facT=()=>uw('स्कूल में क्या क्या सुविधा है').replace(/ ?बाकी जानकारी[^।]*।/,''),admT=()=>uw('एडमिशन कब से शुरू होंगे').split(/(?<=।)/)[0].trim(),timT=()=>uw('स्कूल का समय क्या है');
const HOMET='माता-पिता अपने मोबाइल पर बच्चे की हाज़िरी, अंक, होमवर्क और फीस देख सकते हैं।',PROGT='हर महीने हर बच्चे के व्यवहार और पढ़ाई की प्रगति लिखी जाती है।';
// her lines were written for one school: another school (and the demo) hears its own name and place
const otherS=()=>DEMO||!!FX&&!!FX.name&&!/saraswat|सरस्वती/i.test(FX.name);
function fixN(t){if(typeof t!=='string'||!/सरस्वती हाई स्कूल|पिरझालर|कृष्ण कांत चौहान/.test(t)||typeof FX==='undefined'||!FX||!otherS())return t;const n=String(FX.name_hi||FX.name||'हमारा विद्यालय').trim(),a=String(FX.address||'').trim(),b=bossOf();
 return t.replace(/सरस्वती हाई स्कूल(?! का प्रबंधन)/g,n).replace(/, पिरझालर, ज़िला उज्जैन, मध्य प्रदेश/g,a?', '+a:'').replace(/,? ?(श्री )?कृष्ण कांत चौहान/g,b?' '+b.n:' ऑफिस में पूछ लीजिए, वही')}
const ownN=l=>!Array.isArray(l)||!otherS()?l:l.map(x=>{const s=typeof x==='string'?textOf([x]):x&&x.t;if(typeof s!=='string')return x;const f=fixN(s);return f===s?x:typeof x==='string'?{t:f}:{...x,t:f}});
const jn=l=>l.filter(Boolean).join(' ');
const ABTT={
 short:()=>{const c=clsT(),m=medT(),z=sizeT();return jn([LINES.q_school,c&&`यहाँ ${c}${m?', '+m:''} पढ़ाई होती है।`,z&&`अभी ${z} हैं।`,'और बताऊँ?'])},
 more:()=>jn([facT(),timT(),HOMET,PROGT,admT()]),
 best:()=>{const f=facT(),l=[HOMET,f,PROGT].filter(Boolean),N=['पहली, ','दूसरी, ','तीसरी, ','चौथी, '];return[...l,'मैं खुद, साथी! आप जो पूछें, मैं बता देती हूँ।'].map((x,i)=>N[i]+x).join(' ')},
 why:()=>jn(['यह फ़ैसला आपका है, मैं इतना बता सकती हूँ कि यहाँ क्या मिलेगा।',clsT()&&`एक ही जगह ${clsT()} की पढ़ाई।`,facT(),HOMET,'एक बार स्कूल देख लीजिए, और यहाँ पढ़ने वाले किसी बच्चे के माता-पिता से भी पूछ लीजिए।',admT()]),
 full:()=>{const F=fx()||{},C=F.cls||[],b=C.reduce((s,x)=>s+(x.b||0),0),g=C.reduce((s,x)=>s+(x.g||0),0),m=F.med||{},n=C.filter(x=>x.t).length;return jn([LINES.q_school,F.udise&&`यू डाइस कोड है, ${digT(F.udise)}।`,n&&`कुल ${n} कक्षाएँ हैं, ${clsT()}।`,sizeT()&&`${sizeT()} हैं।`,b+g&&b+g===C.reduce((s,x)=>s+(x.t||0),0)&&`इनमें ${b} छात्र और ${g} छात्राएँ हैं।`,m.Hindi&&m.English&&`हिंदी माध्यम में ${m.Hindi}, अंग्रेज़ी माध्यम में ${m.English}।`,facT(),timT()])}};
const digT=x=>String(x).replace(/\D/g,'').split('').join(' ');
// guests: a name is said only when a teacher whose face she knows asks for it
function welT(t){const S=SCHN(),m=t.match(RX(/^(?:अब |चलो |साथी |जी |प्लीज )*(.{2,60}?) (?:का|की|के लिए) (?:हार्दिक |थोडा |अच्छे से )?(?:स्वागत|वेलकम)/));let w=m&&!noTeacher()?m[1].replace(RX(/^(?:आज |हमारे |अपने |इन |यहां |सब |सभी )+/),'').trim():'';if(RX(/^(मेहमान|मेहमानों|गेस्ट|सबका|सब|इनका|उनका|अतिथि|अतिथियों|पेरेंट्स|पालकों|अभिभावकों|माता पिता)$/).test(w)||wc(w)>6)w='';
 const P=RX(/(पेरेंट्स|पैरेंट्स|पालक|पालकों|अभिभावक|अभिभावकों|माता पिता)/).test(t);return jn([`आदरणीय ${w?w+(RX(/(जी|साहब|सर|मैडम|महोदय|महोदया)$/).test(w)?'':' जी'):P?'अभिभावकगण':'अतिथिगण'}, ${S} में आपका हार्दिक स्वागत है।`,'आज आप हमारे बीच आए, यह यहाँ के सभी विद्यार्थियों और शिक्षकों के लिए खुशी की बात है।','आपका समय यहाँ अच्छा बीते, यही हमारी कामना है। धन्यवाद।'])}
const SCHN=()=>((fx()||{}).name_hi||'हमारे विद्यालय').trim();
const ABW='(?:स्कूल|विद्यालय|शाला|यहां)',ABX=[
 ['wel',/(स्वागत|वेलकम) (करो|कीजिए|करिए|कर दो|करना|भाषण|बोलो)|स्वागत भाषण|(मेहमान|अतिथि|गेस्ट) (आए|आ गए|आये)( \S+){0,2}$/],
 ['udise',/(यूडाइस|यू डाइस|यूडाइज|यू डाइज|udise|डाइस कोड)/],
 ['why',new RegExp(`(क्यों|किसलिए)( \\S+){0,3} (एडमिशन|प्रवेश|दाखिला|भर्ती|पढाए|पढाऊं|पढाएं|भेजे|भेजें|भेजूं|डाले|डालें|डालूं)|(एडमिशन|प्रवेश|दाखिला)( \\S+){0,2} क्यों|${ABW}( \\S+){0,3} (क्यों चुने|क्यों चुनें|क्या फायदा|फायदा क्या)`)],
 ['best',new RegExp(`${ABW}( \\S+){0,4} (खास|खासियत|विशेषता|विशेषताएं|विशेष|अलग|अच्छाई|अच्छाइयां|खूबी|खूबियां)|(खास|खासियत|विशेषता|खूबी|अलग)( \\S+){0,4} ${ABW}`)],
 ['full',new RegExp(`${ABW}( \\S+){0,2} (पूरी|सारी|कंप्लीट|पूरा|विस्तार से|सब)( \\S+){0,2} (जानकारी|परिचय|डिटेल|डिटेल्स|बताओ|बताइए)|(पूरी|सारी|कंप्लीट|पूरा) (जानकारी|परिचय|डिटेल)( \\S+){0,3} ${ABW}|(निरीक्षण|इंस्पेक्शन|जांच)( \\S+){0,4} ${ABW}( \\S+){0,2} (जानकारी|परिचय|रिपोर्ट)`)],
 ['short',new RegExp(`${ABW} (के|का|की) (बारे में|बारे मे|परिचय|इंट्रो|इंट्रोडक्शन|जानकारी|डिटेल|डिटेल्स)|(परिचय|इंट्रो|इंट्रोडक्शन)( \\S+){0,2} ${ABW}|^(ये|यह|इस|यहां) (कैसा|कौन सा) (स्कूल|विद्यालय) है|${ABW} कैसा है बताओ`)]];
// her own questions about one thing (fees, a child, a class, leave) are not about the whole school
const ABNO=/(फीस|छुट्टी|अवकाश|हाजिरी|उपस्थिति|अनुपस्थित|शिकायत|बस |टीचर|शिक्षक|मैडम|प्रिंसिपल|प्रधानाचार्य|होमवर्क|परीक्षा|टेस्ट|लिखो|भेजो|याद|समय|टाइम|बजे|पता|एड्रेस|फोन|नंबर|सॉफ्टवेयर|सुविधा)/;
function abtQ(q){if(lang(q)==='en')return abtEn(q);const t=TCLEAN(q),n=wc(t),A=(k,a)=>{ABT={k,at:now()};return{...BASE(),f:'maker',a}};if(!t||n>14||!fx())return null;
 if(ABT&&ABT.k==='short'&&now()-ABT.at<30000){if(NOR.test(norm(q))){ABT=null;return{...BASE(),f:'maker',a:'ठीक है, जब चाहें पूछ लीजिए।'}}if(YESR.test(norm(q)))return A('more',ABTT.more())}
 if(ABT&&now()-ABT.at<60000&&RX(/^(जी |हां |हाँ )?(और|और बताओ|और बताइए|और कुछ|थोडा और|थोडा और बताओ|विस्तार से|विस्तार से बताओ|विस्तार से बताइए|आगे|आगे बताओ|आगे बताइए|डिटेल में बताओ|और क्या)$/).test(t)){const k=ABT.k;if(k==='more'||k==='full'){ABT=null;return{...BASE(),f:'maker',a:'इतना ही मुझे पता है। बाकी ऑफिस में पूछ लीजिए, या चलकर स्कूल देख लीजिए।'}}return A(k==='short'||k==='best'||k==='why'?'more':'short',ABTT[k==='wel'?'short':'more']())}
 if(ABT&&now()-ABT.at>=60000)ABT=null;
 for(const[k,r]of ABX)if(RX(r).test(t)){if(k==='wel')return{...BASE(),f:'maker',a:welT(t)};const F=fx();if(k==='udise')return{...BASE(),f:'maker',a:F.udise?`विद्यालय का यू डाइस कोड है, ${digT(F.udise)}।`:'यू डाइस कोड एस एच एस पी में दर्ज नहीं है।'};if(RX(ABNO).test(t)||parse(q).cs.length)return null;return A(k,ABTT[k]())}
 return null}
const ENC=['Pre Nursery','Nursery','L K G','U K G'],enc=c=>c<4?ENC[c]:'Class '+(c-3);
function abtEn(q){const t=' '+String(q).toLowerCase().replace(/[^a-z ]/g,' ').replace(/\s+/g,' ').trim()+' ',F=fx();if(!F||t.length>90)return null;const A=a=>({...BASE(),f:'maker',a}),n=(F.cls||[]).reduce((s,x)=>s+(x.t||0),0),k=(F.staff||[]).length,S=String(F.name||'our school').toLowerCase().replace(/\b\w/g,x=>x.toUpperCase()),m=F.med||{};
 if(/ (welcome|greet) (the |our |my |these )?(guest|guests|visitor|visitors|parents|everyone)/.test(t))return A(`Respected guests, a very warm welcome to ${S}. We are happy to have you with us today. We hope you enjoy your time here. Thank you.`);
 if(/ (about|introduce|introduction of|introduction to) (your|the|this|our|my) school /.test(t)||/ why (should|join|choose) .{0,40}school /.test(t))return A(`This is ${S}, in ${String(F.address||'').split(',')[0].trim()||'our village'}. We teach from ${enc(lowCls())} to ${enc(topCls())}${m.Hindi&&m.English?', in Hindi and English medium':m.English?', in English medium':''}. ${n?`We have ${n} students${k?` and ${k} teachers`:''}. `:''}Parents can see attendance, marks, homework and fees on their phone.`);return null}
