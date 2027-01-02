'use strict';
// ---------------------------------------------------------------- memory: what was asked before, and what she was told to remember
// Kept on this computer for 60 days. Of an answer about the school only the question is kept: the answer is looked up fresh each time.
const DAYMS=864e5,stamp=t=>{const d=new Date(t);return d.getDate()+' '+MO[d.getMonth()]+' '+d.getHours()+':'+String(d.getMinutes()).padStart(2,'0')};
const memAdd=(q,i,a)=>{MEM.push({at:Date.now(),w:asker().id||0,q:q.slice(0,200),i,...(a?{a:a.slice(0,500)}:{})});MEM=MEM.filter(x=>Date.now()-x.at<60*DAYMS).slice(-600);save()};
// one person's own questions; what a person without a known face asked counts only for ten minutes
const memOf=w=>MEM.filter(x=>x.w===w&&w||Date.now()-x.at<6e5);
const memTag=i=>[i.f==='say'?'ज्ञान':i.f,(i.names||[]).join('/'),i.part,i.c>=0?'c='+i.c:'',i.s,i.when,i.d,i.d2,i.neg?'neg':'',i.w&&i.w.length?'w='+JSON.stringify(i.w):''].filter(Boolean).join(' ');
function memHist(){const l=memOf(asker().id||0),h=l.slice(-10);return h.map((x,k)=>stamp(x.at)+' | '+x.q+' ['+memTag(x.i)+']'+(x.a?' → '+x.a.slice(0,k>h.length-3?400:150):''))}
const memNotes=()=>[...factNotes(),...(asker().id?NOTES.slice(-(30-Math.min(15,factNotes().length))).map(x=>stamp(x.at)+': '+x.t):[])];
function memDo(o){const w=asker(),id=w.id||0;
 if(o.f==='remember'){if(!id)return{t:'याद रखने की बात मैं केवल विद्यालय के शिक्षकों से लेती हूँ। कृपया मेरे सामने देखिए, फिर कहिए।'};if(!o.a)return{t:'क्या याद रखूँ, एक बार फिर बताइए।'};NOTES.push({at:Date.now(),w:id,t:o.a.slice(0,300)});NOTES=NOTES.slice(-60);syAt=0;save();return{t:pickV('rem',['ठीक है, याद रख लिया। ','जी, याद रहेगा। ','लिख लिया। '])+o.a,p:1}}
 if(o.f==='forget'){if(!id)return{t:DENY.face};if(o.part==='all'){const n=NOTES.length;forgetIds('n',NOTES);forgetIds('m',MEM.filter(x=>x.w===id));NOTES=[];MEM=MEM.filter(x=>x.w!==id);if(PM[id]){const lv=PM[id].lv;PM[id]={id:'p:'+id,w:id,...(lv?{lv}:{})};touch(PM[id])}CTX=null;save();return{t:`ठीक है, याद रखी ${n} बातें और आपके पुराने सवाल मिटा दिए।`}}const W=norm(o.a||'').split(' ').filter(x=>x.length>2);let b=-1,bs=0;NOTES.forEach((x,i)=>{const t=norm(x.t),s=W.filter(y=>t.includes(y)).length;if(s&&s>=bs){bs=s;b=i}});if(b<0||bs*2<W.length)return{t:'ऐसी कोई बात मैंने याद नहीं रखी है।'};const x=NOTES.splice(b,1)[0];forgetIds('n',[x]);save();return{t:'ठीक है, यह बात हटा दी। '+x.t,p:1}}
 if(o.part==='notes'){if(!id)return{t:DENY.face};return{t:NOTES.length?`मुझे ${NOTES.length} बातें याद हैं। `+NOTES.slice(-8).map(x=>x.t.replace(/[।.]$/,'')).join('। ')+'।':'अभी आपने मुझे कुछ याद रखने को नहीं कहा है।',p:1}}
 const ds=o.d?new Date(o.d+'T00:00:00').getTime():0,de=ds?new Date((o.d2||o.d)+'T00:00:00').getTime()+DAYMS:0,l=memOf(id).filter(x=>x.w===id).filter(x=>!ds||x.at>=ds&&x.at<de);
 if(!l.length)return{t:ds?'उस दिन का आपका कोई सवाल मुझे याद नहीं है।':id?'अभी तक आपने मुझसे कुछ नहीं पूछा है।':'पुराने सवाल याद दिलाने के लिए कृपया मेरे सामने देखिए, ताकि मैं आपको पहचान लूँ।'};
 const s=l.slice(o.full?-15:-6),ld=x=>{const a=new Date(x.at),k=a.toLocaleDateString('en-CA'),t=new Date().toLocaleDateString('en-CA');return k===t?'आज':k===plusD(t,-1)?'कल':dx(k)+' को'};let last='';
 return{t:`${ds?'उस दिन ':''}आपने ${l.length} सवाल ${l.length>1?'पूछे थे':'पूछा था'}${l.length>s.length?`, आखिरी ${s.length} ये हैं`:''}। `+s.map(x=>{const a=ld(x),h=new Date(x.at),p=(a===last?'':a+' ')+(h.getHours()%12||12)+' बजकर '+h.getMinutes()+' मिनट पर: ';last=a;return p+x.q}).join('। ')+'।',p:1}}
