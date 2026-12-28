package anyparse.check.haxe.oracle;

import anyparse.core.TempScratch;
import anyparse.proc.PendingRuns;
import anyparse.proc.ProcessRun;
import anyparse.proc.ProcessSpawn;
import anyparse.proc.SpawnJob;
import anyparse.query.FileIdentity;
import anyparse.query.OracleProvider.DisplayTypeOracle;
import anyparse.query.SymbolIndex;
import anyparse.query.TypeSyntax.TypeSyntaxReader;
import anyparse.query.TypingService;
import haxe.io.Path;

using anyparse.util.Groups;

/**
 * The `p="…"` position of a display `<type>` reply — the region the compiler says its answer
 * describes, in the compiler's own 1-based line / column coordinates. `byLine` marks the
 * multi-line spelling (`lines A-B`), whose bounds are whole LINES (`first`..`last`); otherwise
 * `first`/`last` are the column bounds of `characters A-B` on `line`.
 */
typedef TypeReplyPosition = {
	file: String,
	line: Int,
	first: Int,
	last: Int,
	byLine: Bool
};

/**
 * One request of `CompilerDisplayOracle.positionsOver`: the server on `port` of `hxml` run from `cwd` under `defines`,
 * and the name at offset `at` of `content` it is asked about.
 */
typedef PositionRequest = {
	port: Int,
	hxml: String,
	cwd: Null<String>,
	defines: Array<String>,
	content: String,
	at: Int
};

/**
 * What one request of `CompilerDisplayOracle.positionsOver` came back with: the `position` the compiler names, null for none,
 * and whether the request was `heard` — false when its client ended without an exit status, so the server may be a mute one.
 */
typedef PositionAnswer = { position: Null<TypeReplyPosition>, heard: Bool };

/**
 * A `TypeOracle` backed by the Haxe DISPLAY protocol against a warm compilation
 * server — the compiler-oracle TAIL for a resolver-unreachable autofix (the
 * generics / inference locals `explicit-local-type`'s structural arm cannot pin).
 * Lifecycle: `start` spawns `haxe --wait <port>` in the background, as a TETHERED job of a background batch
 * (`ProcessSpawn.startAll`, `SpawnJob.tethered`) so the server dies with the run however the run ends — a SIGTERM or
 * SIGKILL of `apq` included, which used to leave it behind as a direct child no handler was left to reap — WARMS it with
 * one `haxe --connect <port> <hxml> --no-output`, and returns a handle; `typeAt`
 * queries `haxe --connect <port> <hxml> --display <file>@<bytePos>@type` per finding
 * and parses the `<type>...</type>` reply; `stop` kills the server. The server keeps
 * the compilation cached, so each query is a fast incremental round-trip rather than
 * a fresh full compile — the difference that makes hundreds of queries practical.
 *
 * ## Why the server is queries-only, never post-write verification
 *
 * The Haxe compilation server invalidates a module by mtime at ONE-SECOND
 * granularity, so a write-then-reverify within the same second reads the STALE
 * module (a fresh write reverting a break is not re-picked-up within that
 * second). This oracle therefore does READ-ONLY type queries against files unchanged since the warm; the
 * caller applies edits and verifies with a FRESH `CompilerOracle.typecheck` (a new process always
 * reads current bytes). Never route a post-edit typecheck through this server.
 *
 * ## Why it stays ONE configuration
 *
 * `compilerOracle` declares a LIST, and everything that VERIFIES an edit asks every configuration
 * that typechecks it. This class is not one of those: post-write verification was deliberately taken
 * away from it by the paragraph above, so what it needs is the one configuration in which the rule
 * asks for a type — a second configuration would answer the same read-only query about a build the
 * rule is not reasoning about. Widening it to the list would be a change with no question behind it. On a multi-arm hxml
 * the answer is the FIRST arm's (see `CompilerServer.connectArgs`), whichever arm the queried file is really compiled by.
 *
 * ## Target
 *
 * The query path is `#if nodejs` (the target `apq` ships on) — `spawn` for the
 * background server, `spawnSync` for each `--connect`. On any other target `start`
 * returns null (the oracle is unavailable and the assisted pass degrades to
 * report-only), so the class type-checks everywhere while only the nodejs path runs.
 * A missing `haxe`, a port that never comes up, or a spawn error all yield a null
 * `start` / a null `typeAt` — the oracle degrades, never throws.
 */
