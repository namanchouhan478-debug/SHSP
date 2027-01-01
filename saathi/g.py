import sys;sys.path.insert(0,'/home/claude/video_sathi');sys.path.insert(0,'/home/claude/video_radar')
import os;os.chdir('/home/claude/video_radar')
from voice import k,trim
os.chdir('/home/claude/sapp');sys.path.insert(0,'.')
from lines import L
import numpy as np,soundfile as sf,subprocess
J=dict(L)
for i,l in enumerate(x for x in open('names.txt').read().split('\n') if x):c=l.split('|')[0].split(',')[0].replace(' ','').replace('.','');J['p_'+c]='नमस्ते, '+l.split('|')[1]+' जी।';J['b_'+c]=l.split('|')[1]+' जी।'
for key,t in J.items():
    f=f'v/{key}.mp3'
    if os.path.exists(f):continue
    frag=key[0]=='n' and key[1:].isdigit() or key in('sau','hazar','lakh','dashamlav','minus','abhi','bajkar','aaj') or key[:2]=='mo' or key[0]=='d' and key[1:].isdigit()
    a,_=k.create(t,voice='hf_alpha',speed=.97,lang='hi');a=trim(a);a=a*(.11/np.sqrt((a**2).mean()));a=np.concatenate([a,np.zeros(600 if frag else 2400)]).clip(-.98,.98)
    sf.write('t.wav',a,24000);subprocess.run(['ffmpeg','-y','-v','error','-i','t.wav','-b:a','48k',f],check=True)
print('DONE',len(J))
