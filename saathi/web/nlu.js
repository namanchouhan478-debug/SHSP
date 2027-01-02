'use strict';
// ---------------------------------------------------------------- her own understanding, without the AI: fast, and also without internet
// A sentence is cut into known pieces (class, test, subject, day, and words with a meaning). Only when EVERY word has found its place is it answered here; otherwise the AI looks at it.
// Hindi, Hinglish and English (also English that the phone has written in Hindi letters).
const AL=x=>'(?:'+x+')',WB='(?<=^| )',WE='(?= |$)',RXM=new Map(),rxw=x=>{let r=RXM.get(x);if(!r)RXM.set(x,r=new RegExp(ST(WB+AL(x)+WE),'g'));return r},hasw=(x,t)=>new RegExp(rxw(x).source).test(t);
const CNUM=['','1|एक|वन|one','2|दो|टू|two','3|तीन|थ्री|three','4|चार|फोर|four','5|पांच|पाँच|फाइव|five','6|छह|छः|छे|छ|सिक्स|six','7|सात|सेवन|seven','8|आठ|एट|एठ|eight','9|नौ|नाइन|nine','10|दस|टेन|ten'];
const CORD=['','1st|पहली|पहिली|फर्स्ट|first','2nd|दूसरी|सेकंड|सेकेंड|second','3rd|तीसरी|थर्ड|third','4th|चौथी|फोर्थ|fourth','5th|पांचवीं|पांचवी|पाँचवीं|पाँचवी|फिफ्थ|fifth','6th|छठी|छठवीं|छठवी|छटी|सिक्स्थ|sixth','7th|सातवीं|सातवी|सेवंथ|seventh','8th|आठवीं|आठवी|एट्थ|eighth','9th|नौवीं|नौवी|नवीं|नवमी|नाइंथ|नाइन्थ|ninth','10th|दसवीं|दसवी|टेंथ|टेन्थ|tenth'];
const CWD='कक्षा|क्लास|क्लासेस|class|standard',LOWC=['प्री ?नर्सरी|प्रीनर्सरी|pre ?nursery|pre नर्सरी','नर्सरी|nursery','एल ?के ?जी|एलकेजी|lkg|l k g','यू ?के ?जी|यूकेजी|ukg|u k g'];
const TWD='टेस्ट|टेक्स्ट|टैस्ट|यूनिट टेस्ट|test|text|परीक्षा|एग्जाम|एक्जाम',TN=['','1|एक|वन|one','2|दो|टू|two','3|तीन|थ्री|three','4|चार|फोर|four'],TO=['','1st|पहला|पहले|पहली|फर्स्ट|first','2nd|दूसरा|दूसरे|दूसरी|सेकंड|सेकेंड|second','3rd|तीसरा|तीसरे|तीसरी|थर्ड|third','4th|चौथा|चौथे|चौथी|फोर्थ|fourth'];
const MONW=['जनवरी|january','फरवरी|february','मार्च|march','अप्रैल|april','मई|may','जून|june','जुलाई|july','अगस्त|august','सितंबर|सितम्बर|september','अक्टूबर|अक्तूबर|october','नवंबर|नवम्बर|november','दिसंबर|दिसम्बर|december'],WDW=['रविवार|संडे|इतवार|sunday','सोमवार|मंडे|monday','मंगलवार|ट्यूसडे|tuesday','बुधवार|वेडनेसडे|wednesday','गुरुवार|थर्सडे|thursday','शुक्रवार|फ्राइडे|friday','शनिवार|सैटरडे|saturday'];
// words with a meaning. The longer ones stand first.
const TGS=[
 ['DOB','डेट ऑफ बर्थ|डेट ऑफ़ बर्थ|बर्थ डेट|जन्म ?(?:तारीख|तिथि|दिनांक|की तारीख)|(?:जन्मदिन|जन्म दिन|बर्थडे|बर्थ डे) कब|जन्म कब|कब (?:पैदा|जन्म)|date of birth|birth date'],
 ['MOTH','मम्मी|मम्मीजी|माता ?(?:जी)?|माताजी|मां|माँ|मदर|mother|mothers|mummy'],
 ['PROG','(?:मंथली|मासिक|monthly) ?(?:प्रोग्रेस|प्रगति|रिपोर्ट|progress|report)|प्रोग्रेस(?: रिपोर्ट)?|मासिक प्रगति|progress'],
 ['WHY','क्यों|क्यूं|किसलिए|किस लिए|किस वजह से|किस कारण|वजह|why'],
 ['NOTW','(?:सही से |ठीक से |अच्छे से )?काम नहीं (?:कर रहे|कर रहा|कर रही|करते|करता|करती|किया|हुआ)'],
 ['DONE','कंप्लीट|कम्प्लीट|पूरा हो गया|पूरा हो चुका|पूरा कर दिया|पूरा किया|complete|completed'],
 ['TYPE','किस (?:टाइप|तरह|प्रकार|बात) की|कैसी कैसी|कौन कौन सी तरह की|what kind of|what type of'],
 ['IMPR','सुधार की (?:जरूरत|आवश्यकता)|सुधारने की जरूरत|(?:ज्यादा |खास )?ध्यान (?:की|देने की) जरूरत|needs? improvement'],
 ['BYE','थैंक यू|थैंक्स|धन्यवाद|शुक्रिया|thank you'],
 ['CLS','(?:किस|कौन सी|कौनसी|कौन से) (?:कक्षा|क्लास)|which class'],
 ['CT','(?:क्लास|कक्षा) ?(?:टीचर|शिक्षक|शिक्षिका|अध्यापक)|class teacher'],
 ['ROLL','रोल ?नंबर|रोल ?नम्बर|roll ?number|roll ?no'],['PHN','(?:फोन|मोबाइल|मोबाईल|कांटेक्ट|कॉन्टैक्ट|phone|mobile) ?(?:नंबर|नम्बर|number)?'],
 ['NOTC','(?:नहीं|नही|नई) (?:आए|आये|आया|आई|आयी)|(?:नहीं|नही) आ (?:रहे|रहा|रही)|एब्सेंट|अब्सेंट|एबसेंट|अनुपस्थित|गैरहाजिर|छुट्टी पर|absent|(?:did not|didnt|not) (?:come|came)|not present'],
 ['LATE','देर से(?: (?:आए|आये|आया|आई|आते|आता|आती|पहुंचे))?|लेट(?: (?:आए|आये|आया|आई|आते|आता|आती))?|late'],
 ['ATT','उपस्थिति|अटेंडेंस|अटेंडेस|अटैंडेंस|हाजिरी|हाज़री|attendance'],['COME','स्कूल (?:आए|आये|आया|आई)|आ (?:गए|गई|गया|चुके|चुकी)|पहुंच (?:गए|गई)|आए|आये|आया|आई|आयी|आईं|आयीं|उपस्थित|प्रेजेंट|प्रेज़ेंट|मौजूद|present|came|come|केम|कम टुडे'],
 ['PCT','प्रतिशत|परसेंट|पर्सेंट|परसेंटेज|percent|percentage'],
 ['DAYS','कितने दिन|how many days'],
 ['HOW','कैसा|कैसी|कैसे|how is|हाउ इज'],
 ['MANY','कितने|कितना|कितनी|कितनों|संख्या|गिनती|टोटल|कुल|हाउ मेनी|हाउ मैनी|हाउ मच|how many|how much|total|number of|what is the strength'],
 ['BOY','लड़के|लड़कों|बॉयज|boys|boy'],['GIRL','लड़कियां|लड़कियाँ|लड़कियों|लड़की|गर्ल्स|girls|girl'],
 ['KID','बच्चे|बच्चों|बच्चा|विद्यार्थी|विद्यार्थियों|स्टूडेंट|स्टूडेंट्स|छात्र|छात्रों|चिल्ड्रन|students|student|children|kids'],
 ['TCH','टीचर|टीचर्स|टीचरों|शिक्षक|शिक्षकों|मैडम|मेडम|मैम|सर|स्टाफ|अध्यापक|teacher|teachers|staff|sir|madam'],
 ['TEA','पढ़ाते|पढ़ाता|पढ़ाती|teaches|teach|टीचेस'],['READ','पढ़ते|पढ़ता|पढ़ती|पढ़ रहा|पढ़ रही|पढ़ाई|पढ़ने|studies|study'],
 ['WHO','किसी का|किसी की|किसी के|किसी को|किसी|कौन कौन से|कौन कौन सी|कौन कौन सा|कौन कौन|कौन से|कौन सी|कौन सा|कौनसे|कौनसी|कौनसा|कौन|किस किसने|किस किसकी|किस किस|किसके|किसकी|किसका|किसको|किसे|किन्हें|किसने|किनके|किनकी|किन|किस|who|whose|which|हू|who is|who are|who has|who have'],
 ['NAME','नाम|names|name|नेम'],
 ['MARK','नंबर|नम्बर|अंक|मार्क्स|मार्क|स्कोर|marks|mark|score'],['RES','रिजल्ट|रिज़ल्ट|परिणाम|result|results'],
 ['PASS','पास|उत्तीर्ण|pass|passed'],['FAIL','फेल|अनुत्तीर्ण|fail|failed'],['AVG','औसत|एवरेज|average'],
 ['FEE','फीस|फ़ीस|शुल्क|fees|fee'],['DUE','बाकी|बकाया|पेंडिंग|बची|बचा|ड्यू|pending|due|remaining|left|balance'],['GOT','जमा|कलेक्शन|collected|received|paid|deposited|collection'],
 ['GOOD','तारीफ|तारीफें|तारीफों|अच्छे काम|शाबाशी|praise|good work'],['CMP','शिकायत|शिकायतें|शिकायतों|कंप्लेंट|कंप्लेंट्स|कम्प्लेंट|कंप्लेन|complaint|complaints'],
 ['HOL','छुट्टी|छुट्टियां|अवकाश|हॉलिडे|holiday|holidays'],['OPN','खुलेगा|खुलेंगे|खुला|खुली|खुल रहा|लगेगा|open|opens|reopen|ओपन'],['WHEN','कब|when|वेन'],['NEXT','अगली|अगला|next|नेक्स्ट'],
 ['TOP','टॉपर|टॉपर्स|टॉप|topper|toppers|first rank'],['MOST','सबसे (?:ज्यादा|अधिक|अच्छी|अच्छा|अच्छे|आगे|बढ़िया|ऊपर|होशियार|तेज)|हाईएस्ट|highest|most|maximum|best'],['LEAST','सबसे (?:कम|खराब|पीछे|नीचे|कमजोर)|(?:बहुत|काफी) कम|लोएस्ट|lowest|least|worst'],
 ['BDAY','जन्मदिन|जन्म दिन|बर्थडे|बर्थ डे|birthday|birthdays'],['MY','मेरा|मेरे|मेरी|my|माय'],['WORK','काम|टास्क|कार्य|work|task'],
 ['ABOUT','के बारे में|के बारे मे|about|अबाउट'],['HAAL','हाल चाल|हालचाल|कंडीशन|स्थिति|हालत|condition|हाल|समरी|सारांश|summary|रिपोर्ट|report'],
 ['FATH','पिता|पिताजी|पापा|फादर|father|fathers'],['BUS','बस|bus'],['WEAK','कमजोर|कमज़ोर|वीक|weak|weakest'],['SUBW','विषय|विषयों|सब्जेक्ट|subject|subjects'],
 ['EVE','शाम की|दिन भर की|evening'],['RISK','खतरे में|खतरे|खतरा|रिस्क|ड्रॉप ?आउट|risk|at risk'],['CALL','(?:कॉल|फोन)(?: करना| करनी| करूं| लगाना| लगाऊं)?|call'],['HIS','उसकी|उसका|उसके|उसको|उसने|उस|वह|वो|इसकी|इसका|इसके|इसको|इनकी|इनका|उनकी|उनका|उनके|his|her|him|she|he|its'],
 ['AND','और|तथा|and|ऐंड|एंड|also'],['SCH','(?:हमारे |अपने |पूरे |our |the )?(?:स्कूल|विद्यालय|school)'],
 ['TIME','कितने बजे|what time'],['MED','मीडियम|माध्यम|medium'],['NEWA','नए (?:एडमिशन|प्रवेश)|नये (?:एडमिशन|प्रवेश)|new admissions?'],['PRNC','प्रिंसिपल|प्रधानाचार्य|प्रधानाध्यापक|principal'],
].map(([t,x])=>[t,rxw(x)]);
// words that carry nothing by themselves
const SEN={socialscience:'social science|sst',science:'science',maths:'maths|math|mathematics',hindi:'hindi',english:'english',sanskrit:'sanskrit',computer:'computer'};
const FILL=rxw('है|हैं|था|थे|थी|थीं|हो|हुआ|हुई|हुए|होगा|होगी|होंगे|रहेगी|रहेगा|का|की|के|को|में|मे|से|ने|पर|तो|ही|भी|जी|बताओ|बताइए|बताइये|बता दो|बता दीजिए|बता|बताना|सुनाओ|सुनाइए|दिखाओ|क्या|गया|गए|गई|मिले|मिला|मिली|लाए|लाया|लाई|प्लीज|ज़रा|जरा|लिए|आते|आता|आती|अभी तक|अभी|अब|मुझे|हमें|हमारे|हमारी|हमारा|सुनो|यार|वाले|वाला|वाली|तक|रहा|रहे|रही|चल|सब|सारे|सभी|चाहिए|इस साल|साल|सत्र|टोटल|पूरी|डिटेल|विस्तार|और क्या (?:जानते|जानती) (?:हो|हैं)|क्या (?:जानते|जानती) (?:हो|हैं)|जानकारी|कर|लिखी|लिखे|लिखीं|वहां|यहां|पूरे|पूरा|कोई|कुछ|is|are|was|were|the|a|an|of|in|on|for|to|do|does|did|have|has|had|please|tell|me|what|whats|there|we|our|got|get|give|show|this year|इज|आर|द|ऑफ|इन|फॉर|प्लीस|टेल|मी|व्हाट|वॉट|हैव|हैज|देयर|वाज|डिड');
// never a child's name
const NONAME=rxw('किताब|कॉपी|दोस्त|मोबाइल|गाना|कविता|कहानी|चुटकुला|पहेली|मौसम|बारिश|सरकार|भारत|देश|गांव|शहर|मंत्री|राष्ट्रपति|प्रधानमंत्री|मुख्यमंत्री|मतलब|अर्थ|नहीं|मत|क्यों|कैसे|कहां|कहाँ|किधर|लिखो|भेजो|भेज|लिख|याद|मैसेज|संदेश|बोलो|बोल|करो|करना|करूं|दो|देना|दीजिए|लो|लेना|मैं|मैंने|आप|आपको|आपका|तुम|तुम्हारा|साथी|पहले|बाद|पिछले|पिछली|आखिरी|लास्ट|ज्यादा|कम|अच्छा|अच्छी|बुरा|लगातार|ध्यान|मासिक|प्रगति|प्रोग्रेस|मंथली|पेपर|कागज|कागजात|डॉक्यूमेंट|टीसी|आधार|आरटीई|मीटिंग|वेतन|सैलरी|पैसे|पैसा|रुपये|घर|पानी|खाना|बिजली|समय|टाइम|तारीख|दिन|हफ्ते|महीने|why|how|where|write|send|remember|remind|message|weather|book|song|story|joke|money|salary|meeting|not|no|you|your|i|my|can|will|should|would|could|if|than|then');
// ---- spoken Hindi name -> the letters of the school register
const KL={'क':'k','ख':'kh','ग':'g','घ':'gh','ङ':'n','च':'ch','छ':'chh','ज':'j','झ':'jh','ञ':'n','ट':'t','ठ':'th','ड':'d','ढ':'dh','ण':'n','त':'t','थ':'th','द':'d','ध':'dh','न':'n','प':'p','फ':'f','ब':'b','भ':'bh','म':'m','य':'y','र':'r','ल':'l','व':'v','श':'sh','ष':'sh','स':'s','ह':'h','ळ':'l'},ML={'ा':'a','ि':'i','ी':'i','ु':'u','ू':'u','ृ':'ri','े':'e','ै':'ai','ो':'o','ौ':'au','ॉ':'o','ॅ':'e'},VL2={'अ':'a','आ':'aa','इ':'i','ई':'i','उ':'u','ऊ':'u','ऋ':'ri','ए':'e','ऐ':'ai','ओ':'o','औ':'au','ऑ':'o'};
function lat2(w,keepA){w=ST(w).replace(/ज्ञ/g,'ग्य').replace(/क्ष/g,'क्श');if(/^[a-z]+$/i.test(w))return w.toLowerCase();const U=[];for(const ch of w){if(KL[ch])U.push({c:KL[ch],v:'a',s:1});else if(ML[ch]&&U.length)U[U.length-1].v=ML[ch],U[U.length-1].s=0;else if(ch==='्'&&U.length)U[U.length-1].v='',U[U.length-1].s=0;else if(VL2[ch])U.push({c:'',v:VL2[ch],s:0});else if((ch==='ं'||ch==='ँ')&&U.length)U[U.length-1].n='n'}
 const n=U.length;if(n>1&&U[n-1].s)U[n-1].v='';if(!keepA)for(let i=n-2;i>0;i--)if(U[i].s&&U[i].v&&(U[i-1].v||U[i-1].n)&&U[i+1].c&&U[i+1].v&&!U[i].n)U[i].v='';
 return U.map((u,i)=>u.c+u.v+(u.n?(U[i+1]&&/^[pbm]/.test(U[i+1].c)?'m':'n'):'')).join('').replace(/^aa/,'aa').replace(/chchh/g,'chchh')}
