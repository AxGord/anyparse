package unit.dev;

import anyparse.grammar.json.JsonText;
import sys.io.File;
import unit.cli.CliFixture;

/**
 * A `haxe` first on PATH that runs the compiler behind it once per distinct input and answers a repeat with what that run
 * wrote: the one answer to "a test compiles the same scratch tree again and again and the compiler is not its subject".
 *
 * An input is the arguments without the path of the output, and every file of the directory the call runs in, by content; a
 * class path outside that directory is the checkout's own, which no test changes. A failed compile is never kept, and a call
 * with no `-js` output goes to the compiler. What was kept ends with the body, so no compile is answered from another process.
 */
@:nullSafety(Strict) final class CompileOnce {

	/** `body` run with the stand-in ahead of the `haxe` PATH names now. */
	public static function during(body: () -> Void): Void {
		TempDir.with(dir -> {
			final behind: String = Sys.getEnv('PATH') ?? '';
			final standIn: String = dir.file('haxe');
			File.saveContent(standIn, script(dir.file('kept'), behind));
			js.node.Fs.chmodSync(standIn, '755');
			CliFixture.withEnv('PATH', '${dir.path}:$behind', body);
		});
	}

	/**
	 * The stand-in: it keeps a compile under `store` and finds the compiler on the PATH `behind`. The output is kept last, so
	 * a compile cut half-way is not a kept one.
	 */
	private static function script(store: String, behind: String): String return [
		'#!${js.Node.process.execPath}',
		'const store = ${JsonText.quote(store)}, behind = ${JsonText.quote(behind)};',
		'const fs = require("fs"), path = require("path");',
		'const argv = process.argv.slice(2), at = argv.indexOf("-js") + 1, log = process.env.APQ_MUTANT_MACRO_LOG;',
		'const options = {env: {...process.env, PATH: behind}, maxBuffer: 1 << 28};',
		'const compile = () => require("child_process").spawnSync("haxe", argv, options);',
		'const answer = (out, err, status) => { fs.writeSync(1, out); fs.writeSync(2, err); process.exitCode = status ?? 1; };',
		'const inputOf = () => {',
		'  const hash = require("crypto").createHash("sha256");',
		'  hash.update(JSON.stringify(argv.filter((_, i) => i !== at)));',
		'  for (const file of fs.readdirSync(".", {recursive: true}).sort()) {',
		'    if (file.split(path.sep)[0] === ".git" || !fs.statSync(file).isFile()) continue;',
		'    const text = fs.readFileSync(file);',
		'    hash.update(JSON.stringify([file, text.length]));',
		'    hash.update(text);',
		'  }',
		'  return hash.digest("hex");',
		'};',
		'const run = () => {',
		'  if (at === 0) { const ran = compile(); return answer(ran.stdout, ran.stderr, ran.status); }',
		'  const kept = path.join(store, inputOf()), part = name => path.join(kept, name);',
		'  if (!fs.existsSync(part("output"))) {',
		'    const ran = compile();',
		'    if (ran.status !== 0) return answer(ran.stdout, ran.stderr, ran.status);',
		'    fs.mkdirSync(kept, {recursive: true});',
		'    fs.writeFileSync(part("out"), ran.stdout);',
		'    fs.writeFileSync(part("err"), ran.stderr);',
		'    if (log && fs.existsSync(log)) fs.copyFileSync(log, part("log"));',
		'    fs.copyFileSync(argv[at], part("output"));',
		'  } else {',
		'    if (fs.existsSync(part("log"))) fs.copyFileSync(part("log"), log);',
		'    fs.copyFileSync(part("output"), argv[at]);',
		'  }',
		'  answer(fs.readFileSync(part("out")), fs.readFileSync(part("err")), 0);',
		'};',
		'run();',
		''
	].join('\n');

}
