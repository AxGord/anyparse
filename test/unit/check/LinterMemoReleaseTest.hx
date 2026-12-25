package unit.check;

import anyparse.check.Check;
import anyparse.check.LintConfig;
import anyparse.check.Linter;
import anyparse.check.RuleBase;
import anyparse.check.RuleCategory;
import anyparse.check.common.nullsafety.DeadNullGuard;
import anyparse.check.common.nullsafety.DeadSafeNav;
import anyparse.query.CachingGrammarPlugin;
import anyparse.query.GrammarPlugin;
import anyparse.query.QueryNode;
import anyparse.query.RefsCache;
import anyparse.query.RunLedger;
import anyparse.query.SymbolIndex;
import anyparse.query.cli.command.LintFixDriver;

/** A rule that reports nothing and says to `_ran` that its turn came: what a run holds between two rules. */
private final class TurnProbeRule extends RuleBase {

	private final _ran: () -> Void;

	public function new(ran: () -> Void) {
		super('turn-probe', 'tells the test when its turn comes', RuleCategory.Docs);
		_ran = ran;
	}

	public function run(files: Array<{ file: String, source: String }>, plugin: GrammarPlugin): Array<Violation> {
		_ran();
		return [];
	}

	public function fix(source: String, violations: Array<Violation>, plugin: GrammarPlugin, ?index: SymbolIndex): Array<FixEdit> {
		return [];
	}

}

/**
 * A run of the linter drops a run memo once the last of its checks that reads the memo has run, so the recordings of a whole
 * tree do not stay on the heap through the rules after it. Asked of the memo itself: it calls its builder only on a miss.
 */