// ---------------------------------------------------------------- full detail: the same subject looked at from more sides. All of it from the database.
const rich=o=>!!(C.detail||o.full||pmFull());
async function deep(o,x,F){if(!rich(o)||!F||!x.t||/कृपया|बताऊँ|नहीं मिल|अनुमति|केवल/.test(x.t))return'';const all=!!o.full,c=o.c>=0?o.c:null,A=F.cls.filter(y=>y.t),E=[],row=(l,u,n)=>(all?l:l.slice(0,n)).map(y=>`${cn(y.so)} ${u(y.v)}`).join(', ')+'।',pc=v=>Math.round(v)+' प्रतिशत';
 try{
  if(o.f==='count'&&c===null&&all)E.push('कक्षा के हिसाब से: '+A.map(y=>`${cn(y.so)} में ${y.t}`).join(', ')+'।');
  if(o.f==='attendance'&&/उपस्थित और|औसत/.test(x.t)){const d=o.d||F.d,[r,w]=await Promise.all([c===null?look({f:'top_class',part:'attendance',d,d2:o.d2||d},true):null,o.d2?look({f:'att_low',c,d,d2:o.d2},true):null]);
   if(r&&r.ok&&(r.cls||[]).length>2){const l=r.cls;E.push(all?'कक्षा के हिसाब से: '+row(l,pc):`सबसे अच्छी ${cn(l[0].so)}, ${pc(l[0].v)}। सबसे कम ${cn(l[l.length-1].so)}, ${pc(l[l.length-1].v)}।`)}
   if(w&&w.ok&&w.all)E.push(`${w.u90} विद्यार्थी 90 प्रतिशत या उससे ज़्यादा आए, और ${w.u50} विद्यार्थी 50 प्रतिशत से कम।`)}
  if(o.f==='top'&&o.part==='attendance'&&o.neg){const w=await look({f:'att_low',c,d:o.d||'',d2:o.d2||''},true);if(w.ok&&w.all)E.push(`कुल ${w.all} में से ${w.u50} विद्यार्थी 50 प्रतिशत से कम आए हैं, और ${w.u75} विद्यार्थी 75 प्रतिशत से कम।`)}
  if(o.f==='complaints'){const r=await look({f:'comp_kinds',c});if(r.ok){if((r.kinds||[]).length)E.push('इस सत्र में सबसे ज़्यादा: '+r.kinds.map(y=>kindHi(y.n)+' '+y.v).join(', ')+'।');if(c===null&&(r.cls||[]).length)E.push('कक्षाओं में: '+r.cls.map(y=>cn(y.so)+' '+y.v).join(', ')+'।')}}
  if(o.f==='fees_total'&&c===null){const r=await look({f:'top_class',part:'fees'});if(r.ok&&(r.cls||[]).length)E.push('कक्षा के हिसाब से बाकी: '+row(r.cls.filter(y=>+y.v>0),rs,4))}
  if(o.f==='class_teacher'&&c!==null&&all){const K=F.cls.find(y=>y.so===c);if(K)E.push(`इस कक्षा में ${K.t} विद्यार्थी हैं, ${K.b} लड़के और ${K.g} लड़कियाँ।`)}
  if(o.f==='holiday'){let y=F.d,n=0;const h=z=>(F.off||[0]).includes(new Date(z+'T12:00:00').getDay())||(F.hol||[]).some(q=>q.d===z);while(h(y)&&n++<90)y=plusD(y,1);const l=(F.hol||[]).filter(q=>q.d>y&&!x.t.includes(dx(q.d))).slice(0,all?8:2);if(l.length)E.push('आगे के अवकाश: '+l.map(q=>dx(q.d)+(hname(q.n)?', '+hname(q.n).replace(/छुट्टियों$/,'छुट्टियाँ'):'')).join('; ')+'।')}
 }catch(e){console.error(e)}
 return E.join(' ')}