const latName=w=>{const a=w.split(' ').map(x=>lat2(x)).join(' '),b=w.split(' ').map(x=>lat2(x,true)).join(' ');return uniq([a,b,a.replace(/aa/g,'a'),a.replace(/v/g,'w')]).filter(Boolean).slice(0,4)};
// ---- the sentence as pieces
function parse(q){let t=(lang(q)==='en'&&more1(q)?toEng(q):norm(q)).replace(WAKE,' ').replace(/[-–.:]/g,' ').replace(/\s+/g,' ').trim();const g={q:t,tags:new Set(),c:-1,cs:[],ci:{},e:'',s:'',d:'',d2:'',fut:'',left:'',nm:'',tpl:''};let T2=t;
 const today1=new Date().toLocaleDateString('en-CA'),eat=(re,tag,fn,slot)=>{let hit=false;t=t.replace(re,(...m)=>{if(fn&&fn(m)===false)return m[0];hit=true;return' ~ '});if(hit){g.tags.add(tag);if(slot)T2=T2.replace(re,(...m)=>' {'+slot+'} ')}return hit};
 // tests before classes: "3rd test" is no class
 if(!eat(rxw('(?:अर्ध ?वार्षिक|हाफ ?ईयरली|हाफ ?इयरली|छमाही|half ?yearly)(?: (?:'+TWD+'))?'),'E',()=>{g.e='half'},'E')&&!eat(rxw('(?:वार्षिक|एनुअल|फाइनल|annual|final)(?: (?:'+TWD+'))?'),'E',()=>{g.e='annual'},'E')){for(let i=1;i<5&&!g.e;i++){if(eat(rxw(`(?:${TWD})(?: नंबर| नं| number)? ?(?:${TN[i]})`),'E',()=>{g.e='test'+i},'E'))break;if(eat(rxw(`(?:${TO[i]})(?: वाले| वाला)? ?(?:${TWD})`),'E',()=>{g.e='test'+i},'E'))break}
  if(!g.e)eat(rxw(`(?:सभी|सारे|हर|सब|all)(?: the)? (?:${TWD}|टेस्टों|tests|exams)`),'E',()=>{g.e='all'},'E')||eat(rxw(`(?:पिछले|पिछली|आखिरी|लास्ट|last|latest) (?:${TWD})`),'E',()=>{g.e='last'},'E')}
 // "class teacher" is no class
 eat(TGS.find(x=>x[0]==='CT')[1],'CT');
 const cl=(i,re)=>eat(re,'C',()=>{if(!g.cs.includes(i)){g.cs.push(i);g.ci[i]=g.q.search(new RegExp(re.source))}},'C');
 for(let i=10;i;i--){cl(i+3,rxw(`(?:${CWD}) ?(?:${CNUM[i]}|${CORD[i]})(?: (?:${CWD}))?`));cl(i+3,rxw(`(?:${CORD[i]}|${i} ?(?:वीं|वी|th|st|nd|rd))(?: (?:${CWD}))?`));cl(i+3,rxw(`(?:${CNUM[i]}) (?:${CWD})`))}
 LOWC.forEach((x,i)=>{if(i!==1)cl(i,rxw(`(?:(?:${CWD}) )?(?:${x})(?: (?:${CWD}))?`))});cl(1,rxw(`(?:(?:${CWD}) )?(?:${LOWC[1]})(?: (?:${CWD}))?`));
 if(g.cs.length){g.cs.sort((a,b)=>g.ci[a]-g.ci[b]);g.c=g.cs[0]}
 // days
 const D=(re,a,b)=>eat(rxw(re),'D',()=>{g.d=a;if(b)g.d2=b},'D');const wk=new Date(today1+'T12:00:00').getDay()||7;
 D('आज|टुडे|today',today1)||D('इस (?:महीने|मंथ)|this month',today1.slice(0,8)+'01',today1);if(!g.d){const p=new Date(today1+'T12:00:00');p.setDate(0);const pe=p.toLocaleDateString('en-CA');D('(?:पिछले|लास्ट|last) (?:महीने|मंथ|month)',pe.slice(0,8)+'01',pe)||D('इस (?:हफ्ते|सप्ताह|वीक)|this week',plusD(today1,1-wk),today1)||D('(?:पिछले|लास्ट|last) (?:हफ्ते|सप्ताह|वीक|week)',plusD(today1,-6-wk),plusD(today1,-wk))}
 if(!g.d)eat(rxw('कल|yesterday|येस्टरडे'),'D',()=>{g.d=plusD(today1,-1);g.fut=plusD(today1,1)},'D')||eat(rxw('tomorrow|टुमारो'),'D',()=>{g.d=g.fut=plusD(today1,1)},'D')||eat(rxw('परसों'),'D',()=>{g.d=plusD(today1,-2);g.fut=plusD(today1,2)},'D');
 if(!g.d)MONW.forEach((x,i)=>{if(g.d)return;const Y=+today1.slice(0,4),M=+today1.slice(5,7)-1;
  eat(rxw(`(\\d{1,2})(?: तारीख)? (?:${x})`),'D',m=>{const n=+m[1];if(n<1||n>31)return false;const mk=y=>`${y}-${String(i+1).padStart(2,'0')}-${String(n).padStart(2,'0')}`;g.d=mk(i>M?Y-1:Y);if(g.d>today1)g.d=mk(+g.d.slice(0,4)-1);g.fut=mk(Y)>=today1?mk(Y):mk(Y+1)},'D')||
  eat(rxw(`(?:${x})(?: (?:महीने|month))?`),'D',()=>{const y=i>M?Y-1:Y;g.d=`${y}-${String(i+1).padStart(2,'0')}-01`;const e=plusD(new Date(y,i+1,1,12).toLocaleDateString('en-CA'),-1);g.d2=e>today1?today1:e},'D')});
 if(!g.d)eat(rxw('(?:इस महीने की )?(\\d{1,2})(?:वीं|th)? (?:तारीख|डेट)'),'D',m=>{const n=+m[1];if(n<1||n>31)return false;const Y=+today1.slice(0,4),M=+today1.slice(5,7)-1,mk=k=>{const x=new Date(Y,M+k,n,12);return x.getDate()===n?x.toLocaleDateString('en-CA'):''};const back=[0,-1,-2].map(mk).filter(x=>x&&x<=today1)[0],fw=[0,1,2].map(mk).filter(x=>x&&x>=today1)[0];g.d=back||'';g.fut=fw||'';return!!back},'D');
 if(!g.d)WDW.forEach((x,i)=>{if(!g.d)eat(rxw(x),'D',()=>{const w=new Date(today1+'T12:00:00').getDay();g.d=plusD(today1,-(((w-i+7)%7)||7));g.fut=plusD(today1,((i-w+7)%7)||7)},'D')});
 // words
 for(const[tag,re]of TGS){if(tag==='SUBW'||tag==='MED')continue;eat(re,tag)}
 for(const[k,x]of SUBJ)if(!g.s&&eat(rxw('(?:'+(SEN[k]?SEN[k]+'|':'')+x+')\\S*'),'S',()=>{g.s=k},'S'))break;
 eat(TGS.find(x=>x[0]==='SUBW')[1],'SUBW');eat(TGS.find(x=>x[0]==='MED')[1],'MED');
 if(new RegExp(NONAME.source).test(t))g.bad=true;
 t=t.replace(FILL,' ');g.left=t.replace(/~/g,' ').replace(/\s+/g,' ').trim();
 // what is left is a name only if it stands together, has one to three words and only letters
 if(g.left&&!g.bad){const P3=t.split('~').map(x=>x.trim()).filter(Boolean);if(P3.length===1&&P3[0].split(' ').length<4&&/^[a-z\u0900-\u097f ]+$/.test(P3[0])&&!/^.$/.test(P3[0]))g.nm=P3[0]}
 g.tpl0=T2.replace(/\s+/g,' ').trim();if(g.nm)T2=(' '+T2+' ').replace(' '+g.nm+' ',' {N} ');g.tpl=T2.replace(/\s+/g,' ').trim();return g}