@:nullSafety(Strict) final class LinterMemoReleaseTest extends Test {

	/** One dead guard, so a finding proves the check walked the recorded flow. */
	private static final SOURCE: String = '
		class C {
			function f(a: Foo) {
				if (a == null) return;
				if (a != null) a.go();
			}
		}
	';

	/** The recording is gone after the run, and a second run over the same trees records it again and answers the same. */
	@:pin('control')
	@:killer('M-NULLFLOW-MEMO-NOT-RELEASED')
	public function testARunDropsTheNullFlowRecordingAfterItsLastReader(): Void {
		final plugin: CachingGrammarPlugin = new CachingGrammarPlugin(new HaxeQueryPlugin());
		Assert.equals(1, Linter.run([{ file: 'C.hx', source: SOURCE }], plugin, [new DeadNullGuard()]).length);
		Assert.isFalse(holdsRecording(plugin), 'the recording outlived the last check that reads it');
		Assert.equals(1, Linter.run([{ file: 'C.hx', source: SOURCE }], plugin, [new DeadNullGuard()]).length);
	}

	/** Between two readers the recording stays, so the second replays it; after the second it is gone. */
	@:pin('control')
	@:killer('M-LINT-MEMO-RELEASED-BEFORE-LAST-READER')
	public function testTheRecordingStaysUntilTheLastReader(): Void {
		final plugin: CachingGrammarPlugin = new CachingGrammarPlugin(new HaxeQueryPlugin());
		final held: Array<Bool> = [];
		final probe: Check = new TurnProbeRule(() -> held.push(holdsRecording(plugin)));
		final files: Array<{ file: String, source: String }> = [{ file: 'C.hx', source: SOURCE }];
		Assert.equals(1, Linter.run(files, plugin, [new DeadNullGuard(), probe, new DeadSafeNav(), probe]).length);
		Assert.same([true, false], held);
	}

	/**
	 * A builtin rule leaves a recording behind exactly when it declares that it reads one: an undeclared reader would record a
	 * whole tree again after the release and hold it to the end of the run. A run that releases finds what one that keeps does.
	 */
	@:pin('control')
	@:killer('M-LINT-MEMO-READER-UNDECLARED')
	public function testEveryBuiltinThatRecordsDeclaresIt(): Void {
		final recording: Array<String> = [];
		final declaring: Array<String> = [];
		final files: Array<{ file: String, source: String }> = [{ file: 'C.hx', source: SOURCE }];
		for (check in Linter.builtins()) {
			final plugin: CachingGrammarPlugin = new CachingGrammarPlugin(new HaxeQueryPlugin());
			final found: Int = Linter.run(files, plugin, [check], null, false, null, null, true).length;
			if (holdsRecording(plugin)) recording.push(check.id());
			Assert.equals(found, Linter.run(files, plugin, [check]).length, check.id());
			if (check is RunMemoReader && (cast check: RunMemoReader).readsRunMemos().contains(NullFlowVisits)) declaring.push(check.id());
		}
		Assert.isTrue(recording.length > 1, 'the fixture must make several rules record, got $recording');
		Assert.same(recording, declaring);
	}

	/** A `--fix` pass keeps the recording of a rule it lints over its active files: the verifiers after it ask the rule again. */
	@:pin('control')
	@:killer('M-LINTFIX-ACTIVE-MEMO-RELEASED')
	public function testAFixPassKeepsTheRecordingOfAnActiveScopeRule(): Void {
		Assert.isTrue(heldAfterPass([new DeadNullGuard()], []));
	}

	/** Likewise of a rule it lints over every file of the run. */
	@:pin('control')
	@:killer('M-LINTFIX-FULL-MEMO-RELEASED')
	public function testAFixPassKeepsTheRecordingOfAFullScopeRule(): Void {
		Assert.isTrue(heldAfterPass([], [new DeadNullGuard()]));
	}

	/** `Linter.collect` keeps the recording unless told otherwise: the fix verifiers call it with no word on the memos. */
	@:pin('control')
	@:killer('M-LINT-COLLECT-RELEASES-BY-DEFAULT')
	public function testCollectKeepsTheRecordingUnlessToldOtherwise(): Void {
		final plugin: CachingGrammarPlugin = new CachingGrammarPlugin(new HaxeQueryPlugin());
		Assert.equals(1, Linter.collect([{ file: 'C.hx', source: SOURCE }], plugin, [new DeadNullGuard()]).length);
		Assert.isTrue(holdsRecording(plugin), 'collect released a memo its caller did not give up');
	}

	/** A plain run drops the reference index and the binding tables of a tree between two checks, whichever check asked for them. */
	@:pin('control')
	@:killer('M-REFS-INDEX-NOT-RELEASED', 'M-REFS-BINDINGS-NOT-RELEASED')
	public function testAPlainRunDropsTheReferenceIndexesAfterEachCheck(): Void {
		Assert.isFalse(holdsReferencesIntoTheNextCheck(false));
	}

	/** A run told to keep its memos keeps both: the passes of `--fix` ask the same checks of the same trees again. */
	@:pin('control')
	@:killer('M-LINT-KEEP-MEMOS-IGNORED')
	public function testARunThatKeepsItsMemosKeepsTheReferenceIndexes(): Void {
		Assert.isTrue(holdsReferencesIntoTheNextCheck(true));
	}

	/** Whether the recording is held after one `--fix` pass whose active-scope and full-scope rules are these. */
	private static function heldAfterPass(active: Array<Check>, full: Array<Check>): Bool {
		final plugin: CachingGrammarPlugin = new CachingGrammarPlugin(new HaxeQueryPlugin());
		final files: Array<{ file: String, source: String }> = [{ file: 'C.hx', source: SOURCE }];
		final pass: LintPassResult = LintFixDriver.applyLintPass(
			files, files, plugin, active, full, active.concat(full), _ -> LintConfig.parse('{}'), false, ['C.hx' => null],
			1, [], [], [], [], [], null, new RunLedger()
		);
		Assert.equals(0, pass.fixedDelta, 'the fixture is not in canonical form, so the pass writes nothing');
		return holdsRecording(plugin);
	}

	/** Whether the run's cache answers for the tree of `SOURCE` without recording it again. */
	private static function holdsRecording(plugin: CachingGrammarPlugin): Bool {
		final cache: Null<RefsCache> = plugin.refShape().refsCache;
		if (cache == null) return false;
		var recorded: Bool = false;
		cache.nullFlowVisits(plugin.parseFile(SOURCE), SOURCE, () -> {
			recorded = true;
			return [];
		});
		// a miss has just stored the empty answer above, which no walk made
		if (recorded) cache.release(NullFlowVisits);
		return !recorded;
	}

	/**
	 * Whether the second of two checks is still answered from what the first asked about the tree of `SOURCE`. The tree is emptied
	 * between the two questions, so an answer built again finds nothing.
	 */
	private static function holdsReferencesIntoTheNextCheck(keepMemos: Bool): Bool {
		final plugin: CachingGrammarPlugin = new CachingGrammarPlugin(new HaxeQueryPlugin());
		final shape: RefShape = plugin.refShape();
		final cache: RefsCache = shape.refsCache ?? new RefsCache();
		final tree: QueryNode = plugin.parseFile(SOURCE);
		final at: Int = SOURCE.indexOf('a: Foo');
		var asked: Bool = false;
		var tableHeld: Bool = false;
		var indexHeld: Bool = false;
		final first: Check = new TurnProbeRule(() -> asked = cache.bindingAt('a', at, tree, shape) == at);
		final second: Check = new TurnProbeRule(() -> {
			tree.children.resize(0);
			tableHeld = cache.bindingAt('a', at, tree, shape) != null;
			indexHeld = cache.find('a', tree, shape).length > 0;
		});
		final files: Array<{ file: String, source: String }> = [{ file: 'C.hx', source: SOURCE }];
		Assert.same([], Linter.run(files, plugin, [first, second], null, false, null, null, keepMemos));
		Assert.isTrue(asked, 'the first check must find the binding the second asks about');
		Assert.equals(indexHeld, tableHeld, 'the two memos are dropped or kept together');
		return tableHeld;
	}

}
