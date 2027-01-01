import sys,random,os
d=sys.argv[1]; random.seed(7); os.makedirs(d,exist_ok=True)
def text(n,ip):
  o=[];l=0
  while l<n:
    r=random.random()
    t='${name}' if r<ip else '${foo(a, b)}' if r<ip*1.5 else '$c' if r<ip*2 else 'x'*random.choice([2,3,5,7,9,14])
    sep=random.choice([' ',' ',' ',' ',', ','\\n','/'])
    o.append(t+sep); l+=len(t+sep)
  return ''.join(o)
def lit():
  s="'"+text(random.choice([60,110,125,140,180,260,400]),random.choice([0,.08,.2]))+"'"
  r=random.random()
  if r<.15: s+=' + name'
  elif r<.25: s+=" + bar('a', 'b')"
  elif r<.35: s+=" + bar('a', 'b') + '"+text(90,.1)+"'"
  elif r<.42: s="name + "+s
  return s
hosts=["final m: String = %s;","throw new Exception(%s);","g(%s, name, a);","g(name, a, %s);","g([1, 2, 3, 4], name, %s);","return predField('elseIsCall', [bareArg(NODE, rule), { name: CAP, type: macro : Int }, { name: SUM_MODE, type: macro : Int }], macro : Bool, macro anyparse.grammar.haxe.glue.HxTernaryBranchBlocks.isPlainHead(c, a, b), %s);","items.push({ name: name, doc: %s, type: macro : Int });","final m: String = cond ? %s : 'other';","if (cond) out.add(%s) else out.add('b');","g(x -> { a1(); b1(); }, name, %s);","h(%s).then(() -> done(name), e -> fail(e, name));","final m = [name => %s];"]
tr=['','','',' // why it is as long as it is here',' // '+'z'*60]
for i in range(700):
  b=random.choice(hosts)%lit()+random.choice(tr)
  ind='\t\t'
  if random.random()<.3: b='if (cond) {\n\t\t\tfor (i in 0...3) {\n\t\t\t\t'+b+'\n\t\t\t}\n\t\t}'
  open(d+'/F%03d.hx'%i,'w').write("class C {\n\n\tfunction f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {\n"+ind+b+"\n\t}\n\n\tfunction foo(x: Int, y: Int): Int return x + y;\n\n\tfunction bar(x: String, y: Dynamic): String return x;\n\n}\n")
