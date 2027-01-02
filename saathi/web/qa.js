// question -> what to say. Needs no internet.
const ST=s=>s.normalize('NFD').replace(/\u093c/g,''),RX=r=>new RegExp(ST(r.source),r.flags);
const HN=NUMW,W2N={};HN.forEach((w,i)=>W2N[w]=i);Object.assign(W2N,{'एक':1,'पांच':5,'छः':6,'छे':6,'पन्द्रह':15,'हजार':1000,'हज़ार':1000,'सौ':100,'लाख':1e5});for(const k of Object.keys(W2N))W2N[ST(k)]=W2N[k];
const rom={apko:'आपको',apka:'आपका',apke:'आपके',apki:'आपकी',ap:'आप',tujhe:'तुझे',jisne:'जिसने',banay:'बनाया',bnaya:'बनाया',banya:'बनाया',bnay:'बनाया',banai:'बनाई',bnai:'बनाई',banayi:'बनाई',bnayi:'बनाई',chouhan:'चौहान',chauhan:'चौहान',ne:'ने',machine:'मशीन',masin:'मशीन',fingerprint:'फिंगरप्रिंट',finger:'फिंगर',app:'ऐप',software:'सॉफ्टवेयर',shsp:'एसएचएसपी',btao:'बताओ',mausam:'मौसम',barish:'बारिश',baarish:'बारिश',tapman:'तापमान',kab:'कब',kahan:'कहां',awaz:'आवाज',awaaz:'आवाज',aawaz:'आवाज',aawaaz:'आवाज',kam:'कम',karo:'करो',badhao:'बढाओ',bdhao:'बढाओ',tez:'तेज',dheere:'धीरे',puri:'पूरी',poori:'पूरी',chup:'चुप',bolo:'बोलो',bolna:'बोलना',shuru:'शुरू',band:'बंद',sathi:'साथी',saathi:'साथी',tum:'तुम',tumhe:'तुम्हें',tumhare:'तुम्हारे',tumhara:'तुम्हारा',aap:'आप',aapka:'आपका',aapko:'आपको',aapke:'आपके',kisne:'किसने',banaya:'बनाया',kyo:'क्यों',kyon:'क्यों',kyu:'क्यों',kyun:'क्यों',kio:'क्यों',kaun:'कौन',kon:'कौन',naam:'नाम',nam:'नाम',kya:'क्या',kaise:'कैसे',kese:'कैसे',andar:'अंदर',ander:'अंदर',samay:'समय',time:'समय',baje:'बजे',tarikh:'तारीख',tareekh:'तारीख',din:'दिन',aaj:'आज',zinda:'ज़िंदा',jinda:'ज़िंदा',umar:'उम्र',umr:'उम्र',age:'उम्र',naman:'नमन',kaam:'काम',baki:'बाकी',baaki:'बाकी',mere:'मेरे',mera:'मेरा',fees:'फीस',fee:'फीस',kharcha:'खर्चा',kitne:'कितने',kitna:'कितना',kitni:'कितनी',hai:'है',ho:'हो',nazar:'नज़र',najar:'नज़र',jagah:'जगह',teacher:'टीचर',dhanyavad:'धन्यवाद',thanks:'धन्यवाद',namaste:'नमस्ते',hello:'हेलो',parichay:'परिचय',filmy:'फिल्मी',principal:'प्रिंसिपल',school:'स्कूल',plus:'+',minus:'-',guna:'गुणा',into:'गुणा',ghar:'घर',pehchanti:'पहचानती',machine:'मशीन',bye:'बाय',kar:'कर',karti:'करती',sakti:'सकती',karta:'करता',logi:'लोगी',rakhti:'रखती',sab:'सब',par:'पर',milna:'मिलना',mile:'मिले',haal:'हाल',hindi:'हिंदी',
bachhe:'बच्चे',bacche:'बच्चे',bache:'बच्चे',baccho:'बच्चों',students:'बच्चे',student:'बच्चे',ladke:'लड़के',ladkiya:'लड़कियां',ladkiyan:'लड़कियां',chhutti:'छुट्टी',chutti:'छुट्टी',holiday:'छुट्टी',kal:'कल',khulega:'खुलेगा',khula:'खुला',kaksha:'कक्षा',class:'कक्षा',nursery:'नर्सरी',lkg:'एलकेजी',ukg:'यूकेजी',aaye:'आए',aye:'आए',aaya:'आया',aayi:'आई',nahi:'नहीं',nhi:'नहीं',mai:'में',me:'में',mein:'में',ka:'का',ki:'की',ke:'के',kul:'कुल',total:'कुल',sankhya:'संख्या',pariksha:'परीक्षा',exam:'परीक्षा',paper:'परीक्षा',padhata:'पढाता',padhate:'पढाते',padhati:'पढाती',phone:'फोन',number:'नंबर',shikshak:'शिक्षक',teachers:'टीचर',present:'उपस्थित',absent:'अनुपस्थित',upasthit:'उपस्थित',hazri:'हाजिरी',vigyan:'विज्ञान',science:'विज्ञान',ganit:'गणित',maths:'गणित',math:'गणित',sanskrit:'संस्कृत',english:'अंग्रेजी',computer:'कंप्यूटर',
stop:'स्टॉप',birthday:'जन्मदिन',bday:'जन्मदिन',banane:'बनाने',bnane:'बनाने',wale:'वाले',wala:'वाला',wali:'वाली',kay:'क्या',ky:'क्या',ruko:'रुको',rukiye:'रुकिए',rukja:'रुक जाओ',shant:'शांत',khamosh:'खामोश',bas:'बस',gardan:'गर्दन',gardhan:'गर्दन',garden:'गर्दन',ghumate:'घुमाते',ghumati:'घुमाती',ghuma:'घुमा',temperature:'तापमान',temprature:'तापमान',dob:'जन्म तारीख',janm:'जन्म',mummy:'मम्मी',mammi:'मम्मी',mumy:'मम्मी',mata:'माता',maa:'मां',mother:'मम्मी',papa:'पापा',pita:'पिता',father:'पिता',detail:'डिटेल',details:'डिटेल',ditel:'डिटेल',summary:'समरी',sumri:'समरी',samri:'समरी',attandance:'अटेंडेंस',attendence:'अटेंडेंस',attandence:'अटेंडेंस',attendance:'अटेंडेंस',hajri:'हाजिरी',haziri:'हाजिरी',upasthiti:'उपस्थिति',monthly:'मंथली',progress:'प्रोग्रेस',pending:'पेंडिंग',complaint:'शिकायत',complain:'शिकायत',shikayat:'शिकायत',sikayat:'शिकायत',aacha:'अच्छा',acha:'अच्छा',accha:'अच्छा',achha:'अच्छा',sabse:'सबसे',sbse:'सबसे',jyada:'ज्यादा',jada:'ज्यादा',zyada:'ज्यादा',konsa:'कौन सा',konsi:'कौन सी',konse:'कौन से',kaunsa:'कौन सा',kaunsi:'कौन सी',kaunse:'कौन से',padhate:'पढाते',padhati:'पढाती',padhata:'पढाता',padhta:'पढता',padhti:'पढती',pdta:'पढता',pdti:'पढती',kaisa:'कैसा',kaisi:'कैसी',kesa:'कैसा',kesi:'कैसी',kitney:'कितने',bare:'बारे',baare:'बारे',batao:'बताओ',bataiye:'बताइए',btaiye:'बताइए',sunao:'सुनाओ',raha:'रहा',rahe:'रहे',rahi:'रही',rhe:'रहे',rha:'रहा',rhi:'रही',hain:'हैं',tha:'था',thi:'थी',msg:'मैसेज',bhejo:'भेजो',bhej:'भेज',sakte:'सकते',skte:'सकते',skti:'सकती',bhi:'भी',aur:'और',kis:'किस',kiska:'किसका',kiski:'किसकी',kisko:'किसको',kiske:'किसके',late:'लेट',der:'देर',num:'नंबर',number:'नंबर',marks:'नंबर',roll:'रोल',
ek:1,do:2,teen:3,char:4,chaar:4,paanch:5,panch:5,chhe:6,saat:7,aath:8,nau:9,das:10};
const norm=s=>ST(s.toLowerCase().replace(/[०-९]/g,d=>'०१२३४५६७८९'.indexOf(d)).replace(/[?!।,;"']/g,' ').replace(/(\d)\s*x\s*(?=\d)/g,'$1 × ').split(/\s+/).map(w=>rom[w]!==undefined?rom[w]:w).join(' ')).trim();
function num(n){ // spoken number from recorded words
  const o=[];if(n<0){o.push('minus');n=-n}let i=Math.floor(n+1e-9),f=Math.round((n-i)*100);if(f===100){i++;f=0}
  if(i===0)o.push('n0');const L=Math.floor(i/1e5),H=Math.floor(i%1e5/1000),S=Math.floor(i%1000/100),R=i%100;
  if(L)o.push('n'+L,'lakh');if(H)o.push('n'+H,'hazar');if(S)o.push('n'+S,'sau');if(R)o.push('n'+R);
  if(f){o.push('dashamlav');const s=String(f).padStart(2,'0').replace(/0$/,'');for(const c of s)o.push('n'+c)}return o}
function maths(t){
  let s=' '+t+' ';const sym=[[/गुणा|गुना|इनटू|इंटू|×|\*/g,' * '],[/भाग|डिवाइड|बटा|÷|\//g,' / '],[/प्लस|जोड़|जमा|धन|\+/g,' + '],[/माइनस|घटा\S*|ऋण|−|–|(?<=\d)\s*-\s*(?=\d)| - /g,' - ']];
  for(const[a,b]of sym)s=s.replace(RX(a),b);
  const w=s.split(/\s+/).filter(Boolean),o=[];let cur=null;
  for(const x of w){let v=/^\d+(\.\d+)?$/.test(x)?+x:W2N[x]!==undefined?W2N[x]:undefined;
    if(v!==undefined){if(cur===null)cur=v;else if((v===100||v===1000||v===1e5)&&!/^\d/.test(x))cur=cur%v===cur?cur*v:cur+v;else if(!/^\d/.test(x))cur+=v;else{o.push(cur);cur=v}continue}
    if(cur!==null&&/^(और|में|से|को)$/.test(x)){o.push(cur);cur=null;continue}
    if(/^[*\/+-]$/.test(x)){if(cur!==null){o.push(cur);cur=null}o.push(x)}}
  if(cur!==null)o.push(cur);
  // "100 me se 45 ghatao": the sign comes last
  const n=o.filter(x=>typeof x==='number'),p=o.filter(x=>typeof x==='string');if(!p.length||n.length<2||n.length>4)return null;
  if(n.length===2){const[a,b]=n,r={'*':a*b,'/':a/b,'+':a+b,'-':a-b}[p[0]];return fin(a,p[0],b,r)}
  let e=[],k=0;for(const x of o)if(typeof x==='number'||typeof e[e.length-1]==='number')e.push(x);if(typeof e[e.length-1]!=='number')e.pop();
  for(let i=1;i<e.length-1;)if(e[i]==='*'||e[i]==='/')e.splice(i-1,3,e[i]==='*'?e[i-1]*e[i+1]:e[i-1]/e[i+1]);else i+=2;
  while(e.length>2)e.splice(0,3,e[1]==='+'?e[0]+e[2]:e[0]-e[2]);return fin(0,'',1,e[0]);
  function fin(a,q,b,r){return q==='/'&&b===0||!isFinite(r)||Math.abs(r)>=1e7?null:r}}
// ---- the school's own facts, as SHSP sends them (link.js fills FX). No child's name is in them.
let FX=null,KNOWN=false;
const CW=[['प्री ?नर्सरी|प्रीनर्सरी|pre ?nursery'],['नर्सरी'],['एल ?के ?जी|lkg'],['यू ?के ?जी|ukg'],['पहली|फर्स्ट|1'],['दूसरी|सेकंड|2'],['तीसरी|थर्ड|3'],['चौथी|फोर्थ|4'],['पांचवी|पाँचवी|फिफ्थ|5'],['छठी|छठवी|सिक्स्थ|6'],['सातवी|सेवंथ|7'],['आठवी|एट्थ|8'],['नौवी|नवी|नवमी|नाइंथ|9'],['दसवी|टेंथ|10'],['ग्यारहवी|11'],['बारहवी|12']];
function classOf(t){for(let i=0;i<4;i++)if(RX(new RegExp(CW[i][0])).test(t))return i;
  const m=t.match(RX(/(?:कक्षा|क्लास|class)\s*(\S+)/)),n=t.match(RX(/(\d{1,2})\s*(?:वी|वीं|th|st|nd|rd|क्लास|कक्षा)/));let v=null;
  if(m)v=/^\d{1,2}/.test(m[1])?parseInt(m[1]):W2N[m[1]];if(v==null&&n)v=+n[1];if(v>=1&&v<=12)return v+3;
  for(let i=4;i<16;i++)if(RX(new RegExp('(^|\\s)('+CW[i][0].replace(/\|\d+$/,'')+')')).test(t))return i;return null}
const SUBJ=[['socialscience','सामाजिक|सोशल|social'],['science','विज्ञान|साइंस'],['maths','गणित|मैथ'],['hindi','हिंदी'],['english','अंग्रेजी|इंग्लिश'],['sanskrit','संस्कृत'],['computer','कंप्यूटर|कम्प्यूटर'],['gk','सामान्य ज्ञान|जीके|gk'],['evs','पर्यावरण|ईवीएस|evs'],['drawing','चित्रकला|ड्राइंग'],['games','खेल|गेम']];
const sid=s=>String(s).toLowerCase().replace(/[^a-z]/g,''),uniq=a=>[...new Set(a)];
const dt=(d,w)=>{const x=new Date(d+'T12:00:00');return[...(w?['d'+x.getDay()]:[]),'n'+x.getDate(),'mo'+x.getMonth()]},dx=d=>new Date(d+'T12:00:00').toLocaleDateString('hi-IN',{weekday:'long',day:'numeric',month:'long'}),plusD=(d,n)=>{const x=new Date(d+'T12:00:00');x.setDate(x.getDate()+n);return x.toLocaleDateString('en-CA')};
// a name that has no recorded voice comes back as {t:...}
const pn=n=>({name:n});
function schoolFact(t,now){const T=r=>(r.c=r.c||RX(r)).test(t),kids=T(/बच्च|विद्यार्थी|छात्र|स्टूडेंट|लडक/),many=T(/कितन|कुल|संख्या|टोटल|कितना/),tch=T(/टीचर|शिक्षक|स्टाफ|मैडम|अध्यापक/),today=T(/आज|उपस्थि|अनुपस्थि|हाजिर|प्रेजेंट|एब्सेंट|आए|आये|आई |आया/),hol=T(/छुट्टी|अवकाश|हॉलिडे|(स्कूल|विद्यालय).*(खुल|बंद|चालू)|(आज|कल) (स्कूल|विद्यालय) (है|लगेगा|रहेगा)/),ex=T(/परीक्षा|एग्जाम|पेपर|टेस्ट/)&&T(/कब|कौन|आज|कल|अगल|किस दिन/),c=classOf(t),sb=SUBJ.find(x=>RX(new RegExp(x[1])).test(t)),who=T(/कौन|किस|नाम|पढा/),ph=T(/(स्कूल|विद्यालय|ऑफिस|कार्यालय).*(फोन|मोबाइल|नंबर|संपर्क)|(फोन|मोबाइल) नंबर/)&&!T(/रोल/),ctq=T(/कक्षा (शिक्षक|टीचर|अध्यापक)|क्लास ?(टीचर|शिक्षक)/);
  if(!(kids&&(many||today)||c!==null&&many||tch&&(many||today&&who)||hol||ex||ctq||sb&&who&&(tch||T(/पढा/))||ph&&!T(/नमन/)))return null;
  let F=FX;if(!F||!F.cls)return{k:['s_jodo'],a:LINES.s_jodo};const d=now.toLocaleDateString('en-CA');if(F.d&&F.d!==d)F={...F,cls:F.cls.map(x=>({...x,att:null,off:null})),staff:(F.staff||[]).map(x=>({...x,s:''}))}; // yesterday's attendance is not today's
  const C=c===null?null:F.cls.find(x=>x.so===c),off=x=>(F.off||[0]).includes(new Date(x+'T12:00:00').getDay()),hx=x=>(F.hol||[]).find(h=>h.d===x),shut=x=>off(x)||!!hx(x);
  const no={k:['s_nopata'],a:LINES.s_nopata},nm=i=>LINES['ci'+i].replace(' में','');
  if(hol){if(T(/अगली|अगला|आगे|आने वाली|कब|अब/)&&T(/छुट्टी|अवकाश|हॉलिडे/)){const h=(F.hol||[]).find(h=>h.d>d&&!off(h.d));return h?{k:['s_agla',...dt(h.d,1),'s_ko'],a:'अगला अवकाश: '+dx(h.d)+' ('+h.n+')'}:{k:['s_nohol'],a:LINES.s_nohol}}
    const tm=T(/कल/),x=tm?plusD(d,1):d;if(!shut(x)&&!T(/कब/))return{k:[tm?'s_kalkhula':'s_aajkhula'],a:LINES[tm?'s_kalkhula':'s_aajkhula']};let y=plusD(x,shut(x)?1:0),n=0;while(shut(y)&&n++<60)y=plusD(y,1);const s=shut(x)?[tm?'s_kalband':'s_aajband']:[];return{k:[...s,'s_khulega',...dt(y,1),'s_ko'],a:(s[0]?LINES[s[0]]+' ':'')+'विद्यालय '+dx(y)+' को खुलेगा।'}}
  if(ctq){if(!C)return{k:['s_kaksha'],a:LINES.s_kaksha};return C.ct?{k:['ck'+c,'s_kaksh',pn(C.ct)],a:nm(c)+' के कक्षा शिक्षक: '+C.ct}:no}
  if(sb&&who&&(tch||T(/पढा/))){if(!C)return{k:['s_kaksha'],a:LINES.s_kaksha};const l=uniq((F.teach||[]).filter(x=>x.c===c&&sid(x.s)===sb[0]).map(x=>x.t));return l.length?{k:['ck'+c,'sb_'+sb[0],...l.flatMap((n,i)=>i?['s_aur',pn(n)]:[pn(n)])],a:nm(c)+', '+LINES['sb_'+sb[0]].replace(' के शिक्षक हैं,','')+': '+l.join(', ')}:no}
  if(ex){const l=(F.exam||[]).filter(x=>x.d>=d&&(c===null||x.c===c)&&(!sb||sid(x.s)===sb[0]));if(!l.length)return{k:['s_noexam'],a:LINES.s_noexam};const e=l[0];return{k:['s_exam','ci'+e.c,...(sb0(e.s)?['sx_'+sid(e.s)]:[]),...dt(e.d,1),'s_ko'],a:'अगली परीक्षा: '+nm(e.c)+', '+e.s+', '+dx(e.d)+(e.st?' ('+e.st+')':'')}}
  if(ph){const p=String(F.phone||'').replace(/\D/g,'').slice(-10);return p.length>=6?{k:['s_phone',...[...p].map(x=>'n'+x)],a:'फ़ोन: '+p}:no}
  if(tch){if(!today)return{k:['s_teacher',...num((F.staff||[]).length)],a:'शिक्षक: '+(F.staff||[]).length};if(shut(d))return{k:['s_aajband'],a:LINES.s_aajband};
    const S=F.staff||[],came=S.filter(x=>/^(in|full|half|out_missing)$/.test(x.s)),not=S.filter(x=>/^(not_in|absent|leave)$/.test(x.s));if(!came.length)return{k:['s_nofp'],a:LINES.s_nofp};const neg=T(/नहीं|अनुपस्थि|गैर|एब्सेंट|छुट्टी/),l=neg?not:came;if(neg&&!not.length)return{k:['s_sabaaye'],a:LINES.s_sabaaye};
    const k=[neg?'s_naaye':'s_aaye',...num(l.length)];let a=(neg?'अभी नहीं आए: ':'आ चुके: ')+l.length;if(who&&neg){if(KNOWN){k.push(...l.slice(0,8).map(x=>pn(x.n)));a+=' ('+l.map(x=>x.n).join(', ')+')'}else{k.push('s_kisne');a+='. '+LINES.s_kisne}}return{k,a}}
  if(today&&!T(/कुल/)||kids&&T(/उपस्थि|हाजिर/)){if(shut(d)||C&&C.off)return{k:['s_aajband'],a:LINES.s_aajband};const L=(C?[C]:F.cls.filter(x=>!x.off)).filter(x=>x.t>0),m=L.filter(x=>x.att);if(!m.length)return{k:[...(C?['ci'+c]:[]),'s_khali'],a:LINES.s_khali};const ab=m.reduce((s,x)=>s+x.att.a+x.att.l,0),tt=m.reduce((s,x)=>s+x.att.t,0);
    return{k:[...(C?['ci'+c]:[]),'s_aajup',...num(tt-ab),'s_anup',...num(ab),...(m.length<L.length?['s_kuch']:[])],a:(C?nm(c)+': ':'')+'उपस्थित '+(tt-ab)+', अनुपस्थित '+ab+(m.length<L.length?' ('+m.length+'/'+L.length+' कक्षाएँ भरी हैं)':'')}}
  if(c!==null&&!C)return no;const X=C?[C]:F.cls,S=k=>X.reduce((s,x)=>s+x[k],0),t0=S('t'),b=S('b'),g=S('g');
  return{k:[C?'ci'+c:'s_kul',...num(t0),'s_bache',...(b+g===t0&&t0?['s_inme',...num(b),'s_ladke',...num(g),'s_ladkiyan']:[])],a:(C?nm(c):'कुल विद्यार्थी')+': '+t0+' ('+b+' लड़के, '+g+' लड़कियाँ)'}}
const sb0=s=>LINES['sx_'+sid(s)];
const R=[
 [/(आवाज|वॉल्यूम|वाल्यूम|साउंड).*(कम|धीमी|धीरे|घटा)|धीरे बोल/,'VDN'],[/(आवाज|वॉल्यूम|वाल्यूम|साउंड).*(पूरी|फुल|सबसे ज्यादा)/,'VMAX'],[/(आवाज|वॉल्यूम|वाल्यूम|साउंड).*(बढ|ज्यादा|तेज)|(जोर से|तेज) बोल/,'VUP'],
 [/चुप (मत|नहीं)|बोलना (शुरू|चालू)|(फिर से|वापस|अब) बोल|^(साथी )?बोलो$/,'UNMUTE'],[/चुप|शांत (हो|रह)|मत बोल|बोलना बंद/,'MUTE'],
 [/फिल्मी/,'FILM'],[/(अपना|तुम्हारा|आपका|तेरा|साथी का) परिचय|अपने बारे|^(?!.*(स्कूल|विद्यालय|शाला)).*परिचय/,'INTRO'],
 [/(मेरे|मेरा|मुझे).*काम|काम.*बाकी/,'KAAM'],
 [/फीस|बकाया|वेतन|सैलरी|पगार|रिजल्ट|अंक|कितने नंबर/,'office'],
 [/नमन.*(घर|पता|उम्र|नंबर|शादी|परिवार)/,'q_niji'],[/नमन.*(मिल|संपर्क|बात)/,'q_milna'],
 [/(क्यों|क्यूं|किसलिए|किस लिए).*(बना|जरूरत)|बना.*(क्यों|किसलिए)/,'q_kyo'],
 [/^(?!.*(स्कूल|विद्यालय|शाला) (को |किसने|का|के|की|कब)).*(किसने.*बना|बना.*किसने|निर्माता|मालिक)/,'q_kisne'],
 [/नमन.*(कौन|बारे|क्या)|कौन.*नमन/,'q_naman'],
 [/अंदर|किससे बनी|पार्ट/,'q_andar'],
 [/(टीचर|शिक्षक|सर|मैडम).*जगह|जगह.*(लोगी|लेगी|ले लो)|नौकरी/,'q_jagah'],
 [/नजर|निगरानी|जासूस|रिकॉर्ड कर|फोटो.*(सेव|रख)/,'q_nazar'],
 [/खर्च|कीमत|दाम|कितने (की|का|रुप|में बनी)|पैसे/,'q_kharcha'],
 [/पहचान(ती|ते|ता)? (कैसे|लेती)|कैसे.*पहचान/,'q_kaise'],
 [/जिंदा|इंसान हो|रोबोट हो|असली/,'q_zinda'],[/उम्र|कितने साल|कब बनी/,'q_umar'],
 [/क्या (क्या )?(कर|काम)|काम क्या|तुम्हारा काम|मदद/,'q_kya'],
 [/प्रिंसिपल|प्रधानाचार्य|हेड ?मास्टर/,'q_principal'],[/(कौन|नाम).*(स्कूल|विद्यालय)|(स्कूल|विद्यालय).*(नाम|कौन|कहां)/,'q_school'],
 [/(तुम्हारा|आपका|तेरा).*नाम|नाम क्या|(तुम|आप) कौन|कौन हो/,'q_naam'],
 [/कितने बज|समय|टाइम|घड़ी|बजे/,'TIME'],[/(आज|अभी).*(तारीख|दिन|वार|डेट)|^(क्या |कौन सी )?(तारीख|डेट)( |$)(?!ऑफ|तक|को)|कौन सा दिन/,'DATE'],
 [/मौसम|तापमान|टेंपरेचर|टेम्परेचर|टेंप्रेचर|बारिश|(गर्मी|ठंड|सर्दी) कितनी/,'MAUSAM'],
 [/कैसी हो|कैसे हो|कैसे हैं|कैसी हैं|हाल/,'q_haal'],[/धन्यवाद|शुक्रिया|थैंक/,'q_thanks'],[/बाय|अलविदा|टाटा/,'q_bye'],
 [/नमस्ते|नमस्कार|हेलो|हैलो|हाय|राम राम|प्रणाम/,'hello']];
function answer(raw,now=new Date()){const t=norm(raw);const m=/\d|[*×÷]/.test(t)||RX(/गुणा|गुना|प्लस|माइनस|जोड़|घटा|भाग/).test(t)?maths(t):null;if(m!==null)return{k:['javab',...num(m),'hai'],a:String(Math.round(m*100)/100)};
 let past=false;for(const[r,k]of R){if(!past&&k==='q_niji'){past=true;const s=schoolFact(t,now);if(s)return s}if((r.c=r.c||RX(r)).test(t)){
  if(k==='TIME'){const h=now.getHours()%12||12,mi=now.getMinutes();return{k:mi?['abhi','n'+h,'bajkar','n'+mi,'minat']:['abhi','n'+h,'baje'],a:h+':'+String(mi).padStart(2,'0')}}
  if(k==='DATE')return{k:['aaj','d'+now.getDay(),'n'+now.getDate(),'mo'+now.getMonth(),'hai'],a:now.toLocaleDateString('en-IN',{weekday:'long',day:'numeric',month:'long'})};
  return{k:[k],a:LINES[k]||''}}}
 return{k:['nahipata'],a:LINES.nahipata}}
if(typeof module!=='undefined')module.exports={answer,num,maths,norm,fx:(f,k)=>{FX=f;KNOWN=k}};
