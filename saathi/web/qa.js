// question -> what to say. Needs no internet.
const ST=s=>s.normalize('NFD').replace(/\u093c/g,''),RX=r=>new RegExp(ST(r.source),r.flags);
const HN=NUMW,W2N={};HN.forEach((w,i)=>W2N[w]=i);Object.assign(W2N,{'एक':1,'पांच':5,'छः':6,'छे':6,'पन्द्रह':15,'हजार':1000,'हज़ार':1000,'सौ':100,'लाख':1e5});for(const k of Object.keys(W2N))W2N[ST(k)]=W2N[k];
const rom={mausam:'मौसम',barish:'बारिश',baarish:'बारिश',tapman:'तापमान',kab:'कब',kahan:'कहां',awaz:'आवाज',awaaz:'आवाज',aawaz:'आवाज',aawaaz:'आवाज',kam:'कम',karo:'करो',badhao:'बढाओ',bdhao:'बढाओ',tez:'तेज',dheere:'धीरे',puri:'पूरी',poori:'पूरी',chup:'चुप',bolo:'बोलो',bolna:'बोलना',shuru:'शुरू',band:'बंद',sathi:'साथी',saathi:'साथी',tum:'तुम',tumhe:'तुम्हें',tumhare:'तुम्हारे',tumhara:'तुम्हारा',aap:'आप',aapka:'आपका',aapko:'आपको',aapke:'आपके',kisne:'किसने',banaya:'बनाया',kyo:'क्यों',kyon:'क्यों',kyu:'क्यों',kyun:'क्यों',kio:'क्यों',kaun:'कौन',kon:'कौन',naam:'नाम',nam:'नाम',kya:'क्या',kaise:'कैसे',kese:'कैसे',andar:'अंदर',ander:'अंदर',samay:'समय',time:'समय',baje:'बजे',tarikh:'तारीख',tareekh:'तारीख',din:'दिन',aaj:'आज',zinda:'ज़िंदा',jinda:'ज़िंदा',umar:'उम्र',umr:'उम्र',age:'उम्र',naman:'नमन',kaam:'काम',baki:'बाकी',baaki:'बाकी',mere:'मेरे',mera:'मेरा',fees:'फीस',fee:'फीस',kharcha:'खर्चा',kitne:'कितने',kitna:'कितना',kitni:'कितनी',hai:'है',ho:'हो',nazar:'नज़र',najar:'नज़र',jagah:'जगह',teacher:'टीचर',dhanyavad:'धन्यवाद',thanks:'धन्यवाद',namaste:'नमस्ते',hello:'हेलो',parichay:'परिचय',filmy:'फिल्मी',principal:'प्रिंसिपल',school:'स्कूल',plus:'+',minus:'-',guna:'गुणा',into:'गुणा',ghar:'घर',pehchanti:'पहचानती',machine:'मशीन',bye:'बाय',kar:'कर',karti:'करती',sakti:'सकती',karta:'करता',logi:'लोगी',rakhti:'रखती',sab:'सब',par:'पर',milna:'मिलना',mile:'मिले',haal:'हाल',hindi:'हिंदी',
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
const R=[
 [/(आवाज|वॉल्यूम|वाल्यूम|साउंड).*(कम|धीमी|धीरे|घटा)|धीरे बोल/,'VDN'],[/(आवाज|वॉल्यूम|वाल्यूम|साउंड).*(पूरी|फुल|सबसे ज्यादा)/,'VMAX'],[/(आवाज|वॉल्यूम|वाल्यूम|साउंड).*(बढ|ज्यादा|तेज)|(जोर से|तेज) बोल/,'VUP'],
 [/चुप (मत|नहीं)|बोलना (शुरू|चालू)|(फिर से|वापस|अब) बोल|^(साथी )?बोलो$/,'UNMUTE'],[/चुप|शांत (हो|रह)|मत बोल|बोलना बंद/,'MUTE'],
 [/फिल्मी/,'FILM'],[/परिचय|अपने बारे/,'INTRO'],
 [/(मेरे|मेरा|मुझे).*काम|काम.*बाकी/,'KAAM'],
 [/फीस|बकाया|वेतन|सैलरी|पगार|रिजल्ट|अंक|कितने नंबर/,'office'],
 [/नमन.*(घर|पता|उम्र|नंबर|शादी|परिवार)/,'q_niji'],[/नमन.*(मिल|संपर्क|बात)/,'q_milna'],
 [/(क्यों|क्यूं|किसलिए|किस लिए).*(बना|जरूरत)|बना.*(क्यों|किसलिए)/,'q_kyo'],
 [/किसने.*बना|बना.*किसने|निर्माता|मालिक/,'q_kisne'],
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
 [/कितने बज|समय|टाइम|घड़ी|बजे/,'TIME'],[/तारीख|आज.*(दिन|वार)|कौन सा दिन|डेट/,'DATE'],
 [/मौसम|तापमान|टेंपरेचर|बारिश|(गर्मी|ठंड|सर्दी) कितनी/,'MAUSAM'],
 [/कैसी हो|कैसे हो|कैसे हैं|कैसी हैं|हाल/,'q_haal'],[/धन्यवाद|शुक्रिया|थैंक/,'q_thanks'],[/बाय|अलविदा|टाटा/,'q_bye'],
 [/नमस्ते|नमस्कार|हेलो|हैलो|हाय|राम राम|प्रणाम/,'hello']];
function answer(raw,now=new Date()){const t=norm(raw);const m=/\d|[*×÷]/.test(t)||RX(/गुणा|गुना|प्लस|माइनस|जोड़|घटा|भाग/).test(t)?maths(t):null;if(m!==null)return{k:['javab',...num(m),'hai'],a:String(Math.round(m*100)/100)};
 for(const[r,k]of R)if((r.c=r.c||RX(r)).test(t)){
  if(k==='TIME'){const h=now.getHours()%12||12,mi=now.getMinutes();return{k:mi?['abhi','n'+h,'bajkar','n'+mi,'minat']:['abhi','n'+h,'baje'],a:h+':'+String(mi).padStart(2,'0')}}
  if(k==='DATE')return{k:['aaj','d'+now.getDay(),'n'+now.getDate(),'mo'+now.getMonth(),'hai'],a:now.toLocaleDateString('en-IN',{weekday:'long',day:'numeric',month:'long'})};
  return{k:[k],a:LINES[k]||''}}
 return{k:['nahipata'],a:LINES.nahipata}}
if(typeof module!=='undefined')module.exports={answer,num,maths,norm};
