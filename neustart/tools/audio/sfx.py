# Aufruf: python3 tools/audio/sfx.py [Zielordner]  (braucht numpy)
# Erzeugt kurze, weiche Effekte (16 bit mono 44.1 kHz), deterministisch.
import numpy as np, wave
import sys
OUT=sys.argv[1] if len(sys.argv) > 1 else "assets/audio"
SR=44100
rng=np.random.default_rng(7)
def env(n,a=0.005,r=0.1):
    t=np.arange(n)/SR; e=np.minimum(t/a,1.0)*np.exp(-t/r); return e
def save(name,x):
    x=x/np.max(np.abs(x))*0.7
    with wave.open(f'{OUT}/{name}.wav','wb') as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR)
        w.writeframes((x*32767).astype('<i2').tobytes())
# Bauen: dumpfer Holz-/Metall-"Tock" mit kleinem Klick
n=int(0.25*SR); t=np.arange(n)/SR
f=np.linspace(220,140,n)
x=np.sin(2*np.pi*np.cumsum(f)/SR)*env(n,0.002,0.06)+0.4*np.sin(2*np.pi*660*t)*env(n,0.001,0.015)
x+=0.15*rng.standard_normal(n)*env(n,0.0005,0.008)
save('bauen',x)
# Abreissen: kurzes Rasseln, nach unten
n=int(0.35*SR); t=np.arange(n)/SR
noise=rng.standard_normal(n)
k=np.ones(30)/30; noise=np.convolve(noise,k,'same')
f=np.linspace(300,90,n)
x=0.8*noise*env(n,0.003,0.12)+0.5*np.sin(2*np.pi*np.cumsum(f)/SR)*env(n,0.003,0.1)
save('abreissen',x)
# Alarm: zwei Töne, sanft (Gong-artig), zweimal
seg=[]
for fr in (880,660,880,660):
    n=int(0.18*SR); t=np.arange(n)/SR
    s=(np.sin(2*np.pi*fr*t)+0.3*np.sin(2*np.pi*fr*2*t))*env(n,0.005,0.09)
    seg.append(s); seg.append(np.zeros(int(0.03*SR)))
save('alarm',np.concatenate(seg))
print('ok')
