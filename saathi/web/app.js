'use strict';
const $=i=>document.getElementById(i),sleep=m=>new Promise(r=>setTimeout(r,m)),now=()=>performance.now(),avg=a=>a.length?a.reduce((x,y)=>x+y,0)/a.length:0;
const esc=s=>String(s).replace(/[&<>"']/g,c=>'&#'+c.charCodeAt(0)+';'),clampN=(v,a,b)=>Math.max(a,Math.min(b,v));
// the demo keeps its own settings and memory, apart from the real school; no face is kept in it
const DEMO=(()=>{try{return localStorage.getItem('demo')==='1'}catch(e){return false}})();
const demoData=b=>{try{if(b===undefined)return Promise.resolve(JSON.parse(localStorage.getItem('demo_data')||'{}'));localStorage.setItem('demo_data',JSON.stringify({...b,people:[]}));return Promise.resolve({ok:true})}catch(e){return Promise.resolve({})}};
const api=(u,b,t=4000)=>DEMO&&u==='data'?demoData(b):fetch('/api/'+u,b===undefined?{signal:AbortSignal.timeout(t)}:{method:'POST',headers:{'X-Saathi':'1'},body:JSON.stringify(b),signal:AbortSignal.timeout(t)}).then(r=>{if(!r.ok)throw Error(r.status);return r.json()});
// ---------------------------------------------------------------- saved data
let P=[],C={again:'din',ag2:0,shcode:'',sv:0,aicode:'',ailim:'100',sun:'saamne',dop:'14',far:'8',vol:'90',kaam:true,mot:true,late:true,hat:true,saath:false,soch:false,seekh:false,face:true,wide:false,recep:false,parent:false,puch:true,boss:[],msgs:[],fees:[],mount:false,rp:false,rt:false,cam:'',mute:false,up:true,one:true,fast:true,voice:'swara',wake:'naam',open:false,detail:false,cutv:true,cutd:0},day={},MEM=[],NOTES=[],REM=[];
async function loadData(){const d=await api('data');P=(d.people||[]).map(p=>({...p,d:p.d.map(a=>new Float32Array(a))}));Object.assign(C,d.set||{});if(!C.dt2){C.dt2=1;C.detail=false}if(!C.ag2){C.ag2=1;if(C.again==='1')C.again='din'}day=d.day||{};MEM=d.mem||[];NOTES=d.notes||[];REM=d.rem||[];DIARY=d.diary||[];TASKS=d.tasks||[];WATCH=d.watch||[];LES=d.les||[];PM=d.pm||{};GONE=d.gone||[];SCUR=d.scur||0;if(d.fx){FX=d.fx;FXAT=d.fxat||0}TL=d.tl||[];QA=(d.qa||[]).map(x=>({...x,w:x.q.map(words)}));THO=d.tho||THO}
let sv=0;function save(){clearTimeout(sv);sv=setTimeout(()=>api('data',{people:P.map(p=>({...p,d:p.d.map(a=>Array.from(a,x=>Math.round(x*1e5)/1e5))})),set:C,day,mem:MEM,notes:NOTES,rem:REM,diary:DIARY,tho:THO,tasks:TASKS,watch:WATCH,les:LES,pm:PM,gone:GONE,scur:SCUR,fx:FX,fxat:FXAT,tl:TL,qa:QA.map(x=>({q:x.q,a:x.a}))}).catch(e=>note('Not saved: '+e.message)),250)}
// ---------------------------------------------------------------- voice
let AC,gain;const bufs=new Map();let talking=false,voiceRun=0;const queue=[];
function audio(){if(!AC){AC=new AudioContext();gain=AC.createGain();gain.connect(AC.destination);vol()}if(AC.state!=='running')AC.resume().catch(()=>{});return AC}
const vol=()=>{if(gain)gain.gain.value=C.mute?0:(+C.vol/100)**1.4};
async function clip(k){if(k instanceof AudioBuffer)return k;if(!bufs.has(k)){const r=await fetch('v/'+k+'.mp3');if(!r.ok)throw Error('Voice clip missing: '+k);bufs.set(k,await audio().decodeAudioData(await r.arrayBuffer()))}return bufs.get(k)}
let SG=null;   // the song that plays now (song.js)
let cur=[],SAYC=null;function hush(){voiceRun++;if(SAYC){SAYC.abort();SAYC=null}queue.length=0;for(const s of cur)try{s.stop()}catch(e){}cur=[];if(window.speechSynthesis)speechSynthesis.cancel()}
const hiVoice=()=>(window.speechSynthesis?speechSynthesis.getVoices():[]).filter(v=>/^hi/i.test(v.lang)).sort((a,b)=>/swara|google|female/i.test(b.name)-/swara|google|female/i.test(a.name))[0];
// speak a list of recorded pieces; {t:'...'} is said by the browser's own voice. Resolves when finished.
function speak(list){list=ownN(list);return new Promise(res=>{queue.push({list,res});pump()})}
async function pump(){if(talking)return;const j=queue.shift();if(!j)return;talking=true;const run=++voiceRun;if(window.PHONE)Phone.sound();
 try{let run2=[];const flush=async()=>{if(!run2.length)return;const B=await Promise.all(run2.map(clip));run2=[];if(run!==voiceRun)return;let t=audio().currentTime+.04;cur=[];for(const b of B){const s=AC.createBufferSource();s.buffer=b;s.connect(gain);s.start(t);cur.push(s);t+=b.duration}
   const end=now()+(t-AC.currentTime)*1000;while(now()<end&&run===voiceRun)await sleep(40);cur=[]};
  if(C.one&&j.list[0]!=='film'&&!j.list.some(x=>x instanceof AudioBuffer)){spokeChup=j.list.includes('chup');longTalk=true;const ok=await sayOne(textOf(j.list),run,j.list.some(x=>x&&x.p));longTalk=false;if(ok||run!==voiceRun)throw 0}
  spokeChup=j.list.includes('chup');longTalk=j.list.length&&typeof j.list[0]!=='string'||/^(film|intro|q_)/.test(j.list[0]);for(const x of j.list){if(run!==voiceRun)break;if(typeof x==='string'||x instanceof AudioBuffer)run2.push(x);else{await flush();const v=hiVoice();if(v&&!C.mute&&run===voiceRun)await Promise.race([sleep(4000+x.t.length*130),new Promise(r=>{const u=new SpeechSynthesisUtterance(x.t);u.voice=v;u.lang='hi-IN';u.volume=+C.vol/100;u.onend=u.onerror=r;speechSynthesis.speak(u)})])}}
  await flush()}catch(e){if(e){console.error(e);note(e.message)}}
 talking=false;longTalk=false;lastTalk=now();earOff();if(window.PHONE&&Phone.cut)Phone.cut(false);j.res();pump()}
let lastTalk=-1e9;
// the browser's Hindi voice says everything, so that ready lines and answers sound the same. Without internet the recorded voice takes over.
const PN={};for(const x of NAMES)PN[x[0].slice(2)]=x[1];
const textOf=l=>l.map(x=>typeof x!=='string'?x.t:(vt=vText(x))?vt:x==='intro'?LINES.introT:x.startsWith('p_')?'नमस्ते, '+PN[x.slice(2)]+' जी।':x.startsWith('b_')?PN[x.slice(2)]+' जी,':LINES[x]||'').join(' ').replace(/एसएचएसपी/g,'एस एच एस पी').replace(/\s+/g,' ').trim();
let vt='',oneBad=0,noVoices=false;if(window.speechSynthesis)speechSynthesis.onvoiceschanged=()=>{noVoices=false};
// the natural voice (Microsoft Edge, in its own small window). false = it did not speak, so Chrome's voice will
let edgeBad=0;async function sayEdge(t,run,again){if(C.voice==='google'||!H.mouth||!t||C.mute||!navigator.onLine||now()<edgeBad)return false;const c=SAYC=new AbortController(),tm=setTimeout(()=>c.abort(),12000+t.length*170);
 try{const r=await fetch('/api/say',{method:'POST',headers:{'X-Saathi':'1'},body:JSON.stringify({Text:t,Vol:+C.vol,Rate:spRate()}),signal:c.signal}).then(r=>r.json());if(run!==voiceRun)return true;if(r.err){if(!r.begun&&!again&&/synthesis|network/i.test(r.err)){await sleep(500);if(run!==voiceRun)return true;return sayEdge(t,run,true)}lastErr=clock()+' natural voice: '+r.err;if(!r.begun){edgeBad=now()+60000;return false}}return true}catch(e){return run!==voiceRun}finally{clearTimeout(tm);if(SAYC===c)SAYC=null}}
// the voice Alpha: made on the internet sentence by sentence, the next one while the last is playing. What is no private matter is kept, so the second time it comes at once.
let alphaBad=0;const AKEY=async x=>'/alpha/'+[...new Uint8Array(await crypto.subtle.digest('SHA-256',new TextEncoder().encode(x)))].slice(0,16).map(b=>b.toString(16).padStart(2,'0')).join('');
async function alphaBuf(x,keep){let c=null,k='';try{c=await caches.open('alpha1');k=await AKEY(x);const h=await c.match(k);if(h)return await audio().decodeAudioData(await h.arrayBuffer())}catch(e){c=null}
 if(now()<alphaBad||!navigator.onLine)throw Error('off');const r=await cloud({say:{x,v:'alpha'}},9000);if(!r.ok||!r.au){if(/^(asetup|akey|apaisa|code)$/.test(r.err||''))alphaBad=now()+600000;throw Error(r.err||'voice')}
 const u=atob(r.au),a=new Uint8Array(u.length);for(let i=0;i<u.length;i++)a[i]=u.charCodeAt(i);if(keep&&c)c.put(k,new Response(a.slice())).then(()=>c.keys()).then(K=>K.length>3000?Promise.all(K.slice(0,300).map(q=>c.delete(q))):0).catch(()=>{});return audio().decodeAudioData(a.buffer)}
async function sayAlpha(t,run,priv){if(C.voice!=='alpha'||!t||C.mute)return false;const X=t.split(/(?<=[।?!;])\s+/).filter(x=>x.trim()),Q=[],go=i=>{if(i<X.length&&!Q[i]){Q[i]=alphaBuf(X[i],!priv);Q[i].catch(()=>{})}};go(0);go(1);let at=0,any=false;cur=[];
 for(let i=0;i<X.length;i++){go(i);go(i+1);go(i+2);let b;try{b=await Q[i]}catch(e){if(run!==voiceRun)return true;lastErr=clock()+' Alpha: '+e.message;if(!any)return false;while(now()<at&&run===voiceRun)await sleep(30);return run!==voiceRun||{rest:X.slice(i).join(' ')}}
  if(run!==voiceRun)return true;const s=AC.createBufferSource();s.buffer=b;s.connect(gain);const w=Math.max(AC.currentTime+.03,AC.currentTime+(at-now())/1000+.06);s.start(w);cur.push(s);any=true;at=now()+(w-AC.currentTime+b.duration)*1000}
 while(now()<at&&run===voiceRun)await sleep(30);cur=[];return true}
// a question goes up a little, a happy line too; numbers stay calm
const tone=x=>/\?$/.test(x)?[1.04,1.07]:/!$/.test(x)?[1.07,1.09]:/\d.*\d/.test(x)?[1,1]:[1.05,1.02];
async function sayOne(t,run,priv){SAYT=t;SAYI=-1;sayAt=now();const al=await sayAlpha(t,run,priv);if(al===true)return true;if(al)t=al.rest;if(await sayEdge(t,run))return true;if(run!==voiceRun)return true;for(let i=0;i<10&&window.speechSynthesis&&!speechSynthesis.getVoices().length&&navigator.onLine&&!noVoices;i++)await sleep(150);if(window.speechSynthesis&&!speechSynthesis.getVoices().length)noVoices=true;const v=hiVoice();if(!v||!t||C.mute||!v.localService&&!navigator.onLine||now()<oneBad)return false;let any=false;
 SAYT=t;let si=0;for(const x of t.split(/(?<=[।?!])\s+/)){SAYI=si++;if(run!==voiceRun)return true;const r=await new Promise(ok=>{let st=false;const u=new SpeechSynthesisUtterance(x),a=setTimeout(()=>{if(!st)ok('late')},4000),b=setTimeout(()=>ok('long'),6000+x.length*160);const end=r=>{clearTimeout(a);clearTimeout(b);ok(r)};u.voice=v;u.lang='hi-IN';[u.rate,u.pitch]=tone(x);u.rate*=spRate();u.volume=+C.vol/100;u.onstart=()=>{st=true;any=true};u.onend=()=>end('');u.onerror=e=>end(e.error||'error');speechSynthesis.speak(u)});
  if(r&&run===voiceRun&&r!=='long'){speechSynthesis.cancel();lastErr=clock()+' voice: '+r;if(!any){oneBad=now()+60000;return false}}}
 return true}
// ---------------------------------------------------------------- names
const low=s=>s.trim().toLowerCase().replace(/\s+(ji|जी|sir|madam|mam|maam)$/,'').replace(/\s+/g,' ');
const find=n=>{const a=low(n),b=ST(a),f=a.split(' ')[0],g=b.split(' ')[0];return NAMES.find(x=>x[2].includes(a)||ST(x[1])===b)||NAMES.find(x=>x[2].includes(f)||ST(x[1])===g)};
const lat=p=>{const a=/^[\x20-\x7e]+$/.test(p.n)?p.n:(find(p.n)||[0,0,['Teacher']])[2][0];return a.replace(/\b[a-z]/g,c=>c.toUpperCase())};
const nameVoice=p=>{const f=find(p.n);return f?[f[0]]:hiVoice()?['hello',{t:p.n+' जी'}]:['hello']};
// ---------------------------------------------------------------- LCD and neck
let lcdHold=0,L0='',L1='';const fit=s=>{s=s.slice(0,16);return ' '.repeat((16-s.length)>>1)+s};
function lcd(a,b,ms=0){if(ms)lcdHold=now()+ms;else if(now()<lcdHold)return;L0=fit(a);L1=fit(b||'');$('lcd').textContent=L0.padEnd(16)+'\n'+L1.padEnd(16)}
const MO='Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec'.split(' ');
const clock=()=>{const d=new Date();return(d.getHours()%12||12)+':'+String(d.getMinutes()).padStart(2,'0')+(d.getHours()<12?' AM':' PM')};
const idle=()=>{const d=new Date();lcd(clock()+'  '+d.getDate()+' '+MO[d.getMonth()],C.mute?'Muted':'SHS Pirjhalar')};
const REST=12,N={p:0,t:REST,look:0,idle:0,nod:0,test:null};           // degrees: p>0 = person is to the camera's right, t>0 = up
let H={uno:''};
function neck(box,w,h,dt){if(N.test)return;const mount=C.mount&&H.uno;
 if(box){const ax=((box.x+box.width/2)/w-.5)*60,ay=(.5-(box.y+box.height/2)/h)*60*h/w;N.idle=now();
  if(mount){const k=clampN(dt/420,.12,.6);if(Math.abs(ax)>5)N.p=clampN(N.p+ax*k,-80,80);if(Math.abs(ay)>5)N.t=clampN(N.t+ay*k,-20,50)}
  else{if(Math.abs(ax-N.p)>5)N.p=ax;if(Math.abs(ay-N.t)>4)N.t=clampN(ay,-20,50)}}
 else if(now()-N.idle>2500&&now()-N.look>(mount?2600:3200)){N.look=now();const S=[0,-35,0,35];N.i=((N.i||0)+1)%4;N.p=S[N.i];N.t=N.i===0?REST:REST+6}}
function neckOut(){const nod=now()<N.nod?Math.sin((N.nod-now())/95)*6:0,p=N.p,t=N.t+nod;$('np').setAttribute('transform',`rotate(${(-p).toFixed(1)} 68 88)`);$('nt').setAttribute('cy',(62-t*.75).toFixed(1));
 const a=Math.abs(N.p)<6?'':Math.round(Math.abs(N.p))+'° '+(N.p>0?'left':'right'),b=Math.abs(N.t-REST)<7?'':N.t>REST?'up':'down';$('gt').textContent='Neck '+([a,b].filter(Boolean).join(', ')||'straight');
 if(H.uno&&!out.busy){const q={P:clampN(90+(C.rp?1:-1)*p,10,170),T:clampN(90+(C.rt?-1:1)*t,30,150),L0,L1},s=JSON.stringify(q);if(s!==out.s||now()-out.at>4000){out.s=s;out.at=now();out.busy=true;api('uno',q).catch(()=>{}).finally(()=>out.busy=false)}}}
const out={s:'',at:0,busy:false};setInterval(neckOut,70);
// ---------------------------------------------------------------- face engine
const TH=.5,GAP=.05,cv=$('cv'),cx=cv.getContext('2d'),vid=document.createElement('video');vid.muted=true;vid.playsInline=true;const sn=document.createElement('canvas'),sx=sn.getContext('2d',{willReadFrequently:true});
let S,INFO={},OPT,T=[],last={},E=null,lastSeen=0,L=null,running=false,hold=0;const HOLD=1500;
const zero=()=>{S={f:0,k:0,u:0,ms:[],dm:[],mx:0,names:{},near:[]}};zero();
const dist=(a,b)=>{let s=0;for(let i=0;i<128;i++)s+=(a[i]-b[i])**2;return Math.sqrt(s)},near=(p,d)=>avg(p.d.map(q=>dist(q,d)).sort((a,b)=>a-b).slice(0,3));
function match(d){const r=P.map(p=>({n:p.n,v:near(p,d)})).sort((a,b)=>a.v-b.v);if(!r.length)return null;const ok=r[0].v<TH&&(!r[1]||r[1].v-r[0].v>=GAP);return{n:ok?r[0].n:null,v:r[0].v}}
const feet=b=>Math.round(277*(cv.width/640)/b.width*10)/10;            // a face is about 6 inch wide
const big=(a,b)=>{a=fixN(a);b=b&&fixN(b);const h=esc(a)+(b?`<small>${esc(b)}</small>`:'');if($('big').innerHTML!==h)$('big').innerHTML=h};
async function loadAI(){const F=faceapi;try{await F.tf.setBackend('webgl');await F.tf.ready()}catch(e){}if(F.tf.getBackend()!=='webgl'){await F.tf.setBackend('cpu');await F.tf.ready()}INFO.be=F.tf.getBackend();
 OPT=new F.TinyFaceDetectorOptions({inputSize:512,scoreThreshold:.4});await Promise.all([F.nets.tinyFaceDetector,F.nets.faceLandmark68Net,F.nets.faceRecognitionNet].map(n=>n.loadFromUri('/m')));
 const c=document.createElement('canvas');c.width=640;c.height=480;c.getContext('2d').fillRect(0,0,640,480);await F.nets.tinyFaceDetector.locateFaces(c,OPT);const s=document.createElement('canvas');s.width=s.height=150;s.getContext('2d').fillRect(0,0,150,150);await F.nets.faceLandmark68Net.detectLandmarks(s);await F.nets.faceRecognitionNet.computeFaceDescriptor(s)}
async function cam(id){if(vid.srcObject)vid.srcObject.getTracks().forEach(t=>t.stop());const V={width:{ideal:640},height:{ideal:480}};let s;try{s=await navigator.mediaDevices.getUserMedia({audio:false,video:id?{...V,deviceId:{exact:id}}:V})}catch(e){if(!id)throw e;s=await navigator.mediaDevices.getUserMedia({audio:false,video:V})}
 vid.srcObject=s;await vid.play();cv.width=vid.videoWidth;cv.height=vid.videoHeight;INFO.cam=vid.videoWidth+'x'+vid.videoHeight;const tr=s.getVideoTracks()[0];tr.onended=()=>{INFO.lost=true};INFO.lost=false;
 const d=(await navigator.mediaDevices.enumerateDevices()).filter(x=>x.kind==='videoinput'),c=tr.getSettings().deviceId;$('cam').innerHTML=d.map(x=>`<option value="${esc(x.deviceId)}" ${x.deviceId===c?'selected':''}>${esc(x.label||'Camera')}</option>`).join('')}
const CE=e=>({NotAllowedError:'The camera is not allowed. Press the camera sign at the top, choose Allow, then press START.',NotFoundError:'Webcam not found. Unplug the USB, plug it in again, then press START.',NotReadableError:'Another program is using the webcam. Close it, then press START.'}[e.name]||'Camera did not open: '+e.name);
function draw(){const w=cv.width,h=cv.height;cx.save();cx.translate(w,0);cx.scale(-1,1);cx.drawImage(vid,0,0,w,h);cx.restore();cx.font='700 21px "Segoe UI",Arial';for(const t of T){if(t.seen&&now()-t.seen>1300)continue;const b=t.box,x=w-b.x-b.width,c=E?'#ffd04a':t.name?'#2fd489':t.name===''?'#ff8e62':'#ffd04a',s=E?'':(t.name?lat(P.find(p=>p.n===t.name)||{n:t.name}):t.name===''?'Unknown':'...')+'  '+feet(b)+' ft';cx.strokeStyle=c;cx.lineWidth=t===L?8:3;cx.strokeRect(x,b.y,b.width,b.height);if(s){const m=cx.measureText(s).width+14,y=Math.max(0,b.y-30);cx.fillStyle=c;cx.fillRect(x-2,y,m,30);cx.fillStyle='#0a131d';cx.fillText(s,x+5,y+22)}}requestAnimationFrame(draw)}
async function rec(b){const[fc]=await faceapi.extractFaces(sn,[b.box]),x=faceapi.extendWithFaceLandmarks({detection:b},await faceapi.nets.faceLandmark68Net.detectLandmarks(fc)),[ac]=await faceapi.extractFaces(sn,[x.alignedRect.box]);return faceapi.nets.faceRecognitionNet.computeFaceDescriptor(ac)}
const mid=b=>[b.x+b.width/2,b.y+b.height/2],area=b=>b.width*b.height,push=(a,v,n)=>{a.push(v);if(a.length>n)a.shift()};
// ---------------------------------------------------------------- learning a face
const STEP=[['seedha','Look straight at the camera'],['daaye','Look a little to the right'],['baaye','Look a little to the left'],['upar','Look a little up'],['neeche','Look a little down']];
function nameHint(){const v=$('nm').value.trim();$('nk').innerHTML=!v?'':find(v)?'✓ "'+esc(find(v)[1])+' जी" is ready in her voice':'This name is not recorded yet. '+(hiVoice()?'She will use another voice for it.':'She will only say "Namaste" for now.')}
$('nm').oninput=nameHint;
$('en').onclick=()=>{if(E){E=null;T=[];endE('Stopped.');if(learnEnd)learnEnd({ok:false,msg:'Stopped at the machine'});return}const n=$('nm').value.trim();if(!n){$('ens').textContent='Type the name first.';$('nm').focus();return}if(!$('ok').checked){$('ens').textContent='Tick the written agreement box first.';$('ok').focus();return}hush();E={n,s:0,c:0,d:[],t:0,t0:0};$('en').textContent='Stop';step()};
function endE(t){$('en').textContent='Learn';$('pb').style.width=0;$('ens').textContent=t}
function step(){E.c=0;E.t=now()+1900;E.t0=now();speak([STEP[E.s][0]]);$('ens').textContent=STEP[E.s][1]}
function enrol(r,two){const t=now();big(two?'Only one person in front, please':STEP[E.s][1],(E.s*3+E.c)+' / 15');lcd(two?'One person only':'Look: '+['straight','right','left','up','down'][E.s],(E.s*3+E.c)+' / 15');if(two){E.t0=t;r=null}if(t>E.t&&r&&r.detection.box.width>=70&&r.detection.score>.55){E.d.push(r.descriptor);E.c++;E.t=t+350}
 $('pb').style.width=(100*(E.s*3+E.c)/15)+'%';if(E.c>=3||t-E.t0>11000){E.s++;if(E.s<5)return step();
 const d=E.d.map(a=>({a,m:E.d.map(b=>dist(a,b)).sort((x,y)=>x-y)[Math.floor(E.d.length/2)]})).filter(x=>x.m<.5).map(x=>x.a),n=E.n,et=E.tid;E=null;
 if(d.length<8){speak(['phir']);endE('Only '+d.length+' clear pictures. Try again in good light, 3 feet away.');if(learnEnd)learnEnd({ok:false,msg:'Only '+d.length+' clear pictures. Try again in good light, 3 feet away'});return}
 const old=P.find(p=>p.n.toLowerCase()===n.toLowerCase());const tid=et||(typeof teacherOf==='function'&&(teacherOf(n)||{}).id)||null,tt=TL.find(t=>t.id===tid);P=P.filter(p=>p!==old&&!(tid&&p.tid===tid));faceKnown(tid,true);P.push({n,d,tid,k:tt&&tt.k!=null?tt.k:old?old.k:null,ok:new Date().toISOString().slice(0,10)});save();ppl();T=[];last={};L=null;hold=t+3200;speak(['yaad']);$('nm').value='';$('ok').checked=false;nameHint();endE('Learnt '+n+' ('+d.length+' samples).');if(learnEnd)learnEnd({ok:true,msg:d.length+' samples'})}}
function ppl(){$('ppl').innerHTML=P.length?'<table><tr><th>Name</th><th>Work left</th><th></th></tr>'+P.map((p,i)=>`<tr><td>${esc(p.n)}${find(p.n)?'':' <span class="m">(no voice)</span>'}</td><td><input type="number" min="0" max="99" style="width:84px;padding:6px 8px" data-k="${i}" value="${p.k??''}" ${p.tid&&LK.ok?'disabled title="Comes from SHSP"':''} placeholder="-" aria-label="${esc(p.n)} work left"></td><td><button class="x" data-i="${i}">Remove</button></td></tr>`).join('')+'</table>':'<p class="m">No face has been learnt yet.</p>'}
$('ppl').onclick=e=>{const i=e.target.dataset.i;if(i==null)return;if(e.target.dataset.y){const n=P[+i].n;faceKnown(P[+i].tid,false);P.splice(+i,1);delete last[n];T=[];L=null;save();ppl()}else{e.target.dataset.y=1;e.target.textContent='Sure?';setTimeout(ppl,3000)}};
$('ppl').onchange=e=>{const i=e.target.dataset.k;if(i!=null){const v=e.target.value.trim();P[+i].k=v===''?null:clampN(Math.round(+v)||0,0,99);save()}};
// ---------------------------------------------------------------- greeting
const today=()=>new Date().toLocaleDateString('en-CA'),school=()=>C.again==='din',AGAIN=()=>(school()?5:+C.again)*60000;
const fresh=()=>{if(day.d!==today())day={d:today(),m:{},g:{}};day.g=day.g||{};day.m=day.m||{};return day};
// school rule: once in the morning, once after 2 pm, otherwise only when asked
const noon=()=>new Date().getHours()>=+C.dop,due=n=>{const g=fresh().g[n]||{};return noon()?!g.b&&!(g.a&&Date.now()-g.a<36e5):!g.a};
let lastHello=-1e9,lastKnown=-1e9;
const done=(x,t)=>school()&&x.name?!due(x.name):x.fin&&t-x.fin<AGAIN()||x.name&&t-(last[x.name]||-1e9)<AGAIN()||school()&&x.name===''&&(t-lastHello<AGAIN()||t-lastKnown<60000||t-x.born<3000);   // a face she does not know for a moment is mostly the same person turning round

async function greet(x){const p=P.find(q=>q.n===x.name);if(!p){lastHello=now();lcd('Namaste','Welcome',3500);hist('Unknown person','Namaste');await speak(['hello']);return}
 last[p.n]=now();greeted++;const a=nameVoice(p),n=lat(p);let second=false;if(school()){const g=fresh().g[p.n]=day.g[p.n]||{};if(noon()){second=!!g.a;g.b=Date.now()}g.a=g.a||Date.now();save();if(second&&!(p.k>0)){lcd(n+' ji',p.k===0?'All work done':clock(),3000);return}}N.nod=now()+1100;lcd('Namaste',n+' ji',60000);let txt='Namaste, '+n+' ji';
 const k=p.k,say=k!=null&&C.kaam;fresh();const wish=C.mot&&!day.m[p.n]?dayWish(p.n):'',mot=C.mot&&(!(k>0)||wish)&&!day.m[p.n];
 const t2=()=>{if(k!=null)lcd(k?'Work left: '+k:'All work done',n+' ji',4200);else lcd('Namaste',n+' ji',2500)};
 hist(n,k!=null?(k?'Work left: '+k:'all work done'):'Namaste');await speak(a);t2();if(say)await speak(['k'+Math.min(k,11)]);if(mot){day.m[p.n]=1;save();await speak(wish?[{t:wish}]:['m'+(1+Math.floor(Math.random()*6))])}}
let histT=0;const H5=[];function hist(a,b){H5.unshift('<div>'+clock()+' <b>'+esc(a)+'</b> '+esc(b)+'</div>');H5.length=Math.min(3,H5.length);clearTimeout(histT);histT=setTimeout(()=>{H5.length=0;$('log').innerHTML='';$('hd').textContent=''},180000);$('log').innerHTML=H5.join('')}const note=t=>{lastErr=clock()+' '+t;hist('Note:',t)};
// one person at a time: stay on L until the greeting is over, then move to the next one
function pick(A,t){if(A.some(x=>x.name))lastKnown=t;asker();if(busy())return;if(L&&L.said&&L.over&&L.name&&school()&&t-L.over>5000&&due(L.name)){L.said=0;L.fin=0;L.from=t}if(L){const here=A.includes(L);if(!here&&(t-L.seen>3000||t-L.seen>1200&&A.some(x=>!done(x,t))))L=null;else if(here&&(L.said?L.over&&t-L.over>HOLD:t-L.from>6000)){L.fin=t;const n=A.filter(x=>x!==L&&!done(x,t)).sort((a,b)=>area(b.box)-area(a.box))[0];if(n){L=n;L.from=t;L.said=0}}}
 if(!L){const n=A.filter(x=>!done(x,t)).sort((a,b)=>area(b.box)-area(a.box))[0]||A[0];if(n){L=n;L.from=t;L.said=L.over=done(n,t)?t:0}}
 if(!SG&&L&&!L.said&&!done(L,t)&&L.name!==null&&t>hold&&t>=follow&&A.includes(L)&&feet(L.box)<=+C.far&&(L.name||P.length&&t-L.born>1000)){const x=L;x.said=t;x.over=0;greet(x).finally(()=>{x.over=now()})}}
const busy=()=>asking||!!LM;
// any movement in the picture (not while the neck itself turns)
const mc=document.createElement('canvas'),mx=mc.getContext('2d',{willReadFrequently:true});mc.width=32;mc.height=24;let mp=null;
function moving(){mx.drawImage(vid,0,0,32,24);const d=mx.getImageData(0,0,32,24).data,a=new Uint8Array(768);let n=0;for(let i=0;i<768;i++){a[i]=(d[4*i]+d[4*i+1]*2+d[4*i+2])>>2;if(mp&&Math.abs(a[i]-mp[i])>22)n++}mp=a;if(n>12&&n<600&&!(C.mount&&H.uno&&now()-N.look<2500))moveAt=now()}
let HB=0;async function loop(){let prev=now();for(;;){const t00=now();HB=t00;if(LOOKING){await sleep(120);continue}try{if(vid.videoWidth&&!INFO.lost){let t=now();sn.width=vid.videoWidth;sn.height=vid.videoHeight;sx.drawImage(vid,0,0);moving();
 const D=(await faceapi.detectAllFaces(sn,OPT)).sort((a,b)=>b.box.area-a.box.area).slice(0,6),t1=now();push(S.dm,t1-t,60);
 if(E){L=null;T=D.slice(0,1).map(b=>({box:b.box}));const two=D[1]&&D[1].box.area>.45*D[0].box.area;const r=D[0]&&!two?{detection:D[0],descriptor:await rec(D[0])}:null;if(E)enrol(r,two)}
 else{const A=[];for(const b of D){const c=mid(b.box);let o=null,q=1e9;for(const x of T)if(!A.includes(x)){const m=mid(x.box),d=Math.hypot(m[0]-c[0],m[1]-c[1]);if(d<b.box.width*(t1-x.seen>900?1.3:.9)&&d<q){q=d;o=x}}if(!o)o={h:[],name:null,at:0,born:t1};o.box=b.box;o.b=b;o.seen=t1;A.push(o)}
  T=A.concat(T.filter(x=>!A.includes(x)&&x.seen&&t1-x.seen<3000));S.mx=Math.max(S.mx,A.length);
  const need=x=>(x===L?0:2)+(x.name===null?0:1),todo=A.filter(x=>x.name===null||t1-x.at>2500).sort((a,b)=>need(a)-need(b)||a.at-b.at).slice(0,2);
  for(const x of todo){t=now();const de=await rec(x.b),m=match(de);grow(x,m,de);x.at=now();push(S.ms,x.at-t,60);push(x.h,m&&m.n||'',3);x.v=m?m.v:9;S.f++;if(m)push(S.near,m.v,60);if(m&&m.n){S.k++;S.names[m.n]=(S.names[m.n]||0)+1}else S.u++;
   const top=x.h.find(y=>x.h.filter(z=>z===y).length>=2);if(top!==undefined&&(top||x.h.length===3)){x.name=top;if(top)x.was={n:top,at:now()}}else if(x.name&&m&&m.n!==x.name)x.name=null}
  for(const x of A)if(x.name)for(const y of A)if(y!==x&&y.name===x.name)(x.v<=y.v?y:x).name=null;
  if(A.length)lastSeen=faceAt=t1;pick(A,now());const left=A.filter(x=>x!==L&&!done(x,t1)).length;
  if(!asking&&!SG){if(DEMO)big('साथी','Demo: ask about the made-up school');else if(L&&A.length){const n=L.name?lat(P.find(p=>p.n===L.name)||{n:L.name}):'',f=feet(L.box);big(n?'Namaste, '+n+' ji':L.name===''?(P.length?'Unknown person':'I can see a face'):'Looking...',!P.length?'type the name on the right and press Learn':f>+C.far?'too far ('+f+' feet), please come closer':A.length>1?A.length+' people. '+(left?left+' still waiting':'all greeted'):'')
    if(now()>lcdHold)n?lcd(n+' ji',now()<follow?'Listening':clock()):lcd('Looking...',clock())}
   else if(A.length)big('Looking...');else if(t1-lastSeen>900){big('Nobody in view','please come in front of the camera');if(t1-lastSeen>4000&&!talking)lcdHold=0;idle()}}}
 const g=E?T[0]:L&&now()-L.seen<1200?L:null;neck(g&&g.box,sn.width,sn.height,now()-prev);prev=now()}
 else{big('Camera not found','check the USB cable, trying again by myself');lcd('Camera not found','Check the USB');T=[];L=null;await sleep(3000);await cam(C.cam).catch(()=>{})}
 }catch(e){console.error(e);big('Problem: '+e.message);await sleep(1000)}
 show();await sleep(Math.max(25,(C.mount&&H.uno?110:160)-(now()-t00)))}}
let shT=0;function show(){if(now()-shT<1000)return;shT=now();if(!$('rd').open)return;const r=[['Faces checked',S.f+' times'],['Names recognised',S.f?S.k+' ('+Math.round(100*S.k/S.f)+'%)':'0'],['Said unknown',S.u],...Object.entries(S.names).map(([n,c])=>['- '+esc(n),c+' times']),['Most at one time',S.mx+' people'],['Time to find a face',S.dm.length?Math.round(avg(S.dm))+' ms':'-'],['Time for one name',S.ms.length?Math.round(avg(S.ms))+' ms':'-'],['Match (below 0.50 is good)',S.near.length?avg(S.near).toFixed(2):'-'],['Camera',INFO.cam||'-'],['Chip',INFO.be||'-'],['Uno',H.uno?H.uno+(H.lcd?', LCD '+H.lcd:', no LCD'):'no'],['Version',H.ver||'-']];$('rs').innerHTML=r.map(x=>`<tr><td>${x[0]}</td><td>${x[1]}</td></tr>`).join('')}
// ---------------------------------------------------------------- questions
let asking=false;
// names of teachers are told only to a teacher whom Saathi knows
const sayName=n=>{const f=find(n);return f?'b_'+f[0].slice(2):{t:n+' जी'}};
async function reply(q,woke=true){const raw=q;FHOLD=null;HRAW='';const em=emgQ(q);if(em&&(woke||!EMSOFT.test(em.k))){await emgSay(q,em);return true}if(ACT){const x=await actNext(q);if(x){await actSay(q,x);return true}}q=hear2(mish(q));HRAW=q===raw?'':raw;CURQ=q;const cd=await careDo(q)||await hrdDo(q);if(cd&&cd.r){LASTQ={q,at:now(),k:cd.k};await actSay(q,cd.r);return true}const sq=songQ(q);if(sq){await songDo(sq,q);logq(q,'song',sq.a);LASTQ={q,at:now(),k:'say'};return true}const on=brainOn();if((on||C.shcode&&FX)&&(!local1(q)||lang(q)==='en')){const b=await brain(q,woke);if(b!==null)return b;if(!woke&&on)return false}
 KNOWN=!!(L&&L.name&&now()-L.seen<5000);const r=answer(q);let k=r.k.map(x=>x.name?sayName(x.name):x),a=r.a;if(!/^(V|MUTE|UNMUTE|javab|KAAM|FILM|INTRO)/.test(k[0])){const x=schoolAnswer(q,k[0]==='nahipata'||k[0]==='office'||k[0]==='hello'?.58:.74);if(x)return saySchool(q,x)}if(k[0]==='MAUSAM')return weather(q);if(k[0]==='nahipata'&&C.shcode&&(!navigator.onLine||!LK.ok)){hist(q,'→ no internet');lcd('No internet','',5000);await speak([{t:pickV('offl',['अभी इंटरनेट नहीं चल रहा है, इसलिए यह नहीं बता सकती। समय, तारीख, छुट्टी, कक्षा के शिक्षक और गणित के सवाल अभी भी पूछ सकते हैं।','इसके लिए इंटरनेट चाहिए, जो अभी बंद है। स्कूल की आम बातें मैं बिना इंटरनेट के भी बता सकती हूँ।'])}]);return}if(k[0]==='nahipata'&&(C.aicode.length>=8||C.shcode&&LK.ok))return askAI(q);if(k[0]==='FILM'||k[0]==='INTRO'){await show2(k[0]==='FILM'?'film':'intro');return}
 if(k[0]==='KAAM'){const p=L&&L.name&&P.find(x=>x.n===L.name);k=[!p?'dekhkar':p.k==null?'kaamnahi':'k'+Math.min(p.k,11)];a=p&&p.k!=null?'Work left: '+p.k:LINES[k[0]]}
 if(/^(V|MUTE|UNMUTE)/.test(k[0])){const c=k[0],v=+C.vol;let say='theek',t;if(c==='MUTE'){hist(q,'→ muted');lcd('OK','Muted',3000);await speak(['chup']);C.mute=true}else{C.mute=false;if(c==='UNMUTE')say='bolungi';else C.vol=String(c==='VMAX'?100:clampN(v+(c==='VUP'?20:-20),20,100));vol();t=c==='UNMUTE'?'speaking again':'Volume '+C.vol;hist(q,'→ '+t);lcd('OK',t,3000);await speak([say])}vol();mute();document.querySelector('[data-s=vol]').value=C.vol;save();return}
 hist(q,'→ '+a);big(q,a);lcd(/^[\x20-\x7e]{1,16}$/.test(a)?'Answer:':'Saathi',/^[\x20-\x7e]{1,16}$/.test(a)?a:'speaking',9000);await speak(k);lcdHold=now()+1200}
const show2=async k=>{lcd(k==='film'?'SAATHI ONLINE':'I am Saathi','Naman Chouhan',60000);N.nod=now()+900;hist('Introduction',k==='film'?'film style':'');big('साथी',k==='film'?'film style introduction':'introduction');await speak([k]);lcdHold=0};
async function withAsk(f){if(asking){hush();return}asking=true;earOff();hush();while(talking)await sleep(20);try{await f()}catch(e){console.error(e);note(e.message)}asking=false;if(L){L.over=now();L.fin=now()}}
const SR=window.SpeechRecognition||window.webkitSpeechRecognition;
const listen=()=>new Promise((ok,no)=>{const r=new SR();let g='',er='';r.lang=earLang();r.interimResults=true;r.maxAlternatives=1;const t=setTimeout(()=>r.stop(),9000);r.onresult=e=>{g=[...e.results].map(x=>x[0].transcript).join(' ');big(g,'listening...')};r.onerror=e=>er=e.error;r.onend=()=>{clearTimeout(t);er&&er!=='no-speech'&&!g?no(Error(er)):ok(g.trim())};r.start()});
// ---------------------------------------------------------------- internet: weather, and the school's own AI server (class-ai). The AI key stays on that server.
const AIU='https://ujnzzusksdaecruoazvc.supabase.co/functions/v1/class-ai',AIP='sb_publishable_bXqJkc16byCmiTCZyZbNfw_kuKOUXg7';
const aiOn=()=>(C.aicode.length>=8||!!C.shcode&&LK.ok)&&navigator.onLine,who=()=>C.shcode&&LK.ok?{'x-saathi-key':C.shcode}:{'x-class-code':C.aicode};
async function cloud(b,ms){try{const r=await fetch(C.shcode&&LK.ok?AIU.replace('class-ai','saathi-ai'):AIU,{method:'POST',signal:AbortSignal.timeout(ms),headers:{'Content-Type':'application/json',apikey:AIP,...who()},body:JSON.stringify(b)}),j=await r.json().catch(()=>({}));return r.ok?j:{err:j.e||'ai'}}catch(e){return{err:navigator.onLine?e.name==='TimeoutError'?'der':'door':'net'}}}
const AE={setup:'The AI key is not set on the server.',code:'The AI code is not correct. Type it again in Settings.',paisa:'The AI balance is finished.',key:'There is a problem with the AI key.',limit:'The AI limit is reached.',vyast:'AI is busy, ask again in a while.',der:'AI took too long.',net:'No internet.',door:'Could not reach the AI server.'};
async function voiceOf(t,p){if(C.one)return[{t,p:!!p}];
 return hiVoice()?t.split(/(?<=[।?!.])\s+/).filter(Boolean).map(x=>({t:x})):[]}
async function askAI(q){fresh();if((day.ai||0)>=+C.ailim){note('The '+C.ailim+' AI questions for today are used up.');await speak(['nahipata']);return}
 big(q,'thinking...');lcd('Thinking...','',40000);const w=speak(['eksec']),r=await cloud({q,topic:'विद्यालय कार्यालय में पूछा गया सामान्य सवाल'},24000);
 if(r.err){await w;note(AE[r.err]||'No answer from AI ('+r.err+').');lcd('No answer now','',3000);await speak([r.err==='net'||r.err==='door'?'netband':'nahipata']);return}
 day.ai=(day.ai||0)+1;save();if(!r.ok||!r.a){await w;hist(q,'→ AI has no answer');lcd('No answer now','',3000);await speak(['nahipata']);return}
 const v=await voiceOf(r.a);await w;hist(q,'→ '+r.a);big(q,r.a);lcd('Answer','speaking',40000);if(v.length)await speak(v);else{note('The answer is on the screen. Chrome has no Hindi voice.');await sleep(4000)}lcdHold=now()+1000}
async function weather(q){lcd('Weather','checking...',12000);let j;try{j=await(await fetch('https://api.open-meteo.com/v1/forecast?latitude=23.05&longitude=75.37&current=temperature_2m&daily=precipitation_probability_max&forecast_days=1&timezone=Asia%2FKolkata',{signal:AbortSignal.timeout(9000)})).json()}catch(e){note('The weather did not load.');await speak(['netband']);return}
 const t=Math.round(j.current.temperature_2m),b=(j.daily.precipitation_probability_max||[0])[0]||0;hist(q,'→ '+t+'°C, rain '+b+'%');big(q,t+'°C, chance of rain '+b+'%');lcd('Weather: '+t+' C','Rain '+b+'%',9000);await speak(['tapman',...num(t),'degree',b>=50?'barish':'nobarish'])}
// ---------------------------------------------------------------- listening by itself: "Saathi, kitne baje hain"
const WAKE=RX(/(साथी|साथि|साती|सारथी|साथियों|साथ ही|सथी|शाथी|saathi|sathi|sati|sathee)/gi);// "Saathi" is often written down a little wrong; those words count only at the start of a sentence
const WAKE0=RX(/^(साथ|साथे|साठी|हाथी|साक्षी|सांथी|साथिया|सती|सारथि|साथ में|सा थी)(?=\s|$)/);
const wakeAt=t=>{WAKE.lastIndex=0;const m=[...t.matchAll(WAKE)].pop();if(m)return m;const z=t.match(WAKE0);return z&&Object.assign(z,{index:0})};
let expect=0;                             // she has just asked something: the next words are for her
const TALKMS=60000;                       // after an answer: one minute without saying her name again
let earLive=0,EAR=null,earWait=0,earT=0,follow=0,earBad='',earTxt='';
let moveAt=-1e9,faceAt=-1e9;const EST={st:0,res:0,heard:0,wake:0,err:''};
// somebody is around: a face or any movement before the camera in the last minute
const around=()=>now()-Math.max(moveAt,faceAt)<60000;
const wantEar=()=>{if(talking&&window.EARCUT)return false;if(!SR||C.sun==='band'||!running||asking&&!longTalk||E||now()<earWait||document.hidden)return false;if(asking)return true;return C.sun==='hamesha'||!!SG||!!PIECE||!!LM||now()<follow||around()};
function earOff(){const r=EAR;EAR=null;clearTimeout(earT);if(r)try{r.abort()}catch(e){}}
// how long to wait after the last word: a sentence that sounds finished is answered at once, a half one gets time
const DONER=RX(/(^| )(है|हैं|हूं|हूँ|था|थे|थी|थीं|बताओ|बताइए|बताइये|बताना|बता दो|सुनाओ|सुनाइए|दो|दीजिए|देना|करो|कीजिए|गया|गए|गई|आए|आये|आया|आई|लगेगा|खुलेगा|खुलेगी|रहा|रही|रहे|होगा|होगी|होंगे|चाहिए|लिखो|भेजो|सकते|सकती|सकता|पढाता|पढाती|पढाते|बाकी|हो)$/);
const HALFR=RX(/(^| )(का|की|के|को|में|से|ने|पर|और|या|कि|तो|एक|कितन\S*|कौन|कौन से|कौन सी|कौनस\S*|किस|किसक\S*|किसने|किन|कैस\S*|मुझे|मेर\S*|हमार\S*|इस|उस|आज|कल|अभी|क्लास|कक्षा|सबसे|ज्यादा|लिए|बारे|जो|जब|टीचर|जनवरी|फरवरी|मार्च|अप्रैल|मई|जून|जुलाई|अगस्त|सितंबर|अक्टूबर|नवंबर|दिसंबर|\d+ ?(th|वी|वीं)?)$/);
const SHORTR=RX(/^(हां|हाँ|जी|जी हां|नहीं|ना|ओके|ठीक है|हेलो|हैलो|नमस्ते|नमस्कार|धन्यवाद|थैंक यू|बस|सही है|हां भेजो|हां लिखो|हां बताओ|बताओ|सुनाओ|और बताओ|रहने दो)$/),wc=t=>t.split(' ').filter(Boolean).length;
const halfSaid=g=>{const{q}=cutq(g);return!q?false:!SHORTR.test(q)&&(wc(q)<2||q.split(' ').pop()===ST('क्या')&&wc(q)<3||HALFR.test(q))};
function waitMs(g){const{q}=cutq(g);if(!q)return 1100;if(SHORTR.test(q))return 550;if(ACT)return 1400;if(wc(q)>2&&!halfSaid(g)&&(meLike(q)||howQ(q)||gkQ(q)||clQ(q)))return 700;if(wc(q)>1&&!halfSaid(g)){const o=orderQ(q);if(o)return/^(msg|note|task|remind)$/.test(o.f)&&!o.a&&!(/list|cancel|mine|absent|fees/.test(o.part)||o.f==='msg'&&o.part==='good')?1700:/^(msg|note|task)$/.test(o.f)?1100:800}if(DONER.test(q)&&wc(q)>1)return 650;if(now()<expect)return 900;if(CTX&&wc(q)<7&&ctxOf(q))return 900;if(wc(q)>2&&trained(q)&&!halfSaid(g))return 600;if(halfSaid(g))return 2300;return wc(q)>2&&(quick(q)||local(q)||localFind(q))?600:1000}
// a piece of a sentence that the phone closed too early is kept for a moment and joined with the next piece
let PIECE=null,holdT=0;
function take(g,alt,fin){clearTimeout(holdT);const h=PIECE&&now()-PIECE.at<7000?PIECE:null;PIECE=null;if(h){g=h.g+' '+g;alt=[]}
 const c=cutq(g),mine=!!c.m||now()<follow||direct(c.q)||facing(),wake=!!c.m&&!c.q;
 if(fin&&!ACT&&now()>=expect&&mine&&(h?h.n:0)<2&&(wake||halfSaid(g))){const k=PIECE={g,at:now(),n:(h?h.n:0)+1};$('hd').textContent='Heard: '+g+' ...';
  const end=()=>{if(PIECE!==k)return;if(earTxt&&now()-k.at<6000){holdT=setTimeout(end,400);return}PIECE=null;const n=wc(c.q);heard(g,alt,n>0&&n<3)};holdT=setTimeout(end,wake?800:2200);return}
 heard(g,alt)}
// the tail of her own voice: never counted, least of all as the "हाँ भेजो" she has just asked for. When she waits for an answer, the same words from a person do count.
const echo=g=>{const t=norm(g),d=now()-lastTalk;return ACT||now()<expect?d<550&&norm(SAYT).includes(t):d<3500&&wc(t)>2&&norm(SAYT).includes(t)};
function ear(){const r=EAR=new SR();r.lang=earLang();r.continuous=true;r.interimResults=true;r.maxAlternatives=4;earTxt='';let base=0,cut=0;const at=now();EST.st++;earLive=now();
 r.onstart=()=>{earBad=''};
 r.onresult=e=>{if(EAR!==r)return;let g='',fin=true,alt=[];for(let i=base;i<e.results.length;i++){const R=[...e.results[i]].map(x=>x.transcript);g+=' '+(R.find(x=>wakeAt(norm(x)))||R[0]);fin=e.results[i].isFinal;alt=R}EST.res++;earLive=now();const W=g.trim().split(/\s+/).filter(Boolean);if(!W.length)return;
  const used=()=>{earTxt='';if(fin){base=e.results.length;cut=0}else cut=W.length};
  if(SG&&!talking&&!asking&&(!SG.p||SG.w>now())){const k=songHear(W.slice(cut),cut?[]:alt,fin);if(k===1){used();return}if(k===2&&!cut){const i=W.findLastIndex(x=>wakeAt(norm(x)));if(i>0)cut=i}else if(k!==2&&!SG.p){if(fin)used();return}}
  if(talking){if(!spokeChup&&[g,...[...e.results].slice(base).flatMap(x=>[...x].map(y=>y.transcript))].some(stopSaid)){used();if(ACT&&RX(/रहने दो|रद्द|कैंसिल|मत भेज/).test(norm(g))){ACT=null;actCall({a:'no'})}stopTalk()}return}
  if(now()-lastTalk<350){used();return}
  const z=W.slice(cut).join(' ');if(!z||echo(z)){if(fin||z)used();return}
  if(z===earTxt&&!fin)return;earTxt=z;$('hd').textContent='Heard: '+(PIECE?PIECE.g+' ':'')+z;if(wakeAt(norm(z)))lcd('Yes?','Listening',3000);
  const go2=()=>{if(EAR!==r)return;const a=cut?[]:alt;used();take(z,a,fin)};clearTimeout(earT);clearTimeout(preT);if(fin)go2();else{const all=PIECE?PIECE.g+' '+z:z,w=waitMs(all);earT=setTimeout(go2,w);preT=setTimeout(()=>EAR===r&&pre(all),w<800?150:400)}};
 r.onerror=e=>{const c=e.error;if(c!=='no-speech'&&c!=='aborted')EST.err=c;if(c==='network'){earBad='No internet';earWait=now()+(window.PHONE?2500:15000)}else if(c==='not-allowed'||c==='service-not-allowed'){earBad='Allow the mic';earWait=now()+60000}else if(c==='audio-capture'){earBad='No mic';earWait=now()+(window.PHONE?4000:15000)}else if(c!=='no-speech')earWait=now()+400};
 r.onend=()=>{clearTimeout(earT);if(EAR===r)EAR=null;const q=now()-at<400?500:window.PHONE?30:200;earWait=Math.max(earWait,now()+q);setTimeout(earTick,q+10)};
 try{r.start()}catch(e){EAR=null;earWait=now()+2000}}
let spokeChup=false,longTalk=false,preT=0;
// stopping her in the middle: by a word, by the Stop button, or by touching the picture. The next question needs no name for a minute.
const STOPR=/चुप|छप जा|छुप|चूप|चुप्प|रुको|रूको|रुकू|रुकों|रुक जा|रुक जाओ|रुकिए|रुकिये|रोको|रोक दो|बस करो|बस कर|बस कीजिए|स्टॉप|स्टाप|शांत हो|शांत रहो|खामोश|बंद करो|बंद हो जा|मत बोलो|मत बोल|रहने दो|ठहरो|ठहरिए|शटअप|शट अप|बस बहुत|बस हो गया|stop|shut up|enough|quiet/i,stopWord=t=>RX(STOPR).test(t)||RX(/^(साथी )?(बस|बस बस|ठीक है|ओके|ओके बस|ठीक है बस|टॉप|टाप|स्टप|स्टोप|स्तॉप|इस्टॉप|इस्टाप|वेट|एक मिनट|एक मिनट रुको|एक सेकंड|सुनो|अरे सुनो|अरे|हेलो|wait|ok|okay|bas|hello)( (टॉप|स्टप|स्टोप|बस|वेट|सुनो))*$/i).test(t);
// her own voice also comes into the mic: a stop word that stands in what she is saying now does not count
let SAYT='';const stopSaid=g=>{const t=norm(g),m=t.match(RX(STOPR));return stopWord(t)&&!(m&&norm(SAYT).includes(m[0]))||RX(/(^| )साथी( |$)/).test(t)&&!norm(SAYT).includes('साथी')};
// what was left when she was stopped: "आगे बताओ" goes on from that sentence
let RESTT={t:'',at:-1e9},SAYI=-1,sayAt=0;const sents=t=>t.split(/(?<=[।?!])\s+/).filter(Boolean);
function stopTalk(){if(!talking)return;const X=sents(SAYT);let i=SAYI;if(i<0){let c=(now()-sayAt)/1000*13;i=0;while(i<X.length-1&&c>X[i].length){c-=X[i].length;i++}}const r=X.slice(i).join(' ');RESTT=LASTA||ANS?{t:r,at:now(),w:asker().id||0}:{t:'',at:-1e9};cutShort();hush();lcd('Stopped','Ask again',2500);big('...');follow=now()+TALKMS}
// takes her name and the small words off: what is left is the question
// words the phone writes down wrong again and again
const FIXW=[[/ और क्या (जानते|जानती|पता|बता) ?\S* ?(हो|हैं|है)?$/g,' बताओ'],[/पडत([ािीे])/g,'पढत$1'],[/पडा([ईयते])/g,'पढा$1'],[/(^| )सजा नंबर/g,'$1ज्यादा नंबर'],[/(कौन से|किन|कौन|किस)( बच्चों| बच्चे| बच्चा| विद्यार्थियों| विद्यार्थी)?( को| के| का)? (ज्यादा|अधिक|अच्छे) (नंबर|अंक|मार्क्स)/g,'$1$2$3 सबसे ज्यादा $5'],[/लास्ट मैन(?= |$)/g,'लास्ट मंथ'],[/सबसे ज्यादा चीज (?=बच्च)/g,'सबसे ज्यादा किस '],[/(^| )पोर्ट (?=के|की|का|में|क्लास)/g,'$1फोर्थ '],[/(^| )(टेंस|टेन्स|टेंत|टेंट)(?= (में|के|की|का|क्लास)( |$))/g,'$1टेंथ'],[/(^| )फर्स्ट वन (?=में|के|का)/g,'$1टेस्ट वन '],[/(^| )मैच (?=के|में|का)(?!.*(खेल|क्रिकेट|टीम|जीत))/g,'$1मैथ्स '],[/(^| )(गार्डन|गरदन|गर्धन)(?= (कैसे|क्यों|घुमा|हिला|मोड))/g,'$1गर्दन'],[/मैं के (बारे|पास|कितन)/g,'मैम के $1'],[/(^| )मैथ्?स को/g,'$1मैथ्स में'],[/कंपलेन|कंप्लेन(?!्)/g,'कंप्लेंट'],[/(^| )(फिस|फ़िस)(?= |$)/g,'$1फीस']].map(x=>[RX(x[0]),ST(x[1])]),fixw=t=>lfix(FIXW.reduce((a,x)=>a.replace(x[0],x[1]),t));
function cutq(g){const t=fixw(norm(g)),m=wakeAt(t);if(lang(g)==='en')return{t,m,q:ewords(g).map(x=>EDV[x]||x).filter(x=>!/^(saathi|sathi|sati|sathee|sathy)$/.test(x)&&!RX(/^(साथी|साथि|साती|सारथी)$/).test(x)).join(' ')};let q=m?t.slice(m.index+m[0].length).trim()||t.slice(0,m.index).trim():t;return{t,m,q:q.replace(RX(/^(जी|सुनो|सुनिए|अरे|हे|हेलो)\s+/),'').trim()}}
function pre(g){const{m,q}=cutq(g);if(!m&&now()>follow&&now()>=expect&&!facing()&&!direct(q)||HALFR.test(q)||asking||talking||ACT||!brainOn()||q.split(' ').length<3||local1(q)||quick(q)||ctxOf(q)||trained(q)||local(q)||learned(q)||LASTQ&&WRONGR.test(norm(q)))return;think(q,woken(m,q),true)}
// without her name: only when the setting allows it and a teacher she knows stands close in front, alone
function facing(){if(C.wake!=='chehra')return false;const V=T.filter(x=>x.seen&&now()-x.seen<1500&&feet(x.box)<=7);return V.length>0&&!asker().e&&V.some(x=>feet(x.box)<=5)}
// a question by its words. In the setting "no name needed" such a sentence counts as said to her; the AI still leaves out what was not meant for her
const ASKR=RX(/how|what|who|when|which|tell|हाउ|व्हाट|वॉट|टेल मी|क्या|कौन|कब|कहां|कहाँ|कितन|कैस|क्यों|किस|किन|बताओ|बताइए|बता दो|बताना|सुनाओ|सुनाइए|मतलब|याद दिला|सीखो|सीखना|सीख लो|पढो|पढ लो|धीरे धीरे|अर्जी|पूछताछ|जमा|बोल देना|बोल दो|कह देना|कह दो|मैसेज|संदेश|शिकायत|तारीफ|चुटकुला|पहेली/),direct=q=>C.wake==='seedha'&&wc(q)>1&&(ASKR.test(q)||SHORTR.test(q)&&now()<follow);
const woken=(m,q)=>!!m||now()<expect||now()<follow&&wc(q)>2&&ASKR.test(q);let ALT=[];
function heard(g,alt=[],soft=false){if(LM){learnHear(g);return}const{t,m,q}=cutq(g);EST.heard++;if(m)EST.wake++;if(!m&&now()>follow&&now()>=expect&&!direct(q)&&!(facing()&&q.split(' ').length>1)){$('hd').textContent='Heard: '+g+'   (say "साथी" first)';return}ALT=uniq(alt.map(x=>cutq(x).q)).filter(x=>x&&x!==q).slice(0,3);
 if(!q||!ACT&&RX(/^(जी|सुनो|सुनिए|अरे|हे)$/).test(q)){withAsk(async()=>{lcd('Yes, please ask','',5000);big('Yes, please ask');await speak(['boliye'])}).then(()=>{follow=now()+TALKMS;expect=now()+25000});return}
 if(!m&&!brainOn()&&answer(q).k[0]==='nahipata'&&!schoolAnswer(q,.6)&&!orderQ(q)&&!meLike(q)&&!howQ(q)&&!gkQ(q)&&!clQ(q)&&!trained(q)&&!local(q)&&!ctxOf(q)&&!(ASKR.test(q)&&(now()<follow||direct(q)))&&!(aiOn()&&RX(/क्या|कौन|कब|कहां|कहाँ|कितन|कैसे|क्यों|किस|बताओ|बताइए|मतलब/).test(q)))return;                 // office talk that was not meant for Saathi
 // "stop" said just as she had finished: nothing to do, and nothing to say
 if(!ACT&&!OFF&&now()>=expect&&STOPLATE.test(norm(q))){$('hd').textContent='Heard: '+g;lcd('OK','',1500);return}
 let b;withAsk(async()=>{const w=!soft&&woken(m,q);expect=0;b=await reply(q,w)}).then(()=>{if(b!==false)follow=now()+(C.mute?0:TALKMS)})}
const STOPLATE=RX(/^(साथी )?(रुको|रुकिए|रुक जाओ|रुक|स्टॉप|टॉप|स्टप|स्टोप|बस|बस करो|वेट|stop|wait)( (रुको|स्टॉप|टॉप|बस|करो|stop|wait))*$/i);
const earTick=()=>{const w=wantEar();if(EAR&&now()-earLive>50000){earLive=now();earOff()}if(w&&!EAR&&(!talking||longTalk))ear();else if(!w&&EAR)earOff();const e=$('pm');e.className='pl '+(EAR?'on':earBad?'bad':'');e.lastElementChild.textContent=EAR?'Listening':earBad||'Mic'};setInterval(earTick,150);
$('ask').onclick=()=>withAsk(async()=>{if(!SR){note('Asking by voice works only in Chrome. Please type.');return}$('ask').disabled=true;try{lcd('Yes, please ask','',60000);big('Yes, please ask');await speak(['boliye']);lcd('Listening...','',60000);let g;try{g=await listen()}catch(e){const m={network:'netnahi','not-allowed':'','audio-capture':''}[e.message];note({network:'No internet, so I cannot hear.','not-allowed':'The mic is not allowed. Choose Allow at the top.','audio-capture':'Mic not found.'}[e.message]||'Mic: '+e.message);if(m)await speak([m]);return}if(!g){lcd('Once more','please',3000);await speak(['samajh']);return}lcd('Thinking...','',60000);await reply(g)}finally{$('ask').disabled=false;if(lcdHold>now()+20000)lcdHold=0}});
$('qf').onsubmit=e=>{e.preventDefault();const q=$('qi').value.trim();if(!q)return;$('qi').value='';withAsk(()=>reply(q))};
$('intro').onclick=()=>withAsk(()=>show2('intro'));$('film').onclick=()=>withAsk(()=>show2('film'));
addEventListener('keydown',e=>{if(e.code==='Space'&&!/INPUT|SELECT|BUTTON|SUMMARY/.test(e.target.tagName)){e.preventDefault();$('ask').click()}});
// ---------------------------------------------------------------- settings and status
const fillSet=()=>document.querySelectorAll('[data-s]').forEach(e=>{e.type==='checkbox'?e.checked=!!C[e.dataset.s]:e.value=C[e.dataset.s]});window.camLost=()=>!!INFO.lost;
const mute=()=>{$('mute').textContent=C.mute?'Unmute':'Mute';$('mute').style.background=C.mute?'#9a6a12':''};
$('stp').onclick=e=>{e.stopPropagation();if(SG)songStop();stopTalk()};
// a touch anywhere stops her (not on a button or a field)
addEventListener('pointerdown',e=>{if((talking||SG)&&!(e.target.closest&&e.target.closest('button,input,select,textarea,summary,a,label'))){if(SG)songStop();if(talking)stopTalk()}},true);setInterval(()=>{$('stp').hidden=!talking&&!SG},150);
$('mute').onclick=()=>{C.mute=!C.mute;if(C.mute)hush();vol();mute();save()};
document.querySelectorAll('[data-s]').forEach(e=>e.onchange=()=>{C[e.dataset.s]=e.type==='checkbox'?e.checked:e.value;vol();save();if(e.dataset.s==='vol')speak(['hello'])});
$('cam').onchange=e=>{C.cam=e.target.value;save();cam(C.cam).catch(x=>note(CE(x)))};$('rz').onclick=()=>{zero();shT=0;show()};$('rd').ontoggle=()=>{shT=0;show()};
$('auto').onchange=async e=>{try{const r=await api('auto?on='+(e.target.checked?1:0),{},15000);e.target.checked=r.auto;if(r.err)note(r.err)}catch(x){note(x.message)}};
$('aib').onclick=async()=>{const v=$('aic').value.trim();if(v)C.aicode=v;$('aic').value='';save();$('ait').textContent='Checking...';if(C.aicode.length<8){$('ait').textContent='The code has at least 8 letters.';return}const r=await cloud({test:true},12000);$('ait').textContent=r.ok?'✓ AI connected. Ask anything now.':AE[r.err]||'Not connected: '+r.err};
$('aix').onclick=()=>{C.aicode='';save();$('ait').textContent='AI removed.'};
$('fl').onclick=()=>api('flash',{}).catch(x=>note(x.message));
$('tm').onclick=async()=>{if(!H.uno){note('Connect the Uno first.');return}N.test=1;for(const[p,t]of[[0,0],[-50,0],[50,0],[0,0],[0,35],[0,-15],[0,0]]){N.p=p;N.t=t;await sleep(1500)}N.test=null};
$('mfo').onclick=()=>{const b=$('mfo');if(!b.dataset.y){b.dataset.y=1;b.textContent='Forget everything? Press again';setTimeout(()=>{delete b.dataset.y;b.textContent='Forget all old questions and notes'},4000);return}forgetIds('m',MEM);forgetIds('n',NOTES);forgetIds('y',DIARY);forgetIds('l',LES);forgetIds('p',Object.values(PM));LES=[];PM={};CTX=null;LASTKID=null;MEM=[];NOTES=[];REM=[];DIARY=[];THO={at:0,fd:'',l:[],said:''};save();$('mft').textContent='✓ Forgotten.'};
$('dob').onclick=()=>{day={};last={};lastHello=-1e9;L=null;T=[];save();note('Counts reset. Everyone will be greeted again.')};
$('qt').onclick=async()=>{const b=$('qt');if(!b.dataset.y){b.dataset.y=1;b.textContent='Close now?';setTimeout(()=>{delete b.dataset.y;b.textContent='Close'},3000);return}lcd('Saathi is off','',60000);neckOut();hush();await sleep(300);await api('quit',{}).catch(()=>{});window.close()};
let aiUp=false,toldNew=false;
// nobody is using Saathi: a good time for an update
const calm=()=>!asking&&!talking&&!E&&!LK.job&&(!running||now()-lastSeen>60000||now()-Math.max(lastTalk,0)>600000);
$('upb').onclick=()=>api('update',{}).then(()=>{$('upt').textContent='Checking...'}).catch(x=>note(x.message));
async function status(){try{H=await api('state?p=1&r='+(aiUp?1:0)+'&q='+(calm()?1:0)+'&u='+(C.up?1:0)+'&m='+(C.voice!=='google'&&C.one?1:0));if(H.new&&!toldNew){toldNew=true;hist('Updated','Saathi is now version '+H.new);lcd('Updated','Version '+H.new,6000)}$('upt').textContent=H.up||'';$('un').innerHTML='<b>'+esc(H.msg)+'</b>'+(H.uno?(H.lcd?'. LCD found too.':'. LCD not found.'):'. The neck and the LCD work only on the screen for now.');$('fs').textContent=H.flash;if(document.activeElement!==$('auto'))$('auto').checked=H.auto;$('fl').disabled=H.flashing}catch(e){H={uno:''};$('un').textContent='Lost contact with the Saathi program. Open Saathi again.'}
 $('pu').className='pl'+(H.uno?' on':'');$('pn').className='pl '+(navigator.onLine?'on':'bad');$('pc').className='pl '+(running?(INFO.lost?'bad':'on'):'')}
setInterval(status,2500);setInterval(()=>$('clk').textContent=new Date().toLocaleDateString('en-IN',{weekday:'long',day:'numeric',month:'long'})+', '+clock(),1000);
// ---------------------------------------------------------------- start
async function go(){$('go').disabled=true;try{audio();await cam(C.cam);running=true;$('ov').style.display='none';$('en').disabled=false;status();if(!QUIET)speak(['ready']);QUIET=false;hold=now()+2000;draw();loop()}catch(e){console.error(e);$('go').disabled=false;$('msg').textContent=CE(e);$('pc').className='pl bad'}}
$('go').onclick=go;
window.DBG=()=>({l:L&&(L.name===null?'?':L.name||'Unknown'),n:T.length,p:Math.round(N.p),t:Math.round(N.t),lcd:$('lcd').textContent,talking,be:INFO.be,dm:Math.round(avg(S.dm)),ms:Math.round(avg(S.ms)),big:$('big').innerText,log:$('log').innerText});
addEventListener('load',async()=>{lcd('SAATHI','Getting ready');$('nl').innerHTML=NAMES.map(x=>`<option value="${x[2][0].replace(/\b[a-z]/g,c=>c.toUpperCase())}">${x[1]}</option>`).join('');
 try{await loadData();fillSet();$('sht').textContent=C.shcode?'Connecting to SHSP...':'Not connected to SHSP yet.';mute();ppl();status();$('ait').textContent=C.aicode?'The AI code is saved.':'Works by itself once SHSP is connected.';await sleep(60);await loadAI();aiUp=true;status();$('msg').textContent='Ready';$('go').disabled=false;
  // permission already given once: start by itself
  const p=await navigator.permissions.query({name:'camera'}).catch(()=>null);if(QUIET||p&&p.state==='granted')go()}catch(e){console.error(e);$('msg').textContent='Did not load: '+e.message+'. Close Saathi and open it again.'}});