@:nullSafety(Strict) final class CompilerDisplayOracle extends PositionTypeOracle implements DisplayTypeOracle {

	/** Total `typeAt` queries this process — a spawn counter tests read to prove the no-config gate. */
	public static var invocations(default, null): Int = 0;

	/** Output the server may write before its batch's driver ends it — far more than a `--wait` server ever prints. */
	private static inline final SERVER_OUTPUT: Int = 256 * 1024 * 1024;

	/** Output a position reply may carry: one `<pos>` element, or an error. */
	private static inline final REPLY_OUTPUT: Int = 1024 * 1024;

	/** The compiler's reply to a display request whose cursor lies in no file it takes for the display file. */
	private static final NO_COMPLETION_POINT: String = 'No completion point was found';

	/** The compiler flag a display request is spelled with. */
	private static final DISPLAY: String = '--display';

	private final _hxml: String;
	private final _cwd: Null<String>;

	/** The configuration's `-D` defines — every connect to the server carries them, the warm included. */
	private final _defines: Array<String>;

	private final _port: Int;

	#if nodejs
	/** The batch whose one job IS the server. */
	private final _server: PendingRuns;

	/**
	 * Source text per queried file, read once and kept for the rest of this oracle's life
	 * — `answerAt` needs it to turn a reply's line/column position back into a byte offset.
	 */
	private final _sources: Map<String, String> = [];
	#end

	/** Cached winning display-path form index (see `pathForms`); -1 until the first successful query probes it. */
	private var _pathForm: Int = -1;

	#if nodejs
	private function new(
		typeSyntax: TypeSyntaxReader, hxml: String, cwd: Null<String>, defines: Array<String>, port: Int, server: PendingRuns
	) {
		super(typeSyntax);
		_hxml = hxml;
		_cwd = cwd;
		_defines = defines;
		_port = port;
		_server = server;
	}
	#else
	private function new(typeSyntax: TypeSyntaxReader, hxml: String, cwd: Null<String>, defines: Array<String>, port: Int) {
		super(typeSyntax);
		_hxml = hxml;
		_cwd = cwd;
		_defines = defines;
		_port = port;
	}
	#end

	public function typeAt(file: String, bytePos: Int): Null<String> {
		invocations++;
		#if nodejs
		// The server matches the display path against the module path AS THE COMPILER RECORDED
		// IT, which mirrors the `-cp` form: a relative classpath (`-cp .`) records cwd-relative,
		// an absolute one (`-cp /abs/src`) records that absolute string (NOT symlink-resolved).
		// We cannot parse the hxml, so try both forms and cache the one that resolves — every
		// file in a run shares a classpath convention, so this probes once.
		final forms: Array<String> = pathForms(file);
		if (_pathForm >= 0 && _pathForm < forms.length) {
			final cached: Null<String> = queryReply(forms[_pathForm], bytePos);
			if (cached != null) return answerAt(cached, file, bytePos);
		}
		for (i in 0...forms.length) {
			final out: Null<String> = queryReply(forms[i], bytePos);
			if (out == null) continue;
			_pathForm = i;
			return answerAt(out, file, bytePos);
		}
		return null;
		#else
		return null;
		#end
	}

	/** Reap the background server. Idempotent and exception-safe. */
	public function stop(): Void {
		#if nodejs
		_server.cancel();
		#end
	}

	/**
	 * Where the compiler says the declaration of the name each of `requests` asks about is written, the request's `content`
	 * read as the text of `file` in place of its bytes on disk (`-D display-stdin`); a null position for one it names none for.
	 * Asked at once within the compile budget: requests to one server wait their turn there, requests to different servers
	 * overlap. A request still waiting after `bound` milliseconds is ended and answers `heard: false`.
	 * The caller drops each server's cached module of `file` first: a module a compile cached is answered from instead of
	 * the text handed in.
	 */
	public static function positionsOver(file: String, requests: Array<PositionRequest>, bound: Int): Array<PositionAnswer> {
		invocations += requests.length;
		final out: Array<PositionAnswer> = [ for (_ in requests) { position: null, heard: true } ];
		#if nodejs
		if (requests.length == 0) return out;
		final dir: Null<String> = try
			js.node.Fs.mkdtempSync(Path.join([TempScratch.root(), 'apq-display-']))
		catch (exception: haxe.Exception)
			null;
		if (dir == null) return out;
		final inputs: Null<Map<String, String>> = stdinFiles(dir, requests);
		if (inputs == null) {
			ProcessSpawn.dropBatch(dir);
			return out;
		}
		final forms: Array<Array<String>> = requests.map(request -> displayForms(file, request.cwd));
		var asking: Array<Int> = [ for (i in 0...requests.length) i ];
		var form: Int = 0;
		while (asking.length > 0) {
			final replies: Array<ProcessRun> = ProcessSpawn.runAll(
				asking.map(i -> positionJob(requests[i], forms[i][form], inputs, bound)), REPLY_OUTPUT, ProcessSpawn.parallelism(), false,
				CompilerServer.batchBound(bound)
			);
			final next: Array<Int> = [];
			for (k => i in asking) {
				final reply: String = replies[k].out + replies[k].err;
				// A path the compiler does not take for the display file's has it read the disk text, where the cursor names nothing.
				if (reply.indexOf(NO_COMPLETION_POINT) == -1)
					out[i] = { position: parsePositionResponse(reply), heard: replies[k].status != null }
				else if (form + 1 < forms[i].length)
					next.push(i);
			}
			asking = next;
			form++;
		}
		ProcessSpawn.dropBatch(dir);
		#end
		return out;
	}

	/**
	 * Start a warm display server for `hxml` (run from `cwd`) under the configuration's `defines`
	 * and return a handle, or null when one could not be brought up — no `haxe`, no free port
	 * after several tries, or a non-nodejs target. A returned handle MUST be `stop`ped to reap
	 * the server process.
	 *
	 * The defines are part of the configuration it answers for: two configurations may share one
	 * hxml and differ only in a define, and a server warmed without it types a build nobody judges.
	 * They are placed by `CompilerServer.connect`, the one spelling the typecheck shares.
	 */
	public static function start(
		typeSyntax: TypeSyntaxReader, hxml: String, ?cwd: String, ?defines: Array<String>, ?candidate: () -> Int
	): Null<CompilerDisplayOracle> {
		#if nodejs
		var attempt: Int = 0;
		while (attempt < CompilerServer.MAX_PORT_ATTEMPTS) {
			attempt++;
			final free: Null<Int> = CompilerServer.freePort([], candidate);
			if (free == null) return null;
			final port: Int = free;
			final server: PendingRuns = ProcessSpawn.startAll([{ args: ['--wait', '$port'], cwd: null, tethered: true }], SERVER_OUTPUT, 1);
			if (CompilerServer.warm(port, hxml, cwd, defines))
				return new CompilerDisplayOracle(typeSyntax, hxml, cwd, defines ?? [], port, server);
			server.cancel();
		}
		return null;
		#else
		return null;
		#end
	}

	/**
	 * The type text of a `--display …@type` reply — the content of the first
	 * `<type …>…</type>` element, XML-decoded and trimmed — or null when the reply
	 * carries no `<type>` (an error line such as `No completion point was found`, a
	 * `Type not found`, or empty output). PURE: no process, unit-testable.
	 */
	public static function parseTypeResponse(raw: String): Null<String> {
		final open: Int = raw.indexOf('<type');
		if (open < 0) return null;
		final gt: Int = raw.indexOf('>', open);
		if (gt < 0) return null;
		final close: Int = raw.indexOf('</type>', gt);
		if (close < 0) return null;
		final body: String = raw.substring(gt + 1, close).htmlUnescape();
		final trimmed: String = body.trim();
		return trimmed == '' ? null : trimmed;
	}

	/**
	 * The `p="<file>:<line>: …"` attribute of a display `<type>` reply — WHICH expression the
	 * compiler answered about — or null when the reply carries none or spells it in a form this
	 * does not know. The two spellings Haxe emits are `characters <a>-<b>` (1-based columns on
	 * one line) and `lines <a>-<b>` (a whole-line range, when the expression spans several).
	 * PURE: no process, no file, unit-testable.
	 *
	 * `p` is read as the FIRST `p="` inside the opening tag, which is where Haxe writes it — the
	 * documentation attribute `d` follows it, and attribute values are entity-escaped, so neither
	 * a `>` nor a stray `p="` from the doc text can be reached before it.
	 */
	public static function parseTypePosition(raw: String): Null<TypeReplyPosition> {
		final open: Int = raw.indexOf('<type');
		if (open < 0) return null;
		final gt: Int = raw.indexOf('>', open);
		if (gt < 0) return null;
		final head: String = raw.substring(open, gt);
		final pAt: Int = head.indexOf('p="');
		if (pAt < 0) return null;
		final endQuote: Int = head.indexOf('"', pAt + 3);
		return endQuote < 0 ? null : parsePositionText(head.substring(pAt + 3, endQuote).htmlUnescape());
	}

	/**
	 * The first `<pos>` of a `--display …@position` reply — where the declaration of the name asked about is written — or
	 * null when the reply carries none (an error line, an empty `<list>`). PURE: no process, unit-testable.
	 */
	public static function parsePositionResponse(raw: String): Null<TypeReplyPosition> {
		final open: Int = raw.indexOf('<pos>');
		final close: Int = open < 0 ? -1 : raw.indexOf('</pos>', open);
		return close < 0 ? null : parsePositionText(raw.substring(open + '<pos>'.length, close).htmlUnescape());
	}

	/**
	 * Whether the region `pos` names in `source` COVERS `bytePos` — the query offset the reply
	 * is supposed to answer for. A `@type` request whose offset the compiler cannot map to an
	 * expression is not refused: it is answered for a DIFFERENT, usually enclosing, expression,
	 * and the reply is indistinguishable from a good one until its own position is read.
	 * (A `@type` query on the `a` of a local inside a map comprehension's body replies with the
	 * enclosing comprehension's position two lines up and its `haxe.ds.Map<…>` type, type
	 * parameters and all.)
	 *
	 * The end is INCLUSIVE: `pmax` bounds the expression, and one byte of slack costs at most an
	 * answer about a construct ending exactly at the cursor, while a strict end would abstain on
	 * any off-by-one this spelling picks up across compiler versions. Out-of-range line numbers
	 * yield true — nothing about them refutes the reply. PURE: no process, unit-testable.
	 */
	public static function replyCovers(source: String, pos: TypeReplyPosition, bytePos: Int): Bool {
		final starts: Array<Int> = lineStarts(source);
		final head: Int = (pos.byLine ? pos.first : pos.line) - 1;
		if (head < 0 || head >= starts.length) return true;
		final from: Int = pos.byLine ? starts[head] : starts[head] + pos.first - 1;
		final to: Int = pos.byLine ? (pos.last < starts.length ? starts[pos.last] : source.length) : starts[head] + pos.last - 1;
		return bytePos >= from && bytePos <= to;
	}

	/** Byte offset of each line start in `source`, index 0 being line 1. */
	public static function lineStarts(source: String): Array<Int> {
		final out: Array<Int> = [0];
		final n: Int = source.length;
		for (i in 0...n) if (source.fastCodeAt(i) == '\n'.code) out.push(i + 1);
		return out;
	}

	/**
	 * The declaration of `index` the compiler's position `pos` names: a type declared in the indexed file the position's
	 * path is (or ends with — the longest such), whose declaration holds the position and whose name the text there is.
	 * `Unknown` for any other position — a member, a local, a file outside the index. PURE: no process.
	 */
	public static function declarationAt(index: SymbolIndex, pos: TypeReplyPosition): Resolution {
		var file: Null<FileInfo> = null;
		// the longest indexed path the reply's ends with: `a/b/Mod.hx` before a toplevel `Mod.hx`
		for (f in index.allFiles())
			if ((pos.file == f.file || pos.file.endsWith('/${f.file}')) && (file == null || f.file.length > file.file.length)) file = f;
		final source: Null<String> = file == null ? null : index.sourceOf(file.file);
		if (file == null || source == null || pos.byLine) return Resolution.Unknown;
		final starts: Array<Int> = lineStarts(source);
		if (pos.line < 1 || pos.line > starts.length) return Resolution.Unknown;
		final from: Int = starts[pos.line - 1] + pos.first - 1;
		final named: String = source.substring(from, starts[pos.line - 1] + pos.last - 1);
		final host: FileInfo = file;
		final found: Array<TypeDeclInfo> = host.types.filter(t -> t.name == named && t.span.from <= from && from < t.span.to);
		return found.length == 1 ? Declared({ file: host, type: found[0] }) : Resolution.Unknown;
	}

	/**
	 * A position as the compiler spells one — `<file>:<line>: characters <a>-<b>` (1-based columns on one line) or
	 * `<file>:<line>: lines <a>-<b>` (whole lines) — or null in any other form. PURE.
	 */
	private static function parsePositionText(payload: String): Null<TypeReplyPosition> {
		final byLine: Bool = payload.lastIndexOf(': lines ') > payload.lastIndexOf(': characters ');
		final marker: String = byLine ? ': lines ' : ': characters ';
		final at: Int = payload.lastIndexOf(marker);
		if (at < 0) return null;
		final colon: Int = payload.lastIndexOf(':', at - 1);
		if (colon < 0) return null;
		final line: Null<Int> = Std.parseInt(payload.substring(colon + 1, at));
		final dash: Int = payload.indexOf('-', at + marker.length);
		if (line == null || dash < 0) return null;
		final first: Null<Int> = Std.parseInt(payload.substring(at + marker.length, dash));
		final last: Null<Int> = Std.parseInt(payload.substring(dash + 1));
		return first == null || last == null ? null : {
			file: payload.substring(0, colon),
			line: line,
			first: first,
			last: last,
			byLine: byLine
		};
	}

	/**
	 * Each distinct `content` of `requests`, framed for `-D display-stdin` (`CompilerServer.displayStdin`) in a file of
	 * `dir`, by content; null when one could not be written.
	 */
	private static function stdinFiles(dir: String, requests: Array<PositionRequest>): Null<Map<String, String>> {
		final out: Map<String, String> = [];
		#if nodejs
		var count: Int = 0;
		for (request in requests) if (!out.exists(request.content)) {
			final input: String = Path.join([dir, 'stdin-${count++}']);
			try
				js.node.Fs.writeFileSync(input, CompilerServer.displayStdin(request.content))
			catch (exception: haxe.Exception)
				return null;
			out[request.content] = input;
		}
		#end
		return out;
	}

	/** The client process asking `request`'s server for a position, the display file spelled `form`, its text read from `inputs`. */
	private static function positionJob(request: PositionRequest, form: String, inputs: Map<String, String>, bound: Int): SpawnJob {
		final bytePos: Int = haxe.io.Bytes.ofString(request.content.substring(0, request.at)).length;
		return {
			args: CompilerServer.connectArgs(
				request.port, request.hxml, ['-D', 'display-stdin', DISPLAY, '$form@$bytePos@position'], request.defines
			),
			cwd: request.cwd,
			stdin: inputs[request.content],
			timeout: bound
		};
	}

	#if nodejs
	private inline function connectRun(extra: Array<String>): Null<String> {
		return CompilerServer.connect(_port, _hxml, _cwd, extra, _defines)?.output;
	}

	/**
	 * The raw display reply for `path` when it carries a `<type>` element, else null. The
	 * path-form probe in `typeAt` reads only THAT — a reply the position check goes on to
	 * reject still proves the form resolves, so the winning form is cached once either way.
	 */
	private function queryReply(path: String, bytePos: Int): Null<String> {
		final out: Null<String> = connectRun([DISPLAY, '$path@$bytePos@type']);
		return out != null && parseTypeResponse(out) != null ? out : null;
	}

	/** The reply's type text when the reply DESCRIBES `bytePos` (`replyCovers`), else null. */
	private function answerAt(raw: String, file: String, bytePos: Int): Null<String> {
		final pos: Null<TypeReplyPosition> = parseTypePosition(raw);
		if (pos == null) return parseTypeResponse(raw);
		if (Path.withoutDirectory(pos.file) != Path.withoutDirectory(file)) return null;
		final src: Null<String> = sourceOf(file);
		// Unreadable source cannot refute the reply, and refusing on that would turn every
		// query on a file the linter holds only in memory into an abstention.
		return if (src == null)
			parseTypeResponse(raw)
		else if (replyCovers(src, pos, bytePos))
			parseTypeResponse(raw)
		else
			null;
	}

	/** `file`'s bytes as the compiler read them, cached per file; null when it cannot be read through any of its `pathForms`. */
	private function sourceOf(file: String): Null<String> {
		final cached: Null<String> = _sources[file];
		if (cached != null) return cached;
		for (form in pathForms(file)) {
			final text: Null<String> = try sys.io.File.getContent(form) catch (exception: haxe.Exception) null;
			if (text == null) continue;
			_sources[file] = text;
			return text;
		}
		return null;
	}

	/**
	 * Candidate display paths for `file` — the compiler matches the module by the path form its
	 * classpath used, which we cannot know, so we try each and cache the winner. For a relative
	 * `file`: the oracleDir-joined absolute, the process-cwd absolute (`absPath`, when oracleDir
	 * differs from the process cwd), the cwd-relative, and the raw path. Deduped, order = likeliest first.
	 */
	private inline function pathForms(file: String): Array<String> {
		return formsOf(file, _cwd);
	}

	/** Every spelling of `file` a display request may name it by, its real path first (`formsOf`). */
	private static function displayForms(file: String, cwd: Null<String>): Array<String> {
		final forms: Array<String> = [FileIdentity.realPath(file)];
		for (form in formsOf(file, cwd)) addForm(forms, form);
		return forms;
	}

	/** `pathForms` for a client run from `cwd`. */
	private static function formsOf(file: String, cwd: Null<String>): Array<String> {
		final out: Array<String> = [];
		if (haxe.io.Path.isAbsolute(file)) {
			addForm(out, file);
		} else {
			if (cwd != null) addForm(out, joinCwd(cwd, file));
			addForm(out, absPath(file));
		}
		addForm(out, relativeToCwd(file, cwd));
		addForm(out, file);
		return out;
	}

	/**
	 * `file` made relative to `cwd` (the compile-server client cwd) so the display path
	 * matches the module the compiler registered; unchanged when `cwd` is null or not a prefix.
	 */
	private static function relativeToCwd(file: String, cwd: Null<String>): String {
		if (cwd == null) return file;
		final prefix: String = cwd.endsWith('/') ? cwd : '$cwd/';
		return file.startsWith(prefix) ? file.substring(prefix.length) : file;
	}

	private static inline function addForm(out: Array<String>, p: String): Void {
		out.pushUnique(p);
	}

	/** `file` resolved against the process cwd (node-normalised, NOT symlink-followed), or `file` on failure. */
	private static function absPath(file: String): String {
		return try sys.FileSystem.absolutePath(file) catch (exception: haxe.Exception) file;
	}

	/** `cwd`/`file` joined (single slash), or `file` when `cwd` is null. */
	private static function joinCwd(cwd: Null<String>, file: String): String {
		if (cwd == null) return file;
		final base: String = cwd.endsWith('/') ? cwd.substring(0, cwd.length - 1) : cwd;
		return '$base/$file';
	}
	#end

}
