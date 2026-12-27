package anyparse.check.haxe.facts;

import anyparse.check.LintConfig.OracleConfig;
import anyparse.check.haxe.facts.TypedFactsCache;
import anyparse.check.haxe.oracle.CompilerOracle;
import anyparse.check.haxe.oracle.OracleCache;
import anyparse.check.haxe.oracle.OracleCoverage;
import anyparse.check.haxe.oracle.OracleDeclaration;
import anyparse.check.haxe.oracle.OracleRunMemo;
import anyparse.check.haxe.oracle.ReachDefinesProbe;
import anyparse.core.ContentHash;
import anyparse.core.FileLines;
import anyparse.core.ReachBuildsEngine;
import anyparse.core.TempScratch;
import anyparse.grammar.json.JsonText;
import anyparse.macro.EmbeddedSource;
import anyparse.proc.PendingRuns;
import anyparse.proc.ProcessRun;
import anyparse.proc.ProcessSpawn.ProcessSpawn;
import anyparse.query.CompilerFacts;
import anyparse.query.FileIdentity;
import anyparse.query.ReachLiveness.ReachConfiguration;
import haxe.io.Path;

/**
 * One configuration's facts compile: its position among the run's configurations, its probe directory, the file the hook
 * writes, and the compile's arguments — and, when the define probe's compile carries the hook
 * (`ReachDefinesProbe.ProbeRider`), that probe's directory and the rider it was given.
 */
typedef FactsCompile = {
	var index: Int;
	var oracle: OracleConfig;
	var dir: String;
	var out: String;
	var args: Array<String>;
	var reach: Null<String>;
	var rider: Null<ProbeRider>;
}

/** A configuration whose facts an earlier run compiled of the same input (`TypedFactsCache`), at its position among the run's. */
typedef StoredCompile = { var index: Int; var oracle: OracleConfig; var stored: TypedFactsStored; }

/** The key of each configuration of a run and the record an earlier run stored under it (`TypedFactsCache`), in order. */
typedef StoreLookup = { var keys: Array<Null<TypedFactsKey>>; var held: Array<Null<TypedFactsStored>>; }

/**
 * The facts compiles `TypedFactsProbe.start` left running, and what `finish` needs to read them: the configurations
 * dropped before any compile, the compiles in job order with the fingerprint each input had when it started (`inputs`,
 * in a run that remembers) and, in a run that reads stored facts, the key each had (`keys`), the configurations answered
 * from the store instead (`stored`), and the baselines compiled after them in the same batch with theirs. `runs` is null
 * on a target that cannot spawn a compile.
 */
typedef FactsProbe = {
	var dropped: Array<{ name: String, reason: String }>;
	var asked: Array<FactsCompile>;
	var inputs: Array<Null<String>>;
	var keys: Array<Null<TypedFactsKey>>;
	var stored: Array<StoredCompile>;
	var memo: Null<OracleRunMemo>;
	var baselines: Array<OracleConfig>;
	var before: Array<Null<String>>;
	var runs: Null<PendingRuns>;
}