const BASE=()=>({ok:true,k:'data',loc:1,c:-1,s:'',names:[],part:'',when:'',d:'',d2:'',neg:false,full:false,n:0,a:''});
// [what, needed, allowed, extra]. All the tags of the sentence must be among them.
const LR=[
 ['attendance','MANY KID D','C SCH COME'],['attendance','MANY D','C SCH'],['count','MANY BOY','GIRL SCH C KID READ AND'],['count','MANY GIRL','BOY SCH C KID READ AND'],['count','MANY KID','SCH C READ'],
 ['attendance','MANY NOTC','D C SCH KID PCT'],['attendance','MANY COME','D C SCH KID PCT'],['attendance','ATT','D C SCH MANY PCT KID'],
 ['absent','WHO NOTC','D C SCH KID NAME'],['absent','NAME NOTC','D C SCH KID WHO'],
 ['staff','LATE WHO','D TCH SCH NAME',{part:'late'}],['staff','LATE TCH','D WHO SCH NAME MANY',{part:'late'}],['staff','LATE D','WHO TCH SCH',{part:'late'}],['staff','TCH NOTC','D WHO MANY NAME SCH',{neg:true}],['staff','TCH COME','D WHO MANY NAME SCH'],
 ['teacher_count','MANY TCH','SCH TEA'],['teacher_list','TCH NAME','SCH WHO TEA'],['teacher_list','TCH WHO TEA','SCH NAME'],['teacher_list','TCH WHO SCH','NAME'],['teaches','TEA SUBW','TCH WHO'],
 ['class_teacher','CT C','WHO NAME'],['teaches','TEA S','WHO C TCH'],['teaches','TEA C','WHO TCH S'],
 ['fees_total','FEE DUE','MANY SCH C KID'],['fees_got','FEE GOT','MANY D SCH'],['fees_got','FEE COME','MANY D SCH'],['class_fee','FEE C','MANY'],
 ['top','MOST FEE DUE WHO','C KID',{part:'fees'}],['top','MOST CMP WHO','C KID D COME',{part:'complaints'}],['top','MOST CMP KID','C WHO D COME',{part:'complaints'}],['top','MOST MARK WHO','C KID E S COME SCH',{part:'marks'}],['top','TOP','C WHO E SCH KID NAME',{part:'marks'}],['top','MOST KID WHO SCH','C E',{part:'marks'}],['top','MOST KID WHO','C E',{part:'marks'}],['top','LEAST ATT WHO','C KID D',{part:'attendance',neg:true}],['top','MOST ATT WHO','C KID D',{part:'attendance'}],['top','LEAST COME WHO','C KID D SCH',{part:'attendance',neg:true}],['top','MOST COME WHO','C KID D',{part:'attendance'}],
 ['top_class','MOST KID CLS D','COME',{part:'attendance'}],['biggest','MOST KID CLS','SCH'],['biggest','LEAST KID CLS','SCH',{neg:true}],['top_class','MOST ATT CLS','D',{part:'attendance'}],['top_class','LEAST ATT CLS','D',{part:'attendance',neg:true}],['top_class','MOST RES CLS','E',{part:'marks'}],['top_class','LEAST RES CLS','E',{part:'marks',neg:true}],['top_class','MOST CMP CLS','D',{part:'complaints'}],
 ['complaints','CMP MANY','D C SCH GOOD COME'],['complaints','GOOD MANY','D C SCH'],['comp_kinds','TYPE CMP','C WHO SCH MOST COME HIS'],['comp_kinds','MOST TYPE CMP','C WHO SCH COME'],['top_teacher','MOST CMP TCH','WHO D HIS SCH',{part:'complaints'}],['top_teacher','MOST WORK TCH','WHO D SCH',{part:'best'}],['top_teacher','MOST WORK WHO','D SCH TCH',{part:'best'}],['top_teacher','MOST TCH TEA','WHO SCH',{part:'best'}],['top_teacher','MOST TCH WHO','SCH D',{part:'best'}],['comp_list','CMP WHO','D C COME KID NAME'],['comp_list','GOOD WHO','D C KID NAME',{part:'good'}],
 ['result','MANY PASS','E C KID FAIL AND'],['result','MANY FAIL','E C KID PASS AND'],['result','RES E','C SCH'],['result','AVG E','C SCH RES'],
 ['birthday','BDAY','D WHO KID C'],
 ['holiday','HOL NEXT','WHEN',{when:'next'}],['holiday','OPN WHEN','SCH',{when:'open'}],['holiday','HOL D','SCH'],['holiday','HOL WHY','D SCH',{when:'today'}],['holiday','HOL CLS','D SCH',{when:'today',part:'cls'}],['holiday','OPN D','SCH'],
 ['my_work','MY WORK','DUE MANY'],['my_work','MY DUE','MANY WORK'],['teacher_work','TCH WORK DUE','WHO MANY D SCH'],['teacher_work','WHO WORK DUE','TCH MANY D SCH'],['teacher_work','D WHO DUE','TCH WORK MANY'],['teacher_work','D TCH DUE','WHO WORK MANY'],['teacher_work','PROG DUE WHO','TCH MANY D',{part:'progress'}],['teacher_work','PROG DUE TCH','WHO MANY D',{part:'progress'}],['teacher_work','NOTW TCH','WHO D SCH'],['teacher_work','NOTW WHO','TCH D SCH'],['teacher_work','TCH WORK DONE','WHO D',{part:'done'}],['teacher_work','WHO WORK DONE','TCH D',{part:'done'}],['my_work','WORK DUE','MANY'],['focus','IMPR WHO','KID C SCH'],['brief','D HAAL','SCH'],['brief','SCH HAAL','D'],['evening','EVE HAAL','D'],
 ['subjects','WEAK SUBW','WHO C SCH'],['bus_kids','BUS KID MANY','C COME'],['new_adm','NEWA','MANY D'],['risk','RISK','WHO KID C'],['fee_calls','CALL WHO','D FEE'],['fee_calls','CALL FEE','D WHO'],['medium','MED KID MANY','S'],
].map(([f,n,m,x])=>({f,n:n.split(' '),m:new Set((n+' '+m).split(' ')),x:x||{}}));
const KP=[['marks','MARK','E S MANY C COME'],['marks','RES','E S C MANY COME'],['marks','E PCT','MANY C S COME MARK'],['marks','PASS E','C FAIL'],['attendance','ATT','D MANY PCT C DAYS'],['attendance','COME','D C DAYS MANY'],['attendance','NOTC','D C DAYS MANY'],['fees','FEE','DUE GOT MANY C'],['complaints','CMP','MANY C GOOD WHO'],['complaints','GOOD','MANY C'],['bus','BUS','C WHO'],['general','FATH','NAME C WHO'],['general','MOTH','NAME C WHO'],['general','DOB','C WHEN'],['general','BDAY','C WHEN'],['summary','PROG','C D'],['general','ROLL','C MANY'],['general','CLS','READ'],['summary','HOW READ','C'],['summary','ABOUT','C'],['summary','HAAL','C']].map(([p,n,m])=>({p,n:n.split(' '),m:new Set((n+' '+m).split(' '))}));
const fits=(r,T)=>r.n.every(x=>T.has(x))&&[...T].every(x=>r.m.has(x));
function slots(o,g){if(g.c>=0)o.c=g.c;if(g.s)o.s=g.s;if(g.e){if(g.e==='last')o.last=1;else o.when=g.e}const t=new Date().toLocaleDateString('en-CA');if(g.d&&!(g.d===t&&!g.d2)){o.d=g.d;o.d2=g.d2}return o}
function local(q){const g=parse(q);if(!g.q||g.bad||g.cs.length>1)return null;const T=new Set(g.tags);if(T.has('BYE')||T.has('HIS'))return null;
 const t=g.q;if(RX(/लगातार|(आए|आये|आएं|आ जाए|आ जाएं|जाए|जाएं|हो) तो |तो (मुझे )?(बता|याद|बोल)|(^| )(जब|अगर|यदि)( |$)|नजर रख/).test(t))return null;
 if(g.left){if(!g.nm||T.has('TCH')||T.has('SCH')||T.has('AND')||T.has('MY')||T.has('MOST')||T.has('LEAST'))return null;const k=KP.find(r=>fits(r,T));if(!k)return null;const o=slots({...BASE(),f:'student',names:latName(g.nm),nm:g.nm,part:k.p},g);if(k.p==='fees')o.d=o.d2='';return o}
 const r=LR.find(r=>fits(r,T));if(!r)return null;const o=slots({...BASE(),f:r.f,...r.x},g);
 if(r.f==='holiday'&&!r.x.when){const t0=new Date().toLocaleDateString('en-CA');o.d=o.d2='';if(g.d2||RX(/मुझे|चाहिए|मेरी|लेनी|दे दो|दीजिए/).test(t))return null;if(g.d===t0)o.when='today';else{if(!g.fut)return null;if(g.fut===plusD(t0,1))o.when='tomorrow';else{o.when='date';o.d=g.fut}if(RX(/ (थी|था|थे)( |$)/).test(t))return null}}
 if(r.f==='birthday'&&g.d&&g.d!==new Date().toLocaleDateString('en-CA'))return null;if(r.f==='exam')o.d='';
 if(/^(brief|evening|fee_calls|risk|birthday|my_work)$/.test(r.f)&&r.f!=='brief')o.d=o.d2='';if((r.f==='attendance'||r.f==='absent'||r.f==='staff')&&g.fut&&g.d>new Date().toLocaleDateString('en-CA'))return null;
 if(r.f==='complaints'&&!T.has('MANY'))return null;return o}
