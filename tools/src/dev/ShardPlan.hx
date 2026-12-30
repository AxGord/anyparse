package dev;

import anyparse.query.QueryNode;
import anyparse.runtime.Span;
import anyparse.util.Compare;

using StringTools;
using Lambda;

/**
 * One class, or one slice of it, placed on one shard — the `<shard>\t<token>` row `--format lines` prints. A whole
 * class has `parts` 1; a class dealt as `parts` slices is placed once per `part` (`ShardFilter`).
 */
typedef ShardPlacement = {
	shard: Int,
	cls: String,
	part: Int,
	parts: Int
};

/** A class's in-suite cost: its wall time in milliseconds and how many tests it ran (0 when unknown). */
typedef ClassWeight = { ms: Int, tests: Int };

/**
 * Everything `ShardPlan.plan` reads: the parsed runner, its text (hit
 * positions in a refusal are resolved against it), the path the messages
 * name, and how many shards to deal onto.
 */
typedef ShardPlanRequest = {
	tree: QueryNode,
	source: String,
	runner: String,
	shards: Int
};

/** A finished plan, or the refusal that stopped it — already formatted for stderr. */
enum ShardPlanResult {
	Planned(placements: Array<ShardPlacement>);
	Refused(message: String);
}

/** One registered class, or one slice of it, carrying the two keys the scheduler orders on. */
private typedef ShardEntry = {
	sticky: Bool,
	weight: Int,
	cls: String,
	part: Int,
	parts: Int
};

/**
 * The plan `dev shard` runs — deal every class registered in `test/RunTests.hx`
 * onto N `APQ_TEST` shards, or refuse.
 *
 * This is Haxe, and not the `tools/suite-shard.sh` it replaced, because the
 * script's gates are the only thing between a silently-shrunken run and a
 * green report, and a shell function is not testable. `ShardPlanTest` is
 * the first cover these gates have ever had.
 *
 * The pipeline, in the order the refusals fire:
 *
 *  1. **Extraction.** `addCase(new X())` is read as an AST shape, never as
 *     text. The script matched it with a search pattern and then stripped
 *     the name with a regex, and the pattern's `()` does NOT constrain
 *     arity — `addCase(new X(1))` matched too, and the naive strip yielded
 *     the filter string `unit.X(1))`, which selects no class at all: the
 *     shard silently runs fewer tests while class parity still passes,
 *     because the bogus name is in the plan. Here arity is structure (a
 *     `NewExpr` with children is a constructor call with arguments) and so
 *     is a dotted vs bare name. Any registration this cannot name stops the
 *     run — a silent skip is the failure mode the gate exists for.
 *  2. **Duplicates.** Two registrations of one class cannot be reproduced
 *     by a split that runs each class once.
 *  3. **Substring collisions.** `APQ_TEST` is a SUBSTRING filter over the
 *     fully-qualified class name, so `unit.Foo` also selects `unit.FooBar`.
 *     In one process that is harmless; split across shards the class runs
 *     TWICE and the aggregate silently exceeds the monolith. O(n^2) over
 *     ~600 names is a few milliseconds.
 *  4. **Pinned classes.** Every name in `STICKY_CLASSES` must still be
 *     registered — a rename would otherwise un-pin a class in silence and
 *     bring the race back.
 *  5. **The split**, then parity on its result: every registered class
 *     placed exactly once, and the placed set equal to the registered set.
 */
