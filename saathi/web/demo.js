'use strict';
// ---------------------------------------------------------------- demo: shows Saathi with a made-up school. The real school is not connected while it is on.
// Here nobody needs a face: "I am" says who is asking. So a code of a real school is refused.
let DWHO='boss';try{DWHO=localStorage.getItem('demo_who')||'boss'}catch(e){}
const demoOk=()=>!!FX&&/^demo\b/i.test(String(FX.name||''));
function demoWho(){if(!demoOk())return{e:'face'};const b=(C.boss||[])[0]||(TL.find(t=>!((FX.cls||[]).some(c=>c.ct&&sameName(c.ct,t.n))))||{}).id;if(DWHO==='boss')return b?{id:b}:{e:'face'};if(DWHO==='guest')return{e:'face'};const c=(FX.cls||[]).filter(x=>x.ct).pop(),t=c&&TL.find(x=>sameName(x.n,c.ct));return t?{id:t.id}:{e:'face'}}
function demoGo(on){try{localStorage.setItem('demo',on?'1':'0')}catch(e){note('The demo cannot be started in this browser.');return}location.reload()}
function demoBar(){if(!DEMO){const b=$('dmb');if(b)b.onclick=()=>demoGo(true);return}
 const d=document.createElement('div');d.id='dbar';d.style.cssText='position:relative;z-index:60;background:#f0c02c;color:#1d1600;padding:8px 14px;display:flex;gap:10px;align-items:center;font-weight:600';
 d.innerHTML='<span>DEMO</span><select id="dwh" aria-label="Who is asking" style="flex:1 1 auto;min-width:0;max-width:300px;background:#fff;color:#111;min-height:42px"><option value="boss">I am the principal</option><option value="ct">I am a class teacher</option><option value="guest">I am a parent</option></select><button id="dend" class="x" style="min-height:42px;padding:0 14px;margin-left:auto;white-space:nowrap">End demo</button>';
 document.body.prepend(d);$('dwh').value=DWHO;$('dwh').onchange=e=>{DWHO=e.target.value;try{localStorage.setItem('demo_who',DWHO)}catch(x){}ACT=null;PEND=null;CTX=null;LASTQ=null;OFF=null;LASTA=null};$('dend').onclick=()=>demoGo(false);
 $('dmd').hidden=true;const f=$('en').closest('.c');if(f)f.hidden=true;
 const no='यह डेमो स्कूल है, इसमें किसी का मोबाइल नंबर नहीं है, इसलिए मैसेज नहीं जाएगा। असली स्कूल में मैं यहाँ मैसेज पढ़कर सुनाती हूँ, और हाँ भेजो कहने पर घर भेज देती हूँ।';for(const o of[ADENY,PDENY])try{o.nophone=no}catch(e){}
 // the code of a real school must not open here
 setInterval(()=>{if(C.shcode&&LK.ok&&FX&&!demoOk()){C.shcode='';TL=[];QA=[];FX=null;LK.ok=false;save();note('This code is of a real school. The demo opens only a demo school.');$('sht').textContent='This code is of a real school. Write the code of the demo school.'}},1000)}
if(typeof document!=='undefined'&&document.body&&document.body.prepend)demoBar();