// ---------------------------------------------------------------- half a sentence: "और कक्षा 9 में?", "उसकी फीस?", "और साइंस में?", "और कल?"
let CTX=null,LASTKID=null;const CTXMS=150000;
function ctxSet(o){if(o.k!=='data'||/^(remember|forget|memory|remind|msg|note|think|about|maker|qa|time|date|weather|task|leave|paper|enquiry|health|evening|my_work|cmp|find|watch|assembly|visits|risk|fee_calls)$/.test(o.f)){return}
 const k=o.f==='student'&&LASTKID&&Date.now()-LASTKID.at<20000?LASTKID:null;CTX={at:Date.now(),w:asker().id||0,q:o.q2||o.q||'',o:{f:o.f,c:k?k.so:o.c,s:o.s,names:k?[k.n]:o.names,part:o.part==='study'?'summary':o.part,when:o.when,last:o.last,d:o.d,d2:o.d2,neg:o.neg,n:o.n,own:o.own},typed:o.names}}
const FATHW=new Set(['FATH','MOTH','DOB','ROLL','HAAL','ABOUT','PROG','CMP','BUS']),MET={CMP:'complaints',ATT:'attendance',COME:'attendance',CT:'class_teacher',RES:'result',BDAY:'birthday',TOP:'top',KID:'count',FEE:'fees_total',NOTC:'absent',WEAK:'subjects'},KPT={MOTH:'general',DOB:'general',BDAY:'general',PROG:'summary',MARK:'marks',RES:'marks',ATT:'attendance',COME:'attendance',NOTC:'attendance',FEE:'fees',CMP:'complaints',GOOD:'complaints',BUS:'bus',HAAL:'summary',ABOUT:'summary',FATH:'general',ROLL:'general'};
function ctxOf(q){if(!CTX||Date.now()-CTX.at>CTXMS||(CTX.w&&asker().id&&CTX.w!==asker().id))return null;const g=parse(q);if(!g.q||g.bad||g.cs.length>1||wc(g.q)>8)return null;
 const T=new Set(g.tags),his=T.delete('HIS'),and=T.delete('AND'),sch=T.has('SCH'),o0=CTX.o,mk=x=>({...BASE(),ctx:1,...o0,last:o0.last,q2:CTX.q,...x});T.delete('MANY');T.delete('DUE');T.delete('SCH');const SL=['C','E','S','D'],slot=[...T].filter(x=>SL.includes(x)),rest=[...T].filter(x=>!SL.includes(x));
 const kid=o0.f==='student'&&o0.names&&o0.names.length,sl=o=>{const z=slots(o,g);if(g.e&&g.e!=='last')delete z.last;const t=new Date().toLocaleDateString('en-CA');if(g.d===t&&!g.d2)z.d=z.d2='';return z};
 // another child, the same question
 if(g.nm){if(kid&&and&&!rest.length&&!his)return sl(mk({names:latName(g.nm),nm:g.nm,c:-1,pc:o0.c}));return null}
 if(g.left)return null;
 const K=his&&LASTKID&&Date.now()-LASTKID.at<CTXMS?LASTKID:null;
 const rs1=rest.filter(x=>x!=='NAME'&&x!=='WHO'),few1=kid&&!sch&&!his&&!and&&(!g.tags.has('DUE')||rs1[0]==='FEE')&&rs1.length===1&&!slot.length&&wc(g.q)<=6&&(FATHW.has(rs1[0])||wc(g.q)<=3);   // right after a child: "पापा का नाम", "अटेंडेंस बताओ", "समरी"
 if((K||kid&&(his||and||few1))&&rest.length){const pt=rest.map(x=>KPT[x]).filter(Boolean);const ex=rest.filter(x=>!KPT[x]&&!['NAME','WHO','PCT','GOT','READ','HOW'].includes(x));if(!pt.length&&rest.includes('READ')&&rest.includes('HOW'))pt.push('summary');if(pt.length&&!ex.length){const n=K||{n:o0.names[0],so:o0.c};return sl({...BASE(),ctx:1,f:'student',names:[n.n],c:n.so,part:pt[0]})}return null}
 // only a class, a test, a subject or a day is new
 if(kid&&slot.length===1&&slot[0]==='C'&&g.c===o0.c&&!and&&wc(g.q)>2)return null;if(kid&&sch||kid&&slot.length===1&&slot[0]==='D'&&g.tags.has('MANY'))return null;if(!slot.length&&!rest.length)return null;
 if(slot.length&&!rest.length&&(and||wc(g.q)<=4)&&!his){if(slot.includes('S')&&!/^(student|subjects|teaches|exam)$/.test(o0.f))return null;if(slot.includes('E')&&!/^(student|result|top|top_class)$/.test(o0.f))return null;if(slot.includes('D')&&!/^(attendance|absent|complaints|comp_list|fees_got|staff|student|top|top_class)$/.test(o0.f))return null;if(slot.includes('C')&&/^(teacher|staff|fees_got|teacher_work|holiday|teacher_count)$/.test(o0.f))return null;
  const z=mk({});if(kid&&slot.includes('C')&&g.c!==o0.c)z.names=CTX.typed||o0.names;if(kid&&o0.part!=='marks'&&(slot.includes('E')||slot.includes('S')))z.part='marks';if(kid&&slot.includes('D'))z.part='attendance';return sl(z)}
 // the same class, another thing: "और शिकायतें?"
 if(and&&!his&&!kid&&rest.length===1&&MET[rest[0]]&&o0.c>=0)return sl({...BASE(),ctx:1,f:MET[rest[0]],c:o0.c,part:rest[0]==='TOP'?'marks':''});return null}
