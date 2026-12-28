package unit.check.haxe.oracle;

/**
 * A `haxe` first on PATH whose `--wait` server accepts connections and leaves some of them unanswered, for the tests of
 * every wait on a warm server; any other call is the real compiler. The one answer to "a compilation server that accepts
 * and never answers".
 */
final class SilentServer {

	#if nodejs
	/** How long a held client waits before the server lets go of it and exits: past any bound a test hands the pool. */
	private static inline final PATIENCE_MS: Int = 20000;

	/**
	 * Listens on 127.0.0.1 at its first argument. A request that contains the text in the file `mute` beside it is noted in
	 * `held` and never answered; any other, and every one while there is no such file, gets a display reply. A client held
	 * past the second argument's milliseconds is noted in `let-go` and the server exits, and none starts again: a run with no
	 * bound of its own then ends instead of standing with the test.
	 */
	private static final SERVER: String = 'const ['
		+ 'port,patience]=process.argv.slice(2),fs=require("fs"),at=n=>require("path").join(__dirname,n);'
		+ 'const note=n=>fs.appendFileSync(at(n),"x");if(fs.existsSync(at("let-go")))process.exit(1);'
		+ 'const muted=t=>fs.existsSync(at("mute"))&&t.includes(fs.readFileSync(at("mute"),"utf8"));'
		+ 'require("net").createServer(c=>{let '
		+ 'text="",done=false;c.on("error",()=>{});c.on("data",d=>{text+=d.toString("latin1");'
		+ 'if(done||!text.endsWith("\\0"))return;done=true;if(!muted(text)){c.end(\'{"jsonrpc":"2.0",'
		+ '"id":1,"result":null}\\n\');return}'
		+ 'note("held");const t=setTimeout(()=>{note("let-go");process.exit(1)},'
		+ 'Number(patience));c.on("close",()=>clearTimeout(t))})}).listen(Number(port),"127.0.0.1")';

	/** Where the server's script stands, with what it is told and what it notes. */
	private final _dir: String;

	private function new(dir: String) {
		_dir = dir;
	}

	/** From now on no request that contains `text` is answered: none at all for ''. */
	public function mute(text: String): Void {
		sys.io.File.saveContent('$_dir/mute', text);
	}

	/** How many requests were left unanswered. */
	public function held(): Int {
		return sys.FileSystem.exists('$_dir/held') ? sys.io.File.getContent('$_dir/held').length : 0;
	}

	/** Whether a client waited until the server gave up on it. */
	public function letGo(): Bool {
		return sys.FileSystem.exists('$_dir/let-go');
	}

	/** `body` run with every `haxe --wait` such a server, which answers everything until `mute` says otherwise. */
	public static function serving(body: SilentServer -> Void): Void {
		final dir: String = CliFixture.writeDir('apq_silent_server', [{ name: 'server.js', source: SERVER }]);
		final path: String = Sys.getEnv('PATH') ?? '';
		final node: String = js.Node.process.execPath;
		sys.io.File.saveContent(
			'$dir/haxe',
			'#!/bin/sh\n[ "$$1" = --wait ] && exec \'$node\' \'$dir/server.js\' "$$2" $PATIENCE_MS\nPATH=\'$path\' exec haxe "$$@"\n'
		);
		js.node.Fs.chmodSync('$dir/haxe', '755');
		CliFixture.always(
			CliFixture.removeDir.bind(dir), () -> CliFixture.withEnv('PATH', '$dir:$path', () -> body(new SilentServer(dir)))
		);
	}
	#end

}