/**
 * What the compiler typed, for every configured compiler oracle: one compile of the configuration's own hxml with the
 * `TypedFactsMacro` hook, which writes the typed tree's facts to a file once typing ended, read into one
 * `CompilerFacts` table. A run whose compiles carry the builds' probe answers a configuration whose input an earlier run
 * compiled from what that run stored (`TypedFactsCache`), under the verdict cache's content fingerprint — a `--fix` run
 * only before it has written anything (`OracleRunMemo.readsStored`). The compiles overlap (`ProcessSpawn.parallelism`).
 * A configuration that cannot be asked, fails to compile, or leaves no
 * complete file contributes no facts and is named in the table's `dropped`.
 *
 * ## The facts file
 *
 * JSON Lines. Offsets are the compiler's `Position.min`/`max` (codepoints, `max` exclusive). A position is
 * `[min, max]` in the file of the record carrying it (`f`), or `[i, min, max]` in the file a `file` record announced
 * as index `i`. A fact outside the node's body range — another file or elsewhere in its own — was spliced in by
 * inlining or a macro, and sits at the callee's positions: the compiler keeps no range for the call site it replaced.
 * Ids are the compiler's type paths: a type is
 * `pack.Name` (a private type's package ends in `_Module`), a field node `pack.Name.field` (the constructor is `new`,
 * the static initializer `__init__`, a further overload `field~n`), a nested function `<enclosing node id>@<min>`,
 * suffixed `#n` in the rare case two share an offset.
 *
 * - `{"k":"facts","v":1,"inline":B}` first; `{"k":"end","nodes":N,"types":N}` last — a file without it is incomplete;
 *   one closes each round of the hook, which the compiler runs again over the types defined after it ran.
 *   The compile keeps `keep-inline-positions`, so an inlined body stays at its callee's positions.
 * - `{"k":"target","n":S}` second: the target the compile generates code for (`target.name`: `cpp`, `js`, `eval`, …), which
 *   decides what a conversion into a typed place does to a value (`UncheckedConversions`).
 * - `{"k":"file","i":N,"path":S}`; `{"k":"src","path":S,"len":N,"md5":S}` — the UTF-8 length and MD5 of every
 *   file a record is homed in, as the compile read it: a table reading another text has no facts for the file.
 * - `{"k":"type","id","f","p","kind","pack", params?, meta?, ext?, …}` — `kind` is `class`, `interface`, `impl` (an
 *   abstract's implementation class, `abs` naming the abstract), `abstract` (`under`, `from`, `to`, `impl`), `enum`
 *   (`ctors`: `{n, t}`) or `typedef` (`target`). A class or interface has `sup`, `ifaces` and `fields`:
 *   `{n, k, t, p, s?, fin?, ext?, over?, meta?}`, `k` being `method`, `inline`, `dynamic`, `macro` or
 *   `var(<read>,<write>)` with the accessors `default`, `null`, `never`, `call`, `inline`, `resolve`, `require`, `ctor`.
 *   A `@:generic` instance is a class of its own with `of`, the generic class at its arguments. `builds`: the printed
 *   macro calls of `@:build`/`@:autoBuild`/`@:genericBuild`. `code` (a type's or a field's): the
 *   argument of each metadata pasting target code into the output (`TypedFactsShapes.CODE_METAS`), null for one that is no
 *   string literal. A `macro` field is always reachable from outside the program.
 *   An import alias (`import pack.T as U`), which no module lists, is a `typedef` of its own, a record per declaration.
 * - `{"k":"node","id","f","p","kind","owner","t", s?, name?, gen?, gi?, inl?, ov?, inc?, …facts}` — `kind` is `method`,
 *   `ctor`, `var` (an initializer), `init` (`__init__`), `fn` (a function expression) or `local` (a function bound to a
 *   local never assigned again). `p` is the body's range. `gen`: a macro placed the body outside its type's file. `gi`: a
 *   `@:generic` instance's copy of its generic class's body. `inl`: the node an inlined body spliced this function into.
 *   A `gen`, `gi` or `inl` node is found by id, never by a range of its file. `ov`: the overload index. `inc`: markers.
 *   The facts, each list deduplicated:
 *   - `params`: `{n, t}` — the function's parameters, in order; the compiler gives a parameter no position of its own.
 *   - `calls`: `{t?, a, sig?, r?, rp?, rt, p, s?, d?, o?, x?}` — `a` is the field access `FInstance`/`FStatic`/`FAnon`/`FDynamic`/
 *     `FClosure`/`FEnum` with `t` = `<declaring type>.<field>` (a bare name for `FAnon`/`FDynamic`) and `r`/`rp` the
 *     receiver's type and position; `fieldValue` for a field that holds a replaceable value (a variable of a function
 *     type, a `dynamic` method); `super` (`t` = `<super>.new`); `local` (`t` = the local function's node id); `ident`
 *     (a native identifier); `value` (a call of any other value, `r` its type); `inlined` (`t` = the method — `inline`, or
 *     inlined by its call site — whose body was spliced in, positioned at that body; `s` is where it ran: the range of the
 *     innermost expression of the node's own range around the call site it replaced, the whole body when none is, and `d`
 *     the method's declared range, which holds the code the call spliced in; a body a spliced body spliced in turn is a
 *     call of its own at the same `s`). `sig` is the signature chosen among a field's overloads. `rt` is the result
 *     type. A property access IS a call of `get_x`/`set_x`; an abstract operator, `@:from` or `@:to` is a call of the
 *     implementation class's static. `o`: of a call handing its first argument to a `Dynamic` parameter, that argument's
 *     type, with `x` when it is an object of exactly the class its type names, as a converted operand (`strs`) is: no
 *     flow names a value of the parameter's own type, and a spliced call's argument lies in the text of another method.
 *   - `news`: `{t, ty, p, gb?}` — the class and the instance type; `gb`, the `@:genericBuild` class the text constructs,
 *     whose build the compiler resolves, at the type arguments the text writes, to `t` (`TypedFactsMacro.genericBuilt`).
 *   - `fields`: `{f, a, o?, r, t, p, w?, u?, m?, fresh?, h?}` — a field read (a write when `w`) that is not a callee; `o` is
 *     the declaring type, absent for a structure or a dynamic access. A read has `u`, how its value is used: `call` (the
 *     receiver of a call, `m` the called field), `index` (an array indexed to read), `elemWrite` (an array indexed to
 *     write, see `elems`), `member` (the receiver of a field read that is no method closure), `memberWrite` (the
 *     receiver of a field write), `compare` (an operand of a comparison, a `switch` subject), `iter` (the iterated value
 *     of a kept `for`), `update` (the read half of a compound assignment or increment of the field) or `value` — anything
 *     else: an argument, a stored, returned or thrown value, a method closure's receiver, a discarded value. A read the
 *     compiler holds in a local — a lowered loop's array, a compound element write's receiver — or that a local of the
 *     node is initialized with or an assignment statement stores in one, is used as the local is read, and as each local
 *     of the node a read of it is stored in: one fact per distinct use, all at the read's position and marked `h`,
 *     `value` for a local never read or read from a nested function. A local read spliced into an inline method of its
 *     own class declaring no parameter is the receiver of a call of that method. A write has `fresh` when every value its
 *     right side produces is an array literal, a `new Array` or `null` and the assignment's own value is discarded: the
 *     field alone holds it.
 *   - `elems`: `{r, rp, p}` — an element write `a[i] = v`, `a[i] += v` or `a[i]++`, on any receiver; `r`/`rp` are the
 *     array's type and position, which is its own read's, as a call's `rp` is: a `fields` read (`u` = `elemWrite`), a
 *     `reads` entry, a call.
 *   - `flows`: `{s, d, c, p, x?}` — a value of type `s` reaching a place of type `d`, `c` being `var`, `assign`, `arg`,
 *     `ret`, `arr`, `obj`, `throw` or `cast` (an unchecked cast, always kept). A branching value flows once per branch
 *     at the branch's own type; a place of no type is `Dynamic`, and so is every argument of a callee of no function
 *     type; each rest argument flows into the rest element type. Otherwise kept only when the types differ beyond `Null<>`.
 *     `x`: the value is an object of exactly the class its type names, as a converted operand's (`strs`) is.
 *   - `hands`: `{t, s, d, p}` — a value of type `s` handed to `t`, a field of an extern class (target code, which no fact
 *     describes), at a parameter it declares of type `d`, its own type parameters unapplied: one per value-producing leaf
 *     of each argument of a call, a construction or a super constructor call, a rest argument at the rest element type.
 *   - `gens`: `{d, s, p}` — a field declaring type parameters of its own (a generic method), read or called: its declared
 *     type `d` and the type `s` the compiler instantiated it at there, which say what each of its parameters stands for.
 *   - `strs`: `{o, p, x?}` — a non-String operand of a String `+` or `+=`, and a non-String thrown value, which the
 *     exception wrapping the compiler adds after typing hands to `Std.string` (`haxe.ValueException`) — unless it is an
 *     object of exactly a class extending `haxe.Exception`, which it throws as it is. `x`: the operand is an object of
 *     exactly the class its type names — a construction, or a local initialized with one of its own type and never
 *     written again.
 *   - `iters`: `{v, i, p}` — a `for` the compiler kept (it lowers an Array loop to a `while` and unrolls a constant one).
 *   - `refl`: `{t, n?, c?, v?, r?, x?, h?, p}` — a `Reflect.*`/`Type.*` call, its first literal string and its first type
 *     argument; `v` when the member, or the class itself, is read as a value — whatever calls it later is reflection. `r` is
 *     the type of its first argument — the object an access by name acts on — with `x` when that is an object of exactly
 *     the class its type names, `h` when it is `this`.
 *   - `native`: `{w, n, p, c?, cc?, h?}` — `syntax` for a `*.Syntax` call, `ident` for every native identifier, read or
 *     called. `c` is the text of a call's first argument when that is a string literal: the target code a `__cpp__` or a
 *     `Syntax.code` pastes, what that code may name; for an identifier a chain of field accesses is rooted at
 *     (`untyped __global__.String`), the chain itself. `cc` marks a call carrying code (`TypedFactsShapes.CODE_INTRINSICS`,
 *     `SYNTAX_CODE_MEMBERS`) whose text is computed. `h` lists the types of the values a call of the site, or one through
 *     such a chain, hands its target code.
 *   - `vars`: `{n, t, p}` — a local or loop binder (compiler temporaries are left out).
 *   - `reads`: `[min, max, type]` (foreign: `[i, min, max, type]`) — a read of a local, at the identifier.
 *   - `exps`: `{p, a, t?, d?}` — code spliced in where no inlined method is declared, rooted at `p`: in the body's own
 *     code, and in the code of a method an inlined call spliced in when a macro is declared around it. `t` is the macro
 *     method declared around the root and `d` its declared range, which holds the code it built; `a` is the innermost
 *     expression around the root of the code it was written in — the body's, or the spliced method's — where the
 *     compiler replaced the call of the macro. Without `t`, no macro is declared there either.
 *   - `fns`: the node ids of the functions nested directly in this one.
 *
 * ## Markers (`inc`) — what a consumer answers Unknown for
 *
 * - `inline-site-unknown`: a body was spliced in; its facts are the node's but no range says where they run, so a range
 *   query not covering the whole node is Unknown — unless it reads them by the `s` and `d` of their `inlined` calls.
 * - `macro-expansion`: a spliced body no method could be matched to — an expression macro's expansion, or
 *   an inlined piece that carries only its declaring type's range (an abstract's `this`); as above, and no callee is named.
 *   Each such body is an `exps` record.
 * - `reflection-inlined`: a `Reflect`/`Type` body was inlined; its call, name and arguments are gone. Each fact of such a
 *   body also names the method whose declared code holds it, `reflection-from:<pack.Type.method>`, or says that none does,
 *   `reflection-unattributed`: what a consumer may still read off the members a node spliced in.
 * - `stale-foreign` (added by the table): a fact positioned in a file whose text the table no longer has was dropped.
 *
 * ## Type strings
 *
 * ```
 * type  := '?'                                   unknown: an unbound monomorph, or nested deeper than the bound
 *        | 'Dynamic' ['<' type '>']
 *        | '$' path                              a type parameter (`$pack.Class.T`)
 *        | path ['<' type (',' type)* '>']       class, enum, typedef (not expanded), abstract — `Null<T>` included
 *        | 'Class<' path '>' | 'Enum<' path '>' | 'Abstract<' path '>'   a type expression's statics
 *        | '(' [arg (',' arg)*] ')->' type       arg := ['?'] type
 *        | '{' [field (',' field)*] '}'          field := ['?'] name ':' type, sorted by name
 * path  := the type id above
 * ```
 */
