const fs=require('fs'),cp=require('child_process');const P=process.argv[2];
const B='/tmp/anyparse-base-engine/ac223b9f65e1ddac2b2c07e691f181dd403d6fea/apq.js',T='/home/user/.wt/anyparse/PREFER-KEYVALUE-LOOP-NEIGHBOUR-READ/bin/apq.js';
const rest=`

class Log {
	final seen:Array<Bool> = [];

	public function new() {}

	public function toString():String {
		seen.push(true);
		return '';
	}
}

enum Box {
	Some(i:Log);
	None;
}
`;
const inner=(op)=>`for (j in 0...flags.length) if (flags[j] && j > 0 && ${op}) n++;`;
const fn=(b)=>`class A {
	public static function f(flags:Array<Bool>, box:Box, logs:Array<Log>, log:Log):Int {
		var n:Int = 0;
		${b}
		return n;
	}
}`;
const I=inner("'' + i == ''");
const C={
 repro:`for (i in 0...flags.length) if (flags[i] && flags[i + 1]) return i;`,
 rangeouter:`for (i in 0...3) ${I}`,
 element:`for (i in logs) ${I}`,
 capture:`for (i in 0...3) switch box {\n\t\t\tcase Some(i): ${I}\n\t\t\tcase None:\n\t\t}`,
 capturevar:`for (i in 0...3) switch box {\n\t\t\tcase Some(var i): ${I}\n\t\t\tcase None:\n\t\t}`,
 barecapture:`for (i in 0...3) switch log {\n\t\t\tcase i: ${I}\n\t\t}`,
 innerlocal:`for (i in 0...3) {\n\t\t\tfinal i = log;\n\t\t\t${I}\n\t\t}`,
 innerlocaltyped:`for (i in 0...3) {\n\t\t\tfinal i:Log = log;\n\t\t\t${I}\n\t\t}`,
 afterloop:`final i = log;\n\t\tfor (i in 0...3) n++;\n\t\t${I}`,
 loopthenelem:`for (i in 0...3) n++;\n\t\tfor (i in logs) ${I}`,
 innerloop:`for (i in 0...3) for (i in logs) ${I}`,
 lambda:`for (i in 0...3) logs.map(i -> {\n\t\t\t${I}\n\t\t});`,
 lambda2:`for (i in 0...3) logs.map((i) -> {\n\t\t\t${I}\n\t\t});`,
 anonfn:`for (i in 0...3) logs.map(function(i) {\n\t\t\t${I}\n\t\t});`,
 catchv:`for (i in 0...3) try {\n\t\t\tn++;\n\t\t} catch (i:Log) {\n\t\t\t${I}\n\t\t}`,
 catchuntyped:`for (i in 0...3) try {\n\t\t\tn++;\n\t\t} catch (i) {\n\t\t\t${I}\n\t\t}`,
 multivar:`for (i in 0...3) {\n\t\t\tvar k = 0, i = log;\n\t\t\t${I}\n\t\t}`,
 localfn:`for (i in 0...3) {\n\t\t\tfunction i():Int return 1;\n\t\t\t${I}\n\t\t}`,
 kvalue:`for (i in 0...3) for (k => i in logs) ${I}`,
 kkey:`for (i => x in logs) ${I}`,
 parenrange:`for (i in (0...3)) ${I}`,
 selfinit:`for (i in 0...3) {\n\t\t\tvar i = log;\n\t\t\tvar i = i;\n\t\t\t${I}\n\t\t}`,
 ternaryrange:`for (i in n > 0 ? 0...3 : 0...2) ${I}`,
 objpat:`for (i in 0...3) switch {a: log} {\n\t\t\tcase {a: i}: ${I}\n\t\t}`,
 arrpat:`for (i in 0...3) switch logs {\n\t\t\tcase [i]: ${I}\n\t\t\tcase _:\n\t\t}`,
 eqpat:`for (i in 0...3) switch box {\n\t\t\tcase Some(i = _): ${I}\n\t\t\tcase _:\n\t\t}`,
};
const only=process.argv[3]&&process.argv[3].split(',');
for(const [k,b] of Object.entries(C)){ if(only&&!only.includes(k))continue;
 fs.writeFileSync(P+'/a/src/A.hx',fn(b)+rest);
 const r=[B,T].map(e=>{const o=cp.spawnSync('node',[e,'lint','src','--rule','prefer-keyvalue-loop','--no-oracle','--fix','--dry-run','--verbose'],{cwd:P+'/a',encoding:'utf8'});const s=o.stdout+o.stderr;const m=s.match(/(\d+) edit\(s\)/);const d=s.match(/fix DECLINED — (.{0,20})/);return (m?m[1]:'?'+s.slice(0,200))+(d?' D:'+d[1]:'')});
 console.log(k.padEnd(16),'BASE',r[0],'\n'.padEnd(18),'TIP ',r[1]);
}
