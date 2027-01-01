'use strict';
// ---------------------------------------------------------------- "how is this child doing?": one spoken picture of a child, as a teacher would tell a parent.
// The numbers come from the database. SHSP's own AI summary, when there is one, gives the opening line and the advice.
const exH=n=>exn(n).replace(/half ?yearly/i,'अर्धवार्षिक').replace(/annual/i,'वार्षिक'),devaDot=t=>String(t||'').replace(/\*+|#+|[_`]/g,'').replace(/\s+/g,' ').trim().replace(/[।.]*$/,'')+'।';
function studyText(s,o,par){const Q=[],A=s.ai||null,full=!!o.full,E=(s.exams||[]).filter(x=>x.pc!=null),e=E[0],b=E[1],pc=v=>Math.round(v)+' प्रतिशत',ad=[];
 Q.push(`${s.n}, ${cn(s.so)}${s.sec?' '+s.sec:''}।`);
 if(A&&A.headline)Q.push(devaDot(A.headline));
 else if(e){const v=+e.pc;Q.push(v>=75?'पढ़ाई बहुत अच्छी चल रही है।':v>=60?'पढ़ाई अच्छी चल रही है।':v>=45?'पढ़ाई सामान्य है, थोड़ी और मेहनत की ज़रूरत है।':v>=33?'पढ़ाई अभी कमज़ोर है, रोज़ अभ्यास की ज़रूरत है।':'पढ़ाई में अभी काफी कमज़ोरी है, खास ध्यान देना होगा।')}
 if(e){let t=`${exH(e.n)} में ${pc(e.pc)} अंक आए`;if(b){const g=Math.round(e.pc)-Math.round(b.pc);t+=g>=2?`, जो ${exH(b.n)} से ${g} प्रतिशत ज़्यादा हैं`:g<=-2?`, जो ${exH(b.n)} से ${-g} प्रतिशत कम हैं`:`, लगभग ${exH(b.n)} जितने ही`}Q.push(t+'।');
  const S=(e.sub||[]).filter(x=>!x.ab&&x.g==null&&x.m!=null&&+x.x>0).map(x=>({s:x.s,v:100*x.m/x.x})).sort((x,y)=>y.v-x.v),w=S[S.length-1];
  if(S.length>1&&S[0].v-w.v>=8){Q.push(`सबसे अच्छा विषय ${sjn(S[0].s)} है${w.v<60?`, और ${sjn(w.s)} में ज़्यादा मेहनत चाहिए`:''}।`);if(w.v<60)ad.push(`रोज़ थोड़ा समय ${sjn(w.s)} को दीजिए`)}
  const ab=(e.sub||[]).filter(x=>x.ab);if(ab.length)Q.push(`${andJ(ab.map(x=>sjn(x.s)))} की परीक्षा में अनुपस्थित रहे।`.replace('रहे','थे'));
  if(full&&E.length>2)Q.push('सभी परीक्षाएँ: '+E.slice().reverse().map(x=>`${exH(x.n)} ${Math.round(x.pc)}`).join(', ')+' प्रतिशत।')}
 else Q.push('परीक्षा के अंक अभी दर्ज नहीं हैं।');
 const m=s.months||[],w=m.reduce((a,x)=>a+x.w,0),p=m.reduce((a,x)=>a+x.p,0);if(w){const v=100*p/w;Q.push(`इस सत्र में उपस्थिति ${pc(v)} है${v<75?', जो कम है':''}।`);if(v<75)ad.unshift('रोज़ स्कूल भेजिए')}
 if(s.prog&&s.prog.weak.length&&!A)Q.push(`शिक्षकों के अनुसार ${andJ(s.prog.weak.slice(0,3).map(sjn))} में सुधार चाहिए।`);
 const k=(s.kinds||[])[0];if(s.comp)Q.push(`${s.comp} शिकायतें दर्ज हैं${k&&s.comp>2?`, सबसे ज़्यादा ${kindHi(k.k)} वाली`:''}${s.good?`, और अच्छे काम की ${s.good} ${s.good>1?'बातें':'बात'} भी`:''}।`);else Q.push(s.good?`कोई शिकायत नहीं है, और अच्छे काम की ${s.good} ${s.good>1?'बातें दर्ज हैं':'बात दर्ज है'}।`:'कोई शिकायत नहीं है।');if(k&&/homework/i.test(k.k)&&s.comp>2)ad.push('रोज़ होमवर्क की कॉपी देखिए');
 if(full&&A){if((A.strengths||[]).length)Q.push('अच्छी बातें: '+A.strengths.slice(0,3).map(x=>devaDot(x).slice(0,-1)).join('; ')+'।');if((A.concerns||[]).length)Q.push('ध्यान देने की बातें: '+A.concerns.slice(0,3).map(x=>devaDot(x).slice(0,-1)).join('; ')+'।');if(A.trend_note)Q.push(devaDot(A.trend_note))}
 if(A&&A.parent_tip)Q.push('घर के लिए सलाह: '+devaDot(A.parent_tip));else if(ad.length)Q.push('घर के लिए सलाह: '+ad.slice(0,2).join(', और ')+'।');
 if(full&&!par&&A&&A.suggestion)Q.push('स्कूल के लिए सुझाव: '+devaDot(A.suggestion));
 return{t:Q.join(' '),p:1}}