// ---------------------------------------------------------------- learning by herself. LES: what she has learnt (shared by all her devices, see sync.js)
//  ty 'q' = a way of asking, learnt from the AI's answers; used alone after it meant the same thing twice.  ty 'w' = a word that the phone writes down wrong.  t 'fact' = a correction by a teacher (ask.js of SHSP: the admin decides)
let LES=[];const LEARNF=/^(count|attendance|absent|student|complaints|comp_kinds|comp_list|top|top_class|top_teacher|result|birthday|bus_kids|new_adm|rte|brief|focus|improved|subjects|trend|docs_left|fees_total|fees_got|class_fee|teacher_count|teacher_list|staff|teacher_work|class_teacher|teaches|my_work|exam|phone|bus|docs|medium|classes|biggest|risk|fee_calls|evening)$/;
const CTXW=RX(/(^| )(और|उस\S*|इस\S*|वह|वो|ये|यह|वही|पहले|पिछल\S*|फिर|दोबारा|मैंने|भी|तुम\S*|आप\S*)( |$)/);
const lesPut=(x)=>{x.u=Date.now();if(!x.id)x.id='l:'+x.u.toString(36)+Math.random().toString(36).slice(2,6);if(!LES.includes(x))LES.push(x);if(LES.length>800)LES=LES.sort((a,b)=>b.u-a.u).slice(0,700);save()};
const tkey=(g,x)=>(x||g.tpl).replace(FILLT,' ').replace(/\s+/g,' ').trim(),FILLT=rxw('जी|प्लीज|जरा|मुझे|हमें|बताओ|बताइए|बता दो|बताना|सुनाओ|साथी|है|हैं');
function shape(o,g){const S={f:o.f,part:o.part||'',neg:!!o.neg,full:!!o.full,n:o.n||0};if((o.c>=0)!==g.tpl.includes('{C}')||!!o.s!==g.tpl.includes('{S}')||!!o.when&&!g.tpl.includes('{E}')&&o.f!=='holiday'||(o.names||[]).length>0!==g.tpl.includes('{N}')||!!o.d!==(g.tpl.includes('{D}')&&g.d!==new Date().toLocaleDateString('en-CA')))return null;return S}
function learnQ(q,o){if(o.loc||o.ctx||o.les||o.k!=='data'||!LEARNF.test(o.f)||o.a||wc(q)<2||wc(q)>12||CTXW.test(norm(q)))return;const g=parse(q);if(g.cs.length>1)return;if(!(o.names||[]).length)g.tpl=g.tpl0;
 if((o.names||[]).length&&!g.tpl.includes('{N}'))return;if(g.tpl.includes('{N}')&&!(o.names||[]).some(n=>near2(nmz(n),nmz(latName(g.nm)[0]))>.3))return;
 const S=shape(o,g),k=tkey(g);if(!S||k.replace(/\{.\}/g,'').trim().length<2)return;const x=LES.find(z=>z.ty==='q'&&z.k===k);if(!x)return lesPut({ty:'q',k,s:S,n:1});if(x.n<0)return;if(JSON.stringify(x.s)===JSON.stringify(S)){if(x.n<9){x.n++;lesPut(x)}}else{x.s=S;x.n=1;lesPut(x)}}
