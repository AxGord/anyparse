import sys,os
P=sys.argv[1]
def w(a,b): return ' '.join('w%d'%i for i in range(a,b))
H="], macro : Bool, macro anyparse.grammar.haxe.glue.HxTernaryBranchBlocks.isPlainHead(c, a, b), "
H2="], macro : Bool, macro anyparse.grammar.haxe.glue.HxTernaryBranchBlocks.isPlainHead(name, a, b), "
def host(h,t): return "\t\treturn predField('elseIsCall', [\n\t\t\tbareArg(NODE, rule),\n\t\t\t{ name: CAP, type: macro : Int },\n\t\t\t{ name: SUM_MODE, type: macro : Int }\n\t\t"+h+t+");"
c={
'N1':"\t\tfinal m: String = '"+w(100,130)+"' + bar('a', 'b') + '"+w(200,224)+"wxyza';",
'N2':"\t\tfinal m: String = '"+w(100,130)+"' + bar('a', 'b') + '"+w(200,224)+"wxyz';",
'N3':"\t\tthrow new Exception('"+w(100,130)+"' + bar('a', 'b') + '"+w(200,224)+"wxyza');",
'N4':"\t\tfinal m: String = bar('a', 'b') + '"+w(100,120)+"' + bar('a', 'b') + '"+w(200,223)+"'; // why it is as long as it is here",
'N5':"\t\treturn '"+w(100,140)+"' + bar('a', 'b') + '"+w(200,223)+"'; // why it is as long as it is here",
'N6':"\t\tg(name, '"+w(100,140)+"' + bar('a', 'b') + '"+w(200,223)+"'); // why it is as long as it is here",
}
if 1: {}
for k,v in c.items():
  open(P+'/src/'+k+'.txt','w').write("class C {\n\n\tfunction f(name: String, a: Int, b: Int, c: Int): Void {\n"+v+"\n\t}\n\n\tfunction bar(x: String, y: Dynamic): String return x;\n\n\tfunction foo(x: Int, y: Int): Int return x + y;\n\n}\n")
