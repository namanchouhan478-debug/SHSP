'use strict';
// ---------------------------------------------------------------- the watchman: Saathi runs for days without a person looking after her.
// She notices a picture that stands still, a question or a sentence that never ends and a main loop that hangs, and repairs it herself: first the small part, and only if that does not help the whole page starts again, without a sound.
// Every night, when nobody is there, she starts fresh. What she knows is saved before that.
const GD={ask:0,say:'',sayAt:0,hit:0,vt:-1,vAt:0,cam:0,dark:0,tn:0,gave:0,fix:0};
const rlLog=()=>{try{return JSON.parse(localStorage.getItem('rl')||'[]').filter(x=>Date.now()-x.at<864e5)}catch(e){return[]}};
const rlBad=()=>rlLog().filter(x=>x.why!=='night').length;
let goingDown=false;function freshStart(why){if(goingDown)return true;const R=rlLog();if(why!=='night'&&R.filter(x=>Date.now()-x.at<3600000).length>=3){if(!GD.gave){GD.gave=1;note('Could not repair itself: '+why+'. Please close Saathi and open it again.')}return false}
 goingDown=true;R.push({at:Date.now(),why});try{localStorage.setItem('rl',JSON.stringify(R.slice(-20)));sessionStorage.setItem('quiet','1')}catch(e){}try{save();earOff();hush()}catch(e){}setTimeout(()=>location.reload(),1200);return true}
const sayLong=s=>35000+String(s||'').length*230;
function guardTick(){if(!running||goingDown)return;const t=now(),hr=new Date().getHours();if(!startAt)startAt=t;
 // the main loop
 if(HB&&t-HB>(LOOKING?110000:60000)){freshStart('loop');return}
 // the camera says it runs, but the picture stands still
 const v=vid.currentTime;if(INFO.lost||v!==GD.vt){GD.vt=v;GD.vAt=t}else if(t-GD.vAt>25000){GD.vAt=t;GD.fix++;INFO.lost=true;note('The camera picture stood still, started it again')}
 // everything black in the daytime: something hangs before the lens, or the light is off
 if(mp&&!INFO.lost){let s=0;for(let i=0;i<768;i+=3)s+=mp[i];GD.dark=s/256<7?GD.dark||t:0}
 // a question that never ends
 if(asking&&!talking&&!LM&&!E){GD.ask=GD.ask||t;if(t-GD.ask>140000){GD.ask=0;GD.fix++;hush();asking=false;ACT=null;note('A question got stuck, let go of it')}}else GD.ask=0;
 // a sentence that never ends
 if(talking){if(SAYT!==GD.say||!GD.sayAt){GD.say=SAYT;GD.sayAt=t;GD.hit=0}else if(t-GD.sayAt>sayLong(SAYT)){GD.sayAt=t-sayLong(SAYT)+15000;GD.hit++;GD.fix++;if(GD.hit===1)hush();else if(GD.hit===2){talking=false;asking=false;note('The voice got stuck, started it again')}else{freshStart('voice');return}}}else{GD.sayAt=0;GD.hit=0}
 // memory of the computer
 const M=performance.memory,full=M&&M.jsHeapSizeLimit&&M.usedJSHeapSize>.75*M.jsHeapSizeLimit;let leak=false;try{const n=faceapi.tf.memory().numTensors;if(!GD.tn&&t-startAt>120000)GD.tn=n;leak=!!GD.tn&&n>GD.tn+4000}catch(e){}
 const alone=calm()&&!MANY&&!LM&&!LOOKING&&!E&&!ACT&&t-Math.max(faceAt,moveAt,lastTalk)>600000;
 if(alone&&(full||leak)){freshStart('memory');return}
 // the night: once, between 2 and 5
 if(alone&&hr>=2&&hr<5&&t-startAt>6*3600000)freshStart('night')}
setInterval(guardTick,5000);
// the screen stays awake in school hours and while somebody is there
let WL=null,wlBusy=false;async function wakeTick(){if(!navigator.wakeLock||wlBusy)return;const hr=new Date().getHours(),want=running&&!document.hidden&&(hr>=6&&hr<19||now()-Math.max(faceAt,lastTalk)<900000);if(want===!!WL)return;wlBusy=true;try{if(want){const k=await navigator.wakeLock.request('screen');WL=k;k.addEventListener('release',()=>{if(WL===k)WL=null})}else{const k=WL;WL=null;await k.release()}}catch(e){}wlBusy=false}
setInterval(wakeTick,20000);
// started again by itself: no "I am ready" in the middle of the night
let QUIET=false;try{QUIET=sessionStorage.getItem('quiet')==='1';sessionStorage.removeItem('quiet')}catch(e){}
function guardHealth(){const l=[],h=new Date().getHours();if(GD.dark&&now()-GD.dark>300000&&h>=8&&h<16)l.push(['dark','मुझे सब काला दिख रहा है। शायद कैमरे के आगे कुछ है, या कमरे की लाइट बंद है।','The camera sees only black']);const n=rlBad();if(n>2)l.push(['rl','',`Started itself again ${n} times in 24 hours`]);return l}
