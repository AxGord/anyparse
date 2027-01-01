import sys,glob,os
P=sys.argv[1]
def R(p):return open(p).read().split('\n')
ov=lambda ls:sum(max(0,len(l.expandtabs(4))-140) for l in ls)
tot=[0]*4;w=[];diff=0
for f in sorted(glob.glob(P+'/fzbase/s/*.hx')):
  a=R(f);b=R(f.replace('fzbase','fztip'))
  tot[0]+=len(a);tot[1]+=len(b);tot[2]+=ov(a);tot[3]+=ov(b);diff+=a!=b
  if ov(b)>ov(a) or len(b)>len(a): w.append((os.path.basename(f),len(a),len(b),ov(a),ov(b)))
print('lines base/tip, excess base/tip',tot,'differ',diff,'worse',len(w));print(w[:40])
