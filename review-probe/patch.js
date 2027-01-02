const fs = require('fs');
const P = process.argv[2];
let s = fs.readFileSync(P + '/gen.js', 'utf8');
const i = s.indexOf('const C={');
const j = s.indexOf('};', i) + 2;
const forms = {
	repro_short: 'for (i in 0...short.length) if (short[i] && short[i + 1]) return i;',
	minus: 'for (i in 0...flags.length) if (flags[i] && flags[i - 1]) return i;',
	plus: 'for (i in 0...flags.length) if (flags[i] && flags[i + 1]) return i;',
	interp: "for (i in 0...flags.length) if (flags[i] && '$i' == '') return i;",
	interpb: "for (i in 0...flags.length) if (flags[i] && '${i}' == '') return i;",
	elem: 'final src:Array<Int> = [1];\n\t\tfor (i in 0...flags.length) if (flags[i]) n += src[i];',
	logconv: "for (i in 0...flags.length) if (flags[i] && '' + log == '' + (i + 1)) return i;",
	modulo: 'for (i in 0...flags.length) if (flags[i] && flags[(i + 1) % flags.length]) return i;',
	compre: 'n = [for (i in 0...flags.length) if (flags[i] && i + 1 > 0) i].length;',
	compreBinder: "for (k in [for (i in 0...3) log]) for (j in 0...flags.length) if (flags[j] && j > 0 && '' + k == '') n++;",
};
s = s.slice(0, i) + 'const C=' + JSON.stringify(forms) + ';' + s.slice(j);
s = s.replace('fn(b)+rest', "fn(b).replace('flags:Array<Bool>',k=='repro_short'?'short:Array<Bool>':'flags:Array<Bool>')+rest").replace('{0,20}', '{0,70}');
fs.writeFileSync(P + '/gen2.js', s);
