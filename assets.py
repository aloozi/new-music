import math as m, random, wave, array, os, struct,zlib
from math import sin,exp,pi
os.makedirs('assets',exist_ok=True)
def png(path,n,pixels):
 def chunk(k,d):
  return struct.pack('>I',len(d))+k+d+struct.pack('>I',zlib.crc32(k+d))
 open(path,'wb').write(b'\x89PNG\r\n\x1a\n'+chunk(b'IHDR',struct.pack('>IIBBBBB',n,n,8,6,0,0,0))+chunk(b'IDAT',zlib.compress(pixels))+chunk(b'IEND',b''))
def color(s):return bytes.fromhex(s)
for j,palette in enumerate(['091534 498ba7 ffc19e 08263b','1c0d3b a53770 ffa565 210f32','041a26 218c85 b7f9c1 021725']):
 random.seed(j)
 a,b,c,d=map(color,palette.split())
 pixels=bytearray()
 n=700
 ridges=[]
 for k in range(6):
  phases=[random.random()*6 for _ in range(10)]
  ridges.append([.46+.053*k+sum(.085*sin(x*5*1.95**l+phases[l])*.56**l for l in range(10)) for x in [i/n for i in range(n)]])
 for i in range(n):
  pixels.append(0)
  y=i/n
  for h in range(n):
   x=h/n
   r=m.hypot(x-.63,y-.385)
   t=min(1,y*2)
   rgb=[(1-t)**2*u+2*t*(1-t)*v+t*t*w for u,v,w in zip(a,b,c)]
   noise=random.gauss(0,4)+110*exp(-r*10)
   if r<.111:rgb=[255,230,185]
   if y<.3 and random.random()<.001:noise+=150
   for k,row in enumerate(ridges):
    if y>row[h]:
     rgb=[u+(v-u)*(.53-.097*k) for u,v in zip(d,b)]
     noise=random.gauss(0,3)
   pixels.extend([min(255,max(0,int(v+noise))) for v in rgb]+[255])
 png('assets/%d.png'%j,n,pixels)
 rate=22050
 data=array.array('h')
 beat=[.625,.5,.75][j]
 for step in range(64):
  root=[45,41,48,43][step//8%4]+[0,3,-2][j]
  chord=[0,3 if step//8%4==0 else 4,7,12,19]
  for i in range(round(rate*beat)):
   t=i/rate
   s=0
   for k,offset in enumerate(chord):
    f=440*2**((root+offset-69)/12)
    u=t+step%8*beat
    s+=.09*sin(2*pi*f*u)*min(1,u*4,(beat*8-u)*3)
    if k==[3,2,4,2,1,3,2,1][(step+j)%8]:
     s+=.24*sin(4*pi*f*t)*exp(-5*t)*min(1,t*80,(beat-t)*45)
   data.append(int(31000*s))
 with wave.open('assets/%d.wav'%j,'wb') as w:
  w.setparams((1,2,rate,0,'NONE','NONE'));w.writeframes(data.tobytes())
