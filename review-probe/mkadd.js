const fs=require('fs'),L=process.argv[2];
const load=(f)=>{const s=fs.readFileSync(L+'/review-probe/'+f,'utf8');const cut=s.slice(s.indexOf('const rest='),s.indexOf('const only='));return new Function(cut+';return {rest,fn,C};')();};
const a=load('gen.js'),b=load('gen2.js');
const apq='{"resolutionRoots":["src"],"rules":{"prefer-keyvalue-loop":{"enabled":true}}}\n';
const row=(name,src,note)=>({name,note,argv:['apq','lint','src','--rule','prefer-keyvalue-loop','--no-oracle','--fix','--verbose'],files:{'src/A.hx':src,'apq.json':apq}});
const g=(k)=>a.fn(a.C[k])+a.rest, h=(k)=>b.fn(b.C[k])+b.rest;
const inv=[
 row('range-index-neighbour-read',h('plus'),'the change of the slice: the loop is fixed and keeps i for flags[i + 1]; the base declined it. The tip is right.'),
 row('range-index-shadowed-by-capture',g('capture'),'a case capture named as the outer range index holds a Log, whose toString changes an Array<Bool>: the fix must stay declined. The tip is right (a guard no test holds).'),
 row('range-index-shadowed-by-local',g('innerlocal'),'an unannotated local named as the outer range index holds a Log: the fix must stay declined. The tip is right (a guard no test holds).'),
 row('range-index-shadowed-by-lambda-param',g('lambda'),'a lambda parameter named as the outer range index holds a Log: the fix must stay declined. The tip is right (a guard no test holds).'),
 row('range-index-shadowed-by-element-binder',g('innerloop'),'an inner element binder named as the outer range index holds a Log: the fix must stay declined. The tip is right (a guard no test holds).'),
];
fs.writeFileSync(L+'/probe-additions.json',JSON.stringify({area:'lint-fix',invocations:inv},null,1)+'\n');
console.log(inv[1].files['src/A.hx']);