function learned(q){if(wc(q)<2||CTXW.test(norm(q)))return null;const g=parse(q);if(g.cs.length>1)return null;const fd=k=>LES.find(z=>z.ty==='q'&&z.k===k&&z.n>=2);let x=fd(tkey(g,g.tpl0));if(x)g.tpl=g.tpl0;else x=fd(tkey(g));if(!x)return null;const o=slots({...BASE(),...x.s,loc:undefined,les:x.id},g);if(g.tpl.includes('{N}')){o.names=latName(g.nm);o.nm=g.nm}else if(x.s.f==='student')return null;return o}
// "यह नहीं पूछा था": the way of asking is not used again
function unlearn(q){const g=parse(q),k=[tkey(g),tkey(g,g.tpl0)];for(const x of LES)if(x.ty==='q'&&k.includes(x.k)){x.n=-1;lesPut(x)}SAME.clear()}
// words heard wrong: the same sentence said again with one other word that sounds alike. Used after it happened twice, or at once when a teacher says so ("मैंने X नहीं Y कहा")
let LOSTQ=null;const sounds=(a,b)=>near2(nmz(lat2(a)),nmz(lat2(b)));
const lfix=t=>{for(const x of LES)if(x.ty==='w'&&x.n>=2&&(' '+t+' ').includes(' '+x.a+' '))t=(' '+t+' ').split(' '+x.a+' ').join(' '+x.b+' ').trim();return t};
function pairW(a,b,sure){if(!a||!b||a===b||a.length<2||/^\d+$/.test(a)||hasw('है|हैं|का|की|के|में|नहीं|और|कितने|कौन|आज|कल',a))return false;let x=LES.find(z=>z.ty==='w'&&z.a===a);if(!x)x={ty:'w',a,b,n:0};if(x.b!==b){x.b=b;x.n=0}x.n=sure?3:Math.min(9,x.n+1);lesPut(x);return true}
function heardWell(q){const z=LOSTQ;LOSTQ=null;if(!z||now()-z.at>45000)return;const a=norm(z.q).split(' '),b=norm(q).split(' ');if(a.length!==b.length||a.length<3)return;const d=a.map((x,i)=>i).filter(i=>a[i]!==b[i]);if(d.length===1&&sounds(a[d[0]],b[d[0]])>=.3)pairW(a[d[0]],b[d[0]])}
function toldWord(q){const m=norm(q).match(RX(/^(?:साथी )?(?:अरे )?(?:मैंने |मैने )?(\S+(?: \S+)?) नहीं (\S+(?: \S+)?) (?:कहा|बोला|पूछा|बोल रहा हूं|बोल रही हूं)(?: था| है)?$/));if(!m||!LASTQ||now()-LASTQ.at>90000)return null;const a=m[1],b=m[2],p=' '+norm(LASTQ.q)+' ';if(!p.includes(' '+a+' '))return null;pairW(a,b,true);return p.replace(' '+a+' ',' '+b+' ').trim()}
let LASTQ=null;
// what she cannot do alone, without the AI or without the internet
const NETF=/^(time|date|count|attendance|biggest|teacher_count|teacher_list|teacher_work|my_work|staff|class_teacher|teaches|teacher|holiday|exam|phone|school|address|bus|docs|medium|classes|about|maker|remind|qa|joke)$/;
