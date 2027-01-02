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
const C={"repro_short":"for (i in 0...short.length) if (short[i] && short[i + 1]) return i;","minus":"for (i in 0...flags.length) if (flags[i] && flags[i - 1]) return i;","plus":"for (i in 0...flags.length) if (flags[i] && flags[i + 1]) return i;","interp":"for (i in 0...flags.length) if (flags[i] && '$i' == '') return i;","interpb":"for (i in 0...flags.length) if (flags[i] && '${i}' == '') return i;","elem":"final src:Array<Int> = [1];\n\t\tfor (i in 0...flags.length) if (flags[i]) n += src[i];","logconv":"for (i in 0...flags.length) if (flags[i] && '' + log == '' + (i + 1)) return i;","modulo":"for (i in 0...flags.length) if (flags[i] && flags[(i + 1) % flags.length]) return i;","compre":"n = [for (i in 0...flags.length) if (flags[i] && i + 1 > 0) i].length;","compreBinder":"for (k in [for (i in 0...3) log]) for (j in 0...flags.length) if (flags[j] && j > 0 && '' + k == '') n++;"};
const only=process.argv[3]&&process.argv[3].split(',');
for(const [k,b] of Object.entries(C)){ if(only&&!only.includes(k))continue;
 fs.writeFileSync(P+'/a/src/A.hx',fn(b).replace('flags:Array<Bool>',k=='repro_short'?'short:Array<Bool>':'flags:Array<Bool>')+rest);
 const r=[B,T].map(e=>{const o=cp.spawnSync('node',[e,'lint','src','--rule','prefer-keyvalue-loop','--no-oracle','--fix','--dry-run','--verbose'],{cwd:P+'/a',encoding:'utf8'});const s=o.stdout+o.stderr;const m=s.match(/(\d+) edit\(s\)/);const d=s.match(/fix DECLINED — (.{0,70})/);return (m?m[1]:'?'+s.slice(0,200))+(d?' D:'+d[1]:'')});
 console.log(k.padEnd(16),'BASE',r[0],'\n'.padEnd(18),'TIP ',r[1]);
}