@:nullSafety(Strict) final class TypedFactsProbe {

	/** The bound of the random suffix that keeps two runs' probe directories apart. */
	private static inline final DIRECTORY_SUFFIX_BOUND: Int = 0x7fffffff;

	/** Spawn buffer, in bytes: the facts go to a file, the compile prints only its warnings. */
	private static inline final BUFFER: Int = 64 * 1024 * 1024;

	/** The hook's initialization macro. */
	private static inline final HOOK: String = 'anyparse.check.haxe.facts.TypedFactsMacro.run';

	/** The defines the hook's compile needs (`compileArgs`). */
	private static final HOOK_DEFINES: Array<String> = ['keep-inline-positions'];

	/** The hook's modules, by class-path-relative path, written into each compile's probe directory. */
	private static final MACRO_FILES: Array<{ path: String, text: String }> = [
		{ path: 'anyparse/check/haxe/facts/TypedFactsMacro.hx', text: EmbeddedSource.text('anyparse/check/haxe/facts/TypedFactsMacro.hx') },
		{ path: 'anyparse/check/haxe/facts/TypedFactsWalk.hx', text: EmbeddedSource.text('anyparse/check/haxe/facts/TypedFactsWalk.hx') },
		{
			path: 'anyparse/check/haxe/facts/TypedFactsTypeStrings.hx',
			text: EmbeddedSource.text('anyparse/check/haxe/facts/TypedFactsTypeStrings.hx')
		},
		{
			path: 'anyparse/check/haxe/facts/TypedFactsShapes.hx',
			text: EmbeddedSource.text('anyparse/check/haxe/facts/TypedFactsShapes.hx')
		},
		{ path: 'anyparse/query/FactKinds.hx', text: EmbeddedSource.text('anyparse/query/FactKinds.hx') },
		{ path: 'anyparse/query/FactsTypeText.hx', text: EmbeddedSource.text('anyparse/query/FactsTypeText.hx') },
		{ path: 'anyparse/query/FileClock.hx', text: EmbeddedSource.text('anyparse/query/FileClock.hx') },
		{ path: 'anyparse/query/FileIdentity.hx', text: EmbeddedSource.text('anyparse/query/FileIdentity.hx') },
		{ path: 'anyparse/grammar/json/JsonText.hx', text: EmbeddedSource.text('anyparse/grammar/json/JsonText.hx') }
	];

	/**
	 * The table over every configuration of `oracles` that answered, each compiled once (the compiles overlap):
	 * `start` and `finish` in one step.
	 */
	public static function probeAll(oracles: Array<OracleConfig>): Null<CompilerFacts> {
		return finish(start(oracles));
	}

	/**
	 * `probeAll` started in the BACKGROUND: the compiles — and in a run that remembers, the baseline of the same tree
	 * beside each (`wanted`) — run while the caller goes on; `finish` answers the table, `abandon` ends them unread. A lint
	 * run that expects to be asked starts them before its first pass, so they overlap the checks instead of following the
	 * first check that asks. A run whose memo reads sources (`OracleRunMemo.grammar`) hands each hook to the define probe's
	 * compile instead (`ReachDefinesProbe.ProbeRider`): one compile per configuration then answers the facts, the baseline
	 * and the builds.
	 */
	public static function start(oracles: Array<OracleConfig>): FactsProbe {
		final dropped: Array<{ name: String, reason: String }> = [];
		final asked: Array<FactsCompile> = [];
		#if (sys || nodejs)
		final memo: Null<OracleRunMemo> = OracleRunMemo.of(oracles);
		final carried: Bool = memo?.grammar != null;
		final cache: StoreLookup = lookup(memo, oracles);
		final keys: Array<Null<TypedFactsKey>> = [];
		final stored: Array<StoredCompile> = [];
		for (i => oracle in oracles) {
			final held: Null<TypedFactsStored> = cache.held[i];
			if (held != null) {
				final record: TypedFactsStored = held;
				stored.push({ index: i, oracle: oracle, stored: record });
				continue;
			}
			final prepared: Null<FactsCompile> = prepare(oracle, i, carried);
			if (prepared != null) {
				asked.push(prepared);
				keys.push(cache.keys[i]);
			} else {
				dropped.push({
					name: OracleDeclaration.describeOracle(oracle),
					reason: oracle.unavailable ?? 'its probe directory could not be written'
				});
			}
		}
		if (memo != null) fileStored(memo, stored);
		final inputs: Array<Null<String>> = memo == null ? [] : memo.fingerprints([ for (a in asked) a.oracle ]);
		final ahead: Array<Int> = memo == null
			? []
			: [ for (k in 0...asked.length) if (asked[k].rider == null && wanted(memo, asked[k].oracle, inputs[k])) k ];
		final baselines: Array<OracleConfig> = [ for (k in ahead) asked[k].oracle ];
		final runs: PendingRuns = ProcessSpawn.startAll([ for (a in asked) { args: a.args, cwd: a.oracle.dir } ].concat(
			[ for (b in baselines) { args: OracleCoverage.probeArgs(b.hxml, b.defines), cwd: b.dir } ]
		), carried ? ReachDefinesProbe.BUFFER : BUFFER, ProcessSpawn.parallelism());
		return {
			dropped: dropped,
			asked: asked,
			inputs: inputs,
			keys: keys,
			stored: stored,
			memo: memo,
			baselines: baselines,
			before: [ for (k in ahead) inputs[k] ],
			runs: runs
		};
		#else
		return {
			dropped: dropped,
			asked: asked,
			inputs: [],
			keys: [],
			stored: [],
			memo: null,
			baselines: [],
			before: [],
			runs: null
		};
		#end
	}

	/**
	 * The table `probe` compiled, blocking until its compiles ended: every configuration that answered, with the rest in
	 * its `dropped` and why; null only on a target that cannot spawn a compile. A compile that reported an error is dropped
	 * even when it wrote a complete file: typing goes on past an error, and what it recovers with — an unbound monomorph, a
	 * branch left out — reads exactly like a fact, so the table could not tell the two apart. The files are read and added
	 * one at a time, in the order of the configurations, so no two dumps are held at once; a configuration answered from the
	 * store reads its dump there. The baselines compiled beside, and what the define probe's compiles answered (`fileRidden`),
	 * are filed in the run's memo, and each dump a compile carrying the builds' probe wrote is stored for a later run.
	 */
	public static function finish(probe: FactsProbe): Null<CompilerFacts> {
		#if (sys || nodejs)
		final pending: Null<PendingRuns> = probe.runs;
		if (pending == null) return null;
		final runs: Array<ProcessRun> = pending.await();
		final asked: Array<FactsCompile> = probe.asked;
		final memo: Null<OracleRunMemo> = probe.memo;
		if (memo != null && probe.baselines.length > 0) {
			final after: Array<Null<String>> = memo.fingerprints(probe.baselines);
			for (j in 0...probe.baselines.length) memo.file(probe.baselines[j], true, probe.before[j], after[j], runs[asked.length + j]);
		}
		final readings: Map<Int, TypedFactsRidden> = [];
		final again: Array<Int> = memo == null ? [] : fileRidden(memo, probe, runs, readings);
		final redone: Array<ProcessRun> = compiledAgain(asked, again);
		for (k => i in again) runs[i] = redone[k];
		final after: Array<Null<TypedFactsKey>> = probe.keys.exists(k -> k != null) && readings.keys().hasNext()
			? TypedFactsCache.keys(asked.map(a -> a.oracle), engine()) : [];
		final facts: CompilerFacts = CompilerFacts.create(
			file -> try sys.io.File.getContent(file) catch (exception: haxe.Exception) null, memoised(Sys.getCwd())
		);
		for (d in probe.dropped) facts.dropped.push(d);
		final stored: Array<StoredCompile> = probe.stored;
		var next: Int = 0;
		for (i in 0...asked.length) {
			while (next < stored.length && stored[next].index < asked[i].index) addStored(facts, stored[next++]);
			final dump: Null<FactsDump> = answer(asked[i].oracle, runs[i], asked[i].out);
			final ridden: Null<TypedFactsRidden> = readings[i];
			if (dump == null) {
				facts.dropped.push({ name: OracleDeclaration.describeOracle(asked[i].oracle), reason: failureOf(runs[i]) });
			} else {
				facts.add(dump);
				dump.text.close();
				if (ridden != null && after.length > 0)
					TypedFactsCache.store(asked[i].oracle, probe.keys[i], after[i], asked[i].out, ridden);
			}
			discardAll(asked[i]);
		}
		while (next < stored.length) addStored(facts, stored[next++]);
		return facts;
		#else
		return null;
		#end
	}

	/** End `probe`'s compiles unread and delete what they were given — a run that was never asked for the facts. */
	public static function abandon(probe: FactsProbe): Void {
		probe.runs?.cancel();
		#if (sys || nodejs)
		for (a in probe.asked) discardAll(a);
		#end
	}

	/** The arguments of the facts compile of `hxml` under `defines`, writing to `out` with the hook found under `dir`. */
	public static function compileArgs(hxml: String, defines: Array<String>, dir: String, out: String): Array<String> {
		// `keep-inline-positions` leaves an inlined body at the callee's positions: without it every fact of the body lands
		// on the call site's range and reads as the type of the call itself
		return CompilerOracle.defineFlags(defines.concat(HOOK_DEFINES)).concat([hxml, '--no-output']).concat(hookArgs(dir, out));
	}

	/**
	 * The hook's arguments, after the build's own: a later class path wins, so a project holding its own copy of the
	 * hook — anyparse — still runs the one written under `dir`, which writes to `out`.
	 */
	private static function hookArgs(dir: String, out: String): Array<String> {
		return ['-cp', dir, '--macro', '$HOOK(${JsonText.quote(out)})'];
	}

	/**
	 * Whether the facts compile of `oracle` should bring its baseline typecheck along: the run will ask for one of the tree
	 * as it is now, the memo holds none, and it is not a run that answers baselines from the persisted cache, which
	 * already holds one for this input. The baseline is the `-v` compile, so the coverage probe of the same tree reuses it.
	 */
	private static function wanted(memo: OracleRunMemo, oracle: OracleConfig, fingerprint: Null<String>): Bool {
		if (fingerprint == null || memo.holds(oracle, fingerprint)) return false;
		if (!memo.persisted) return true;
		// the persisted cache files a verdict under its own fingerprint, not the run's
		final persisted: Null<String> = OracleCache.fingerprint(oracle.hxml, oracle.dir, oracle.defines);
		return persisted == null || OracleCache.lookup(oracle.hxml, oracle.dir, persisted, oracle.defines) == null;
	}

	/**
	 * File in the run's `memo` what each compile of `probe` the define probe's compile carried answers besides the facts
	 * (`ReachDefinesProbe.readRidden`) — its `-v` typecheck and its build — and name the ones of several arms, whose facts
	 * a plain compile answers again: the hook joins the last arm only, under defines the plain compile gives the first.
	 */
	private static function fileRidden(
		memo: OracleRunMemo, probe: FactsProbe, runs: Array<ProcessRun>, readings: Map<Int, TypedFactsRidden>
	): Array<Int> {
		final grammar: Null<GrammarPlugin> = memo.grammar;
		final ridden: Array<Int> = [ for (i in 0...probe.asked.length) if (probe.asked[i].rider != null) i ];
		if (grammar == null || ridden.length == 0) return [];
		final after: Array<Null<String>> = memo.fingerprints([ for (i in ridden) probe.asked[i].oracle ]);
		final known: Map<String, Bool> = [];
		final again: Array<Int> = [];
		for (k => i in ridden) {
			final compile: FactsCompile = probe.asked[i];
			final rider: Null<ProbeRider> = compile.rider;
			if (rider == null) continue;
			final reading: RiddenReading = ReachDefinesProbe.readRidden(compile.oracle, runs[i], rider, grammar, known);
			if (reading.arms > 1) again.push(i);
			final verbose: Null<ProcessRun> = reading.verbose;
			final configuration: Null<ReachConfiguration> = reading.configuration;
			if (verbose == null || configuration == null) continue;
			final typecheck: ProcessRun = verbose;
			final build: ReachConfiguration = configuration;
			readings[i] = { verbose: typecheck, configuration: build };
			memo.file(compile.oracle, true, probe.inputs[i], after[k], verbose);
			memo.fileBuild(compile.oracle, probe.inputs[i], after[k], configuration);
		}
		return again;
	}

	/**
	 * The plain facts compiles of the compiles of `asked` that `again` numbers: each hook's first round rewrites the facts
	 * file whole, so nothing the shared compile left there survives.
	 */
	private static function compiledAgain(asked: Array<FactsCompile>, again: Array<Int>): Array<ProcessRun> {
		return again.length == 0
			? []
			: ProcessSpawn.runAll([
				for (i in again) {
					args: compileArgs(asked[i].oracle.hxml, asked[i].oracle.defines, asked[i].dir, asked[i].out),
					cwd: asked[i].oracle.dir
				}
			], BUFFER, ProcessSpawn.parallelism());
	}

	/** Why the compile `run` left no facts, in one line. */
	private static function failureOf(run: ProcessRun): String {
		if (run.failure != '') return run.failure;
		if (run.status == 0) return 'it wrote no facts file';
		final first: String = StringTools.trim(run.err.split('\n').find(l -> StringTools.trim(l) != '' && l.indexOf('Warning') < 0) ?? '');
		return 'the compile failed (status ${run.status})' + (first == '' ? '' : ': $first');
	}

	/**
	 * A hash of the code a stored facts compile answers by — the hook's modules, the defines it adds, and the define probe's
	 * engine its compile carries — so another engine's record misses.
	 */
	private static function engine(): String {
		return ContentHash.md5(
			MACRO_FILES.map(f -> '${f.path}\n${f.text}')
				.concat(HOOK_DEFINES)
				.concat([ReachBuildsEngine.digest()])
				.join('\n')
		);
	}

	/**
	 * The key of each configuration of `oracles` and the record an earlier run stored under it, both null for every one in a run
	 * that reads no stored facts: only one standing where it began does (`OracleRunMemo.readsStored`).
	 */
	private static function lookup(memo: Null<OracleRunMemo>, oracles: Array<OracleConfig>): StoreLookup {
		final keys: Array<Null<TypedFactsKey>> = memo != null && memo.readsStored()
			? TypedFactsCache.keys(oracles, engine())
			: [ for (_ in oracles) null ];
		return {
			keys: keys,
			held: [ for (i in 0...oracles.length) {
				final key: Null<TypedFactsKey> = keys[i];
				key == null ? null : TypedFactsCache.load(oracles[i], key);
			} ]
		};
	}

	/**
	 * File in the run's `memo` what each compile of `stored` answered besides the facts — its `-v` typecheck and its build —
	 * under the input each configuration reads now, the one its stored key was just read for: the baseline and the builds of
	 * that input then compile nothing either, nor does the coverage in a report (`OracleRunMemo.coverageRun`).
	 */
	private static function fileStored(memo: OracleRunMemo, stored: Array<StoredCompile>): Void {
		if (stored.length == 0) return;
		final now: Array<Null<String>> = memo.fingerprints(stored.map(s -> s.oracle));
		for (k => s in stored) {
			memo.fileRecalled(s.oracle, now[k], () -> s.stored.ridden.verbose);
			memo.fileBuild(s.oracle, now[k], now[k], s.stored.ridden.configuration);
		}
	}

	/**
	 * Add to `facts` the dump `s` stored, or, when another run replaced the dump since this run read its record, compile that
	 * configuration now: a replaced dump is a miss, never a lost configuration, so the cache cannot change a run's answer.
	 * Its baseline and build were filed from the record; only a failed compile drops it.
	 */
	private static function addStored(facts: CompilerFacts, s: StoredCompile): Void {
		#if (sys || nodejs)
		final name: String = OracleDeclaration.describeOracle(s.oracle);
		final lines: Null<FileLines> = TypedFactsCache.dump(s.oracle, s.stored);
		if (lines != null) {
			facts.add({ name: name, text: lines, file: memoised(s.oracle.dir ?? Sys.getCwd()) });
			lines.close();
			return;
		}
		final compile: Null<FactsCompile> = prepare(s.oracle, s.index, false);
		if (compile == null) {
			facts.dropped.push({ name: name, reason: s.oracle.unavailable ?? 'its probe directory could not be written' });
			return;
		}
		final run: ProcessRun = ProcessSpawn.runAll([{ args: compile.args, cwd: s.oracle.dir }], BUFFER, 1)[0];
		final dump: Null<FactsDump> = answer(s.oracle, run, compile.out);
		if (dump == null) {
			facts.dropped.push({ name: name, reason: failureOf(run) });
		} else {
			facts.add(dump);
			dump.text.close();
		}
		discardAll(compile);
		#end
	}

	#if (sys || nodejs)
	/**
	 * The facts compile of `oracle` (numbered `index` among the run's), its hook handed to the define probe's compile when
	 * the run `carried` it and that compile could be prepared; null when the probe directory cannot be written.
	 */
	private static function prepare(oracle: OracleConfig, index: Int, carried: Bool): Null<FactsCompile> {
		if (oracle.unavailable != null) return null;
		final dir: String = Path.join([
			TempScratch.root(),
			'anyparse-typed-facts-${Std.random(DIRECTORY_SUFFIX_BOUND)}-$index'
		]);
		final out: String = Path.join([dir, 'facts.jsonl']);
		try {
			for (file in MACRO_FILES) {
				sys.FileSystem.createDirectory(Path.join([dir, Path.directory(file.path)]));
				sys.io.File.saveContent(Path.join([dir, file.path]), file.text);
			}
		} catch (exception: haxe.Exception) {
			return null;
		}
		final rider: Null<ProbeRider> = carried ? {
			defines: HOOK_DEFINES,
			dir: dir,
			files: MACRO_FILES,
			tail: hookArgs(dir, out),
			hook: HOOK
		} : null;
		final reach: Null<{ dir: String, args: Array<String> }> = rider == null ? null : ReachDefinesProbe.prepare(oracle, index, rider);
		return {
			index: index,
			oracle: oracle,
			dir: dir,
			out: out,
			args: reach?.args ?? compileArgs(oracle.hxml, oracle.defines, dir, out),
			reach: reach?.dir,
			rider: reach == null ? null : rider
		};
	}

	/** The facts the compile `run` of `oracle` wrote to `out`, or null when it failed or left no file. */
	private static function answer(oracle: OracleConfig, run: ProcessRun, out: String): Null<FactsDump> {
		if (run.failure != '' || run.status != 0) return null;
		final lines: Null<FileLines> = try FileLines.open(out) catch (exception: haxe.Exception) null;
		return lines == null
			? null
			: { name: OracleDeclaration.describeOracle(oracle), text: lines, file: memoised(oracle.dir ?? Sys.getCwd()) };
	}

	/** `FileIdentity.canonical` against `root`, each path resolved once: a facts file names one path on many lines. */
	private static function memoised(root: String): (String) -> String {
		final known: Map<String, String> = [];
		return path -> {
			final hit: Null<String> = known[path];
			if (hit != null) return hit;
			final resolved: String = FileIdentity.canonical(root, path);
			known[path] = resolved;
			return resolved;
		};
	}

	/** Delete the probe directories of `compile`: the hook's, and the define probe's that carried it. */
	private static function discardAll(compile: FactsCompile): Void {
		discard(compile.dir);
		final reach: Null<String> = compile.reach;
		if (reach != null) ReachDefinesProbe.discard(reach);
	}

	/** Delete the probe directory `dir`. */
	private static function discard(dir: String): Void {
		function wipe(path: String): Void {
			if (sys.FileSystem.isDirectory(path)) {
				for (entry in sys.FileSystem.readDirectory(path)) wipe(Path.join([path, entry]));
				sys.FileSystem.deleteDirectory(path);
			} else {
				sys.FileSystem.deleteFile(path);
			}
		}
		try wipe(dir) catch (exception: haxe.Exception) { // noqa: swallowed-exception
			// a leftover probe directory costs nothing but disk: the answer does not depend on it
		}
	}
	#end

}