@:nullSafety(Strict) final class ShardPlan {

	/** The test class that runs the formatter corpus and writes its sweep snapshot; the gate and the shard plan read its name here. */
	public static inline final CORPUS_CLASS: String = 'unit.grammar.haxe.HxFormatterCorpusTest';

	/**
	 * Classes that share MUTABLE STATE outside their own process, pinned to shard 0 as ONE group. One path
	 * is a fixed constant, not a per-test temp: `bin/.last-sweep.json` (the corpus delta baseline,
	 * rewritten by `HxFormatterCorpusTest` and read by `ApqDxTier5CliTest`). The other hazard this group
	 * once carried — a fixed `/tmp` probe path — is gone: `apq probe` stages to `<temp
	 * root>/anyparse-last-probe.<pid>.hx`, so nothing forces a class into this group for staging a probe,
	 * and the list below is derived against that narrower reason.
	 *
	 * The list is DERIVED, not remembered. `hxq lit '.last-sweep.json' test/`
	 * finds the baseline's users — the one shared constant left; re-derive
	 * when adding a test that touches it, since a writer left outside the
	 * group does not fail, it races a byte-for-byte read-back in a
	 * sub-millisecond window and surfaces later as an unreproducible flake.
	 * The recipe over-matches by name, not under: it also turns up
	 * `ApqReconCliTest` (writes the SAME basename inside its own per-test
	 * `mkTempDir`, never the shared relative path) and
	 * `CliHelpListingPinTest` (the path spelled out in `--help` prose) —
	 * both read the hit and stay out, since neither touches the real file.
	 * `hxq lit 'probe' test/ --kind Literal`, the recipe's retired second
	 * half, re-derives the old, too-wide group: probe staging is per
	 * process now and shares no path with anything.
	 *
	 * Everything else uses unique per-test temp directories and random
	 * compiler-server ports, so it parallelises freely.
	 */
	public static final STICKY_CLASSES: Array<String> = [CORPUS_CLASS, 'unit.cli.ApqDxTier5CliTest'];

	/** What a class not in `CLASS_WEIGHTS` costs — the tail is flat, so one number covers it. */
	private static inline final DEFAULT_WEIGHT: Int = 250;

	/** Longest source fragment quoted back for a registration that cannot be named. */
	private static inline final QUOTE_LIMIT: Int = 120;

	private static inline final MS_PER_SECOND: Int = 1000;

	/** Package a bare `addCase(new X())` registration belongs to. */
	private static final DEFAULT_PACKAGE: String = 'unit';

	/** The call this reads out of the runner. */
	private static final REGISTER_CALL: String = 'addCase';

	/** Every message this module produces carries the subcommand's own prefix. */
	private static final TAG: String = 'dev shard: ';

	/** Why a registration was refused — the two halves of one message shape. */
	private static final NAME_REASON: String = 'cannot derive an APQ_TEST filter from';

	private static final CONDITIONAL_REASON: String = 'registration inside a conditional-compilation region';

	/**
	 * In-suite self-times from a suite profile, in milliseconds, with the number of tests each class ran — the
	 * heaviest classes of a `dev shard --timings` profile; every other class is light. In-suite
	 * rather than isolated: an isolated run re-pays the resolution warm-up that the monolith pays once,
	 * which overstates every class touching the resolution library and produces a worse split. A run's own measurement
	 * (`--weights`, which `dev shard` refreshes after every green run) overrides a row here; the parts of a plan run on separate
	 * machines (`dev shard --part`) are dealt by this table alone, so it is taken from a run with an empty fixture cache, as
	 * theirs is.
	 *
	 * Stale weights cost BALANCE, never correctness — no gate reads them, so
	 * a class whose cost has drifted lands on a busier shard and nothing else.
	 * That property is why this table needs no maintenance schedule, and it is
	 * a property the TESTS have to preserve too: assert that the split is
	 * balanced, never that a particular class count vector comes out.
	 */
	private static final CLASS_WEIGHTS: Map<String, ClassWeight> = [
		'unit.query.MemberReachFactsTest' => { ms: 563468, tests: 279 },
		'unit.dev.MutationAutoTest' => { ms: 121092, tests: 14 },
		'unit.dev.LintWarnTest' => { ms: 87245, tests: 7 },
		'unit.dev.MutationAutoResumeTest' => { ms: 52734, tests: 4 },
		'unit.check.FactsFixGateE2ETest' => { ms: 48646, tests: 15 },
		'unit.proc.PendingRunsTest' => { ms: 44290, tests: 9 },
		'unit.dev.MutationReachTest' => { ms: 43849, tests: 11 },
		'unit.macro.SpaceFlagTest' => { ms: 41218, tests: 8 },
		'unit.dev.LandTest' => { ms: 38175, tests: 80 },
		'unit.TestDiscoveryMutantsTest' => { ms: 38171, tests: 2 },
		'unit.query.ApqAstIntegrationTest' => { ms: 32349, tests: 1 },
		'unit.macro.OptionsRecordTest' => { ms: 31018, tests: 7 },
		'unit.check.haxe.facts.TypedFactsProbeTest' => { ms: 28422, tests: 31 },
		'unit.TestDiscoveryNarrowTest' => { ms: 28374, tests: 2 },
		'unit.dev.SliceGateTest' => { ms: 28167, tests: 40 },
		'unit.check.haxe.expressions.PreferStaticExtensionFactsTest' => { ms: 25407, tests: 25 },
		'unit.check.haxe.oracle.OracleServerPortTest' => { ms: 24723, tests: 17 },
		'unit.macro.ElemChainFlagTest' => { ms: 23926, tests: 11 },
		'unit.TestDiscoveryAutoKillerTest' => { ms: 22418, tests: 1 },
		'unit.macro.SiblingScopeTest' => { ms: 21719, tests: 8 },
		'unit.dev.GateArmsTest' => { ms: 21193, tests: 45 },
		'unit.check.haxe.oracle.RiddenProbeTest' => { ms: 20616, tests: 6 },
		'unit.check.haxe.oracle.OracleGenerationTest' => { ms: 20424, tests: 46 },
		'unit.proc.ProcessSpawnTest' => { ms: 20317, tests: 20 },
		'unit.devkit.DevkitAmbientImportsTest' => { ms: 19814, tests: 1 },
		'unit.run.RunTest' => { ms: 19728, tests: 34 },
		'unit.devkit.CommandTest' => { ms: 19463, tests: 26 },
		'unit.check.haxe.oracle.OracleRunMemoTest' => { ms: 17171, tests: 25 },
		'unit.query.CompilerFactsPackedLineTest' => { ms: 17075, tests: 4 },
		'unit.check.common.unused.PrivateAccessFormParityTest' => { ms: 16785, tests: 9 },
		'unit.check.haxe.facts.FactsTypeOracleE2ETest' => { ms: 16497, tests: 3 },
		'unit.dev.ShardTest' => { ms: 15176, tests: 23 },
		'unit.MutationArmAddressTest' => { ms: 15000, tests: 4 },
		'unit.cli.ApqOracleServerLifetimeCliTest' => { ms: 14845, tests: 5 },
		'unit.check.CrossScopeSoundnessTest' => { ms: 14622, tests: 9 },
		'unit.check.haxe.oracle.ReachBuildsCacheTest' => { ms: 13056, tests: 10 },
		'unit.check.haxe.oracle.OracleConfigListE2ETest' => { ms: 12935, tests: 13 },
		'unit.grammar.JsonWriteMetaCompileTest' => { ms: 12735, tests: 3 },
		'unit.grammar.JsonKeyMetaCompileTest' => { ms: 12733, tests: 4 },
		'unit.check.haxe.oracle.GenerateStepsRunTest' => { ms: 12063, tests: 34 },
		'unit.dev.RedOnBaseRerunTest' => { ms: 11759, tests: 5 },
		'unit.check.RuleOptionKeysCensusTest' => { ms: 11678, tests: 4 },
		'unit.dev.MutationArmRenderBatchTest' => { ms: 11515, tests: 8 },
		'unit.devkit.LeaseWaitTest' => { ms: 11499, tests: 6 },
		'unit.dev.BaseBranchBudgetTest' => { ms: 11482, tests: 4 },
		'unit.dev.TolerantPathsHonestyTest' => { ms: 11116, tests: 3 },
		'unit.dev.TyperConformanceTest' => { ms: 10660, tests: 7 },
		'unit.cli.ChangedCommandPathsTest' => { ms: 10506, tests: 3 },
		'unit.check.haxe.facts.TypedFactsCacheTest' => { ms: 10451, tests: 8 },
		'unit.macro.FormatReaderDisplayTest' => { ms: 10446, tests: 4 },
		'unit.grammar.haxe.HxComprehensionAllmanFixedPointTest' => { ms: 9584, tests: 12 },
		'unit.check.haxe.members.UnusedEnumAbstractValueCheckTest' => { ms: 9310, tests: 7 },
		'unit.macro.TriviaTypeSynthTest' => { ms: 9130, tests: 3 },
		'unit.LexicalRegionAgreementTest' => { ms: 8177, tests: 12 },
		'unit.query.OwnerParaphraseTest' => { ms: 8025, tests: 1 },
		'unit.dev.MutantOperatorsTest' => { ms: 8006, tests: 22 },
		'unit.check.common.types.ExplicitTypeReturnOracleTest' => { ms: 7310, tests: 12 },
		'unit.dev.LandSweepTest' => { ms: 7240, tests: 20 },
		'unit.JvmStructureWidthTest' => { ms: 7166, tests: 2 },
		'unit.query.OwnerIndexTest' => { ms: 6995, tests: 10 }
	];

	/**
	 * Read the `addCase(new X())` registrations out of a runner source file and
	 * deal them onto `request.shards` shards.
	 *
	 * Extraction only — every gate and the split itself live in `planClasses`,
	 * which `dev shard` reaches directly with the generated registry's list.
	 */
	public static function plan(request: ShardPlanRequest): ShardPlanResult {
		if (request.shards < 1) return Refused('${TAG}--shards must be >= 1, got ${request.shards}');

		final imports: Array<String> = [];
		collectImports(request.tree, imports);
		final registered: Array<String> = [];
		final unnameable: Array<String> = [];
		collect(request, request.tree, false, imports, registered, unnameable);
		return if (unnameable.length > 0)
			Refused(
				unnameable.concat([
					'$TAG${request.runner} holds a registration this generator cannot name — fix the shape or teach the parser'
				])
					.join('\n')
			)
		else if (registered.length == 0)
			Refused(
				'${TAG}found no $REGISTER_CALL(new X()) registrations in ${request.runner} — since the registry became GENERATED '
				+ '(`testkit.TestDiscovery` walks the packages under `test/` at build time), a runner file no longer lists the '
				+ 'classes it runs, so reading one is vacuous rather than empty. Ask the RUN what it registers: '
				+ '`node bin/test.js --list-classes`, the list `dev shard` hands to `ShardPlan.planClasses`'
			)
		else
			planClasses(registered, request.shards, request.runner);
	}

	/**
	 * Deal an already-extracted class list onto `shards` shards, or refuse.
	 *
	 * Split out of `plan` because the list has two producers now. `plan` reads
	 * it out of a runner's `addCase(new X())` shapes; `dev shard` reads it
	 * from `node bin/test.js --list-classes`, which prints
	 * the GENERATED registry — the list the run will actually register rather
	 * than a re-derivation of it from source text. Every gate below is shared
	 * by both, which is the point: a producer cannot skip one by arriving
	 * through a different door. `source` names whatever produced the list and
	 * is what the refusals point at.
	 *
	 * The sticky group goes onto shard 0 as one block before the greedy pass
	 * starts filling it; every other class then goes to whichever shard is
	 * lightest so far. Greedy longest-processing-time-first is within 4/3 of
	 * optimal and needs no search — but only over pieces no heavier than a
	 * shard, so a class heavier than its share is dealt as slices first
	 * (`split`). `measured` (a run's own `--weights`) overrides `CLASS_WEIGHTS`
	 * row by row. A `partial` list is a chosen subset of the registry, so it
	 * need not hold the sticky classes.
	 */
	public static function planClasses(
		registered: Array<String>, shards: Int, source: String, ?measured: Map<String, ClassWeight>, partial: Bool = false
	): ShardPlanResult {
		if (shards < 1) return Refused('${TAG}--shards must be >= 1, got $shards');
		if (registered.length == 0) return Refused('$TAG$source names no test classes');
		// Bounded here rather than only by the empty-shard gate below: a wild
		// --shards reaches `deal`'s per-shard load array first, and a V8 fatal
		// allocation error is a poor answer to a typo.
		if (shards > registered.length)
			return Refused(
				'$TAG--shards $shards exceeds the ${registered.length} registered classes — every plan would leave an empty shard'
			);

		final sorted: Array<String> = registered.copy();
		sorted.sort(Compare.compareString);
		final unique: Array<String> = dedupe(sorted);
		if (unique.length != registered.length)
			return Refused(
				'$TAG$source registers the same class twice (${registered.length} registrations, ${unique.length}'
				+ ' distinct) — a sharded run cannot reproduce that'
			);

		final collisions: Array<String> = findCollisions(unique);
		if (collisions.length > 0)
			return Refused(
				'${TAG}APQ_TEST filter collision — these names cannot be split across shards without double-running:\n'
				+ collisions.join('\n')
			);

		if (!partial)
			for (sticky in STICKY_CLASSES)
				if (!unique.contains(sticky))
					return Refused('${TAG}pinned class $sticky is not registered in $source — renamed or removed? update the sticky list');

		final placements: Array<ShardPlacement> = deal(unique, shards, measured ?? []);
		final parity: Null<String> = checkParity(unique, placements, shards);
		return parity == null ? Planned(placements) : Refused(parity);
	}

	/** `<shard>\t<token>` per line, in placement order — the token a slice's `ShardFilter.render`. */
	public static function renderLines(placements: Array<ShardPlacement>): String {
		final buf: StringBuf = new StringBuf();
		for (p in placements) buf.add('${p.shard}\t${ShardFilter.render(p.cls, p.part, p.parts)}\n');
		return buf.toString();
	}

	/** One line per shard: the comma-joined `APQ_TEST` value that shard runs with. */
	public static function renderFilters(placements: Array<ShardPlacement>, shards: Int): String {
		final buf: StringBuf = new StringBuf();
		for (s in 0...shards) {
			final names: Array<String> = [ for (p in placements) if (p.shard == s) ShardFilter.render(p.cls, p.part, p.parts) ];
			buf.add('${names.join(',')}\n');
		}
		return buf.toString();
	}

	/**
	 * The weights a timing file holds: `<ms>\t<tests>\t<class>` rows, what a runner writes under `APQ_TEST_TIMING`. A class
	 * run as slices on several shards has a row per slice, summed here into the class's. A row of any other shape is
	 * skipped — a weight only balances the split, so a damaged file costs balance and never correctness.
	 */
	public static function parseWeights(text: String): Map<String, ClassWeight> {
		final out: Map<String, ClassWeight> = [];
		for (line in text.split('\n')) {
			final cells: Array<String> = line.split('\t');
			final ms: Int = cells.length == 3 ? (Std.parseInt(cells[0]) ?? -1) : -1;
			final tests: Int = cells.length == 3 ? (Std.parseInt(cells[1]) ?? -1) : -1;
			if (ms < 0 || tests < 0) continue;
			final cls: String = cells[2].trim();
			final before: ClassWeight = out[cls] ?? { ms: 0, tests: 0 };
			out[cls] = { ms: before.ms + ms, tests: before.tests + tests };
		}
		return out;
	}

	/** The seconds the classes of the timing rows `text` took together. */
	public static function secondsOf(text: String): Float {
		return parseWeights(text).fold((weight, sum: Float) -> sum + weight.ms, 0.0) / MS_PER_SECOND;
	}

	/**
	 * Collect one `addCase(new X())` per call, and one complaint per call
	 * whose shape cannot become an `APQ_TEST` filter.
	 *
	 * The callee must be a bare `IdentExpr`, which is what keeps the runner's
	 * own `runner.addCase(testCase)` — a `FieldAccess` callee inside the
	 * filtering wrapper — out of the list.
	 */
	private static function collect(
		request: ShardPlanRequest, node: QueryNode, conditional: Bool, imports: Array<String>, out: Array<String>, bad: Array<String>
	): Void {
		final kids: Array<QueryNode> = node.children;
		if (node.kind == 'Call' && kids.length > 0 && kids[0].kind == 'IdentExpr' && kids[0].name == REGISTER_CALL) {
			final name: Null<String> = conditional ? null : registrationName(kids, imports);
			if (name == null)
				bad.push('${TAG}${conditional ? CONDITIONAL_REASON : NAME_REASON}: ${locate(request, node)}');
			else
				out.push(name);
		}
		// A `Conditional` node holds EVERY branch's statements flattened as
		// siblings, with no marker for which one compiles. Planning them all
		// invents a filter matching nothing for the branches that are off, and
		// one class registered under two exclusive branches reads as a duplicate
		// — so the whole region is a refusal rather than a guess.
		final inside: Bool = conditional || node.kind == 'Conditional';
		for (c in kids) collect(request, c, inside, imports, out, bad);
	}

	/** Every module path the runner imports — how a bare registration is qualified. */
	private static function collectImports(node: QueryNode, out: Array<String>): Void {
		final path: Null<String> = node.name;
		if (node.kind == 'ImportDecl' && path != null) out.push(path);
		for (c in node.children) collectImports(c, out);
	}

	/**
	 * The `APQ_TEST` filter for one `addCase(...)` call's children, or null
	 * when the shape cannot produce one: anything but a single argument, an
	 * argument that is not `new`, a constructor call carrying arguments, or a
	 * type name that is not a plain (optionally dotted) identifier.
	 */
	private static function registrationName(kids: Array<QueryNode>, imports: Array<String>): Null<String> {
		if (kids.length != 2) return null;
		final arg: QueryNode = kids[1];
		if (arg.kind != 'NewExpr' || arg.children.length != 0) return null;
		final raw: Null<String> = arg.name;
		if (raw == null || !isDottedIdentifier(raw)) return null;
		if (raw.indexOf('.') >= 0) return raw;
		// `APQ_TEST` matches the FULLY-QUALIFIED name, so a bare registration has
		// to be qualified the way the runner itself resolves it — through its
		// imports. Guessing `unit.` unconditionally is what the shell did, and a
		// class imported from anywhere else then got a filter matching nothing:
		// a silent skip that class parity cannot see, because the bogus name IS
		// in the plan.
		final imported: Null<String> = imports.find(path -> path.endsWith('.$raw'));
		return imported ?? '$DEFAULT_PACKAGE.$raw';
	}

	/** `<runner>:<line>:<col>: <source>` for a registration a message has to quote. */
	private static function locate(request: ShardPlanRequest, node: QueryNode): String {
		final span: Null<Span> = node.span;
		if (span == null) return '${request.runner}: (no span) ${node.kind}';
		final pos: Position = span.lineCol(request.source);
		final end: Int = span.to < request.source.length ? span.to : request.source.length;
		final raw: String = request.source.substring(span.from, end).replace('\n', ' ').replace('\t', ' ');
		final text: String = raw.length > QUOTE_LIMIT ? '${raw.substr(0, QUOTE_LIMIT)}…' : raw;
		return '${request.runner}:${pos.line}:${pos.col}: $text';
	}

	/**
	 * Is `name` a plain identifier, or a dot-joined run of them?
	 *
	 * Also the reason no quote, `$`, backtick or newline can reach the shell's
	 * `APQ_TEST=` value — check that before relaxing the pattern.
	 *
	 * Built per call on purpose: `EReg` carries mutable match state, so a
	 * shared static instance would be exactly the global mutable state
	 * invariant 1 forbids.
	 */
	private static function isDottedIdentifier(name: String): Bool {
		return new EReg('^[A-Za-z_][A-Za-z0-9_]*(\\.[A-Za-z_][A-Za-z0-9_]*)*$', '').match(name);
	}

	/** Sorted input in, sorted input without adjacent repeats out. */
	private static function dedupe(sorted: Array<String>): Array<String> {
		final out: Array<String> = [];
		for (name in sorted) if (out.length == 0 || out[out.length - 1] != name) out.push(name);
		return out;
	}

	/** Every ordered pair where one filter string also selects another class. */
	private static function findCollisions(names: Array<String>): Array<String> {
		return [
			for (i in 0...names.length)
				for (j in 0...names.length)
					if (i != j && names[j].indexOf(names[i]) >= 0) '${names[i]} is a substring of ${names[j]}'
		];
	}

	/** Sticky group onto shard 0 as one block, then greedy longest-processing-time-first over the pieces `split` cuts. */
	private static function deal(names: Array<String>, shards: Int, measured: Map<String, ClassWeight>): Array<ShardPlacement> {
		final weights: Array<ClassWeight> = names.map(weightOf.bind(_, measured));
		var total: Int = 0;
		for (w in weights) total += w.ms;
		final share: Int = Math.ceil(total / shards);
		final entries: Array<ShardEntry> = [];
		for (i in 0...names.length) {
			final sticky: Bool = STICKY_CLASSES.contains(names[i]);
			final parts: Int = sticky ? 1 : split(weights[i], share, shards);
			for (part in 0...parts) entries.push({
				sticky: sticky,
				weight: Math.ceil(weights[i].ms / parts),
				cls: names[i],
				part: part,
				parts: parts
			});
		}
		entries.sort(compareEntries);

		final load: Array<Int> = [ for (_ in 0...shards) 0 ];
		final out: Array<ShardPlacement> = [];
		for (entry in entries) {
			var target: Int = 0;
			if (!entry.sticky) for (s in 1...shards) if (load[s] < load[target]) target = s;
			load[target] += entry.weight;
			out.push({
				shard: target,
				cls: entry.cls,
				part: entry.part,
				parts: entry.parts
			});
		}
		return out;
	}

	/** Sticky first at any weight, then heaviest first, then by name, then by slice. */
	private static function compareEntries(a: ShardEntry, b: ShardEntry): Int {
		final byName: Int = Compare.compareString(a.cls, b.cls);
		return if (a.sticky != b.sticky)
			a.sticky ? -1 : 1
		else if (a.weight != b.weight)
			a.weight > b.weight ? -1 : 1
		else if (byName != 0)
			byName
		else
			a.part - b.part;
	}

	/** The measured weight of `name` — this run's own, else the table's — or the flat-tail default. */
	private static function weightOf(name: String, measured: Map<String, ClassWeight>): ClassWeight {
		return measured[name] ?? CLASS_WEIGHTS[name] ?? { ms: DEFAULT_WEIGHT, tests: 0 };
	}

	/**
	 * How many slices a class weighing `w` is dealt as: enough that none outweighs `share`, a shard's part of the total, but
	 * at most one per shard and one per test. A class of unknown test count (`tests` 0) stays whole, since a slice must
	 * hold a test: a shard whose whole filter selects none makes the runner exit 1.
	 */
	private static function split(w: ClassWeight, share: Int, shards: Int): Int {
		if (w.tests < 2 || w.ms <= share) return 1;
		final wanted: Int = Math.ceil(w.ms / share);
		final bound: Int = shards < w.tests ? shards : w.tests;
		return wanted < bound ? wanted : bound;
	}

	/**
	 * The plan's own post-conditions. Returns the refusal text, or null when
	 * the plan is sound.
	 *
	 * Every class must be placed whole exactly once, or as `k` slices each
	 * placed exactly once (`#0/k` … `#k-1/k`, one `k` per class): a slice
	 * placed twice runs its tests twice, one missing runs them never. The
	 * coverage comparison is STRUCTURAL as `deal` is written today and stays
	 * as the contract any future scheduler still owes. The live ones are the
	 * gates `deal` can break on its own: a shard index out of range, a pinned
	 * class off shard 0, and a shard nothing was dealt to.
	 */
	private static function checkParity(expected: Array<String>, placements: Array<ShardPlacement>, shards: Int): Null<String> {
		return coverageFailure(expected, placements) ?? placementFailure(placements, shards);
	}

	/**
	 * The coverage half of `checkParity`: every class of `expected` placed whole exactly once, or as `k` slices each placed
	 * exactly once, and nothing else placed. The refusal text, or null.
	 */
	private static function coverageFailure(expected: Array<String>, placements: Array<ShardPlacement>): Null<String> {
		final slices: Map<String, Array<Int>> = [];
		final counts: Map<String, Int> = [];
		for (p in placements) {
			final seen: Array<Int> = slices[p.cls] ?? [];
			final dealt: Null<Int> = counts[p.cls];
			if (dealt != null && dealt != p.parts) return '${TAG}PARITY FAIL — ${p.cls} dealt as both $dealt and ${p.parts} slices';
			if (p.part < 0 || p.part >= p.parts || seen.contains(p.part))
				return '${TAG}PARITY FAIL — ${ShardFilter.render(p.cls, p.part, p.parts)} placed twice or out of range';
			seen.push(p.part);
			slices[p.cls] = seen;
			counts[p.cls] = p.parts;
		}
		final placed: Array<String> = [ for (cls => seen in slices) if (seen.length == (counts[cls] ?? 0)) cls ];
		placed.sort(Compare.compareString);
		if (placed.length != expected.length || placed.length != [ for (cls in slices.keys()) cls ].length)
			return '${TAG}PARITY FAIL — ${expected.length} registered classes, ${placed.length} placed whole or in every slice';
		for (i in 0...expected.length) if (placed[i] != expected[i])
			return '${TAG}PARITY FAIL — the shard plan does not cover the registered class list (${expected[i]} vs ${placed[i]})';
		return null;
	}

	/**
	 * The placement half of `checkParity`: every placement on a shard in range, a pinned class on shard 0, and no shard
	 * left empty. The refusal text, or null.
	 */
	private static function placementFailure(placements: Array<ShardPlacement>, shards: Int): Null<String> {
		for (p in placements) {
			if (p.shard < 0 || p.shard >= shards) return '${TAG}PARITY FAIL — ${p.cls} placed on shard ${p.shard} of $shards';
			if (p.shard != 0 && STICKY_CLASSES.contains(p.cls))
				return '${TAG}PARITY FAIL — pinned ${p.cls} landed on shard ${p.shard}, not 0';
		}
		for (s in 0...shards) {
			final count: Int = placements.count(p -> p.shard == s);
			// An empty APQ_TEST match makes the runner exit 1, so an empty
			// shard is a hard error rather than a wasted process.
			if (count == 0) return '${TAG}shard $s is empty — reduce --shards below $shards';
		}
		return null;
	}

}
