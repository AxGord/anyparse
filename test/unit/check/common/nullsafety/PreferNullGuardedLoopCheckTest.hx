package unit.check.common.nullsafety;

import anyparse.check.Check;
import anyparse.check.Linter;
import anyparse.check.Severity;
import anyparse.check.common.nullsafety.PreferNullCoalescing;
import anyparse.check.common.nullsafety.PreferNullGuardedLoop;
import haxe.PosInfos;
import unit.check.haxe.expressions.RefusingConstructsPlugin;

using StringTools;

/**
 * The `prefer-null-guarded-loop` check: `for (x in e ?? []) body` is flagged `Info` and rewritten to
 * `if (e != null) for (x in e) body`. A call-bearing or indexed `e`, a non-Array container, an `else` right after the
 * loop and a comment inside the iterable are reported with the reason and not rewritten; another fallback value is not flagged.
 * A loop nested in a comprehension is a site too, its test joined to the condition right above it; the first loop is none.
 */
class PreferNullGuardedLoopCheckTest extends Test {

	public function testFallbackLoopFlagged(): Void {
		final vs: Array<Violation> = violations(host('var a: Null<Array<Int>>;', 'for (x in a ?? []) trace(x);'));
		Assert.equals(1, vs.length);
		Assert.equals('prefer-null-guarded-loop', vs[0].rule);
		Assert.equals(Severity.Info, vs[0].severity);
		Assert.isTrue(vs[0].message.contains('can be a null guard'), vs[0].message);
	}

	@:pin('control')
	@:killer('M-GUARDED-LOOP-FIX')
	public function testFixWritesTheGuard(): Void {
		assertFixed('if (a != null) for (x in a) trace(x);', host('var a: Null<Array<Int>>;', 'for (x in a ?? []) trace(x);'));
	}

	public function testFixKeepsABlockBody(): Void {
		assertFixed('if (a != null) for (x in a) {', host('var a: Null<Array<Int>>;', 'for (x in a ?? []) {\n\t\t\ttrace(x);\n\t\t}'));
	}

	public function testFixNullableParam(): Void {
		assertFixed('if (a != null) for (x in a) trace(x);', host('', 'for (x in a ?? []) trace(x);', 'a: Null<Array<Int>>'));
	}

	@:killer('M-GUARDED-LOOP-PLAIN-FIELD')
	@:pin('control')
	public function testFixFieldChain(): Void {
		final src: String = 'class O {\n\tpublic var items: Null<Array<Int>>;\n}\n\nclass C {\n\tvar o: O;\n\n\tfunction f(): Void {\n'
			+ '\t\tfor (x in o.items ?? []) trace(x);\n\t}\n}';
		assertFixed('if (o.items != null) for (x in o.items) trace(x);', src);
	}

	public function testFixKeyValueLoop(): Void {
		assertFixed('if (a != null) for (i => x in a) trace(i);', host('var a: Null<Array<Int>>;', 'for (i => x in a ?? []) trace(i);'));
	}

	public function testFixNestedLoops(): Void {
		assertFixed(
			'if (a != null) for (x in a) if (b != null) for (y in b) trace(y);',
			host('var a: Null<Array<Int>>; var b: Null<Array<Int>>;', 'for (x in a ?? []) for (y in b ?? []) trace(y);')
		);
	}

	/** A type the typer cannot name is not a proof of another container: the oracle decides that rewrite. */
	public function testUnresolvedTypeRewritten(): Void {
		assertFixed('if (a != null) for (x in a) trace(x);', host('', 'for (x in a ?? []) trace(x);', 'a'));
	}

	/** The guard reads its value twice, the fallback once. */
	@:pin('control')
	@:killer('M-GUARDED-LOOP-TWICE')
	public function testCallReportedNotRewritten(): Void {
		assertRefused('evaluate the call', host('function g(): Null<Array<Int>> return null;', 'for (x in g() ?? []) trace(x);'));
	}

	@:pin('control')
	@:killer('M-GUARDED-LOOP-INDEX')
	public function testIndexReadReportedNotRewritten(): Void {
		assertRefused('index read', host('var m: Map<String, Array<Int>> = [];', "for (x in m['k'] ?? []) trace(x);"));
	}

	/** The fallback of a map is an empty map, not a skipped loop the rule may claim. */
	@:pin('control')
	@:killer('M-GUARDED-LOOP-CONTAINER')
	public function testNonArrayContainerReportedNotRewritten(): Void {
		assertRefused('not a container', host('var a: Null<Map<String, Int>>;', 'for (x in a ?? []) trace(x);'));
	}

	@:pin('control')
	@:killer('M-GUARDED-LOOP-ELSE')
	public function testLoopBeforeAnElseReportedNotRewritten(): Void {
		assertRefused('else', host('var a: Null<Array<Int>>;', 'if (c) for (x in a ?? []) trace(x); else trace(0);', 'c: Bool'));
		assertRefused('else', host('var a: Null<Array<Int>>;', 'if (c) while (c) for (x in a ?? []) trace(x); else trace(0);', 'c: Bool'));
	}

	public function testLoopInABracedBranchRewritten(): Void {
		assertFixed(
			'if (a != null) for (x in a) trace(x);',
			host('var a: Null<Array<Int>>;', 'if (c) {\n\t\t\tfor (x in a ?? []) trace(x);\n\t\t} else trace(0);', 'c: Bool')
		);
	}

	public function testLoopBetweenStatementsRewritten(): Void {
		assertFixed(
			'if (a != null) for (x in a) trace(x);',
			host('var a: Null<Array<Int>>;', 'trace(0);\n\t\tfor (x in a ?? []) trace(x);\n\t\ttrace(1);')
		);
	}

	/** The loop answers for its whole iterable: a fallback inside it is no finding of its own. */
	public function testFallbackInsideAMatchedIterableNotFlagged(): Void {
		assertRefused(
			'evaluate the call',
			lambdaHost(
				'for (x in pick((a ?? []).exists(v -> v > 1)) ?? []) trace(x);', 'function pick(b: Bool): Null<Array<Int>> return null;'
			)
		);
	}

	@:pin('control')
	@:killer('M-GUARDED-LOOP-COMMENT')
	public function testCommentInsideTheIterableReportedNotRewritten(): Void {
		assertRefused('comment', host('var a: Null<Array<Int>>;', 'for (x in a /* keep */ ?? []) trace(x);'));
	}

	@:pin('control')
	@:killer('M-GUARDED-LOOP-FALLBACK-KIND')
	public function testAnotherFallbackNotFlagged(): Void {
		Assert.equals(0, violations(host('var a: Null<Array<Int>>; var b: Array<Int> = [];', 'for (x in a ?? b) trace(x);')).length);
	}

	@:pin('control')
	@:killer('M-GUARDED-LOOP-FALLBACK-EMPTY')
	public function testNonEmptyFallbackLiteralNotFlagged(): Void {
		Assert.equals(0, violations(host('var a: Null<Array<Int>>;', 'for (x in a ?? [1]) trace(x);')).length);
	}

	/** The compiler takes no `if` as the first clause of a comprehension, one nested in another's element included. */
	@:pin('control')
	@:killer('M-GUARDED-LOOP-FIRST-CLAUSE')
	public function testFirstClauseOfAComprehensionNotFlagged(): Void {
		Assert.equals(0, violations(host('var a: Null<Array<Int>>;', 'final r: Array<Int> = [for (x in a ?? []) x];')).length);
		Assert.equals(0, violations(comprehension('[for (x in l.items ?? []) x]')).length);
	}

	@:pin('control')
	@:killer('M-GUARDED-LOOP-NESTED')
	public function testNestedComprehensionLoopRewritten(): Void {
		assertFixed('[for (l in ls) if (l.items != null) for (x in l.items) x]', comprehension('for (x in l.items ?? []) x'));
		assertFixed('[for (l in ls) if (l.items != null) for (x in l.items) x => 1]', comprehension('for (x in l.items ?? []) x => 1'));
		assertFixed(
			'[for (l in ls) for (i in 0...2) if (l.items != null) for (k => x in l.items) x]',
			comprehension('for (i in 0...2) for (k => x in l.items ?? []) x')
		);
	}

	@:pin('control')
	@:killer('M-GUARDED-LOOP-JOIN')
	public function testNestedLoopJoinsTheConditionRightAbove(): Void {
		assertFixed('[for (l in ls) if (c && l.items != null) for (x in l.items) x]', comprehension('if (c) for (x in l.items ?? []) x'));
		assertFixed(
			'[for (l in ls) if ((c || d) && l.items != null) for (x in l.items) x]', comprehension('if (c || d) for (x in l.items ?? []) x')
		);
		assertFixed(
			'[for (l in ls) if (c && l.items != null) /* why */ for (x in l.items) x]',
			comprehension('if (c) /* why */ for (x in l.items ?? []) x')
		);
		assertFixed(
			'[for (l in ls) if (c) if (d && l.items != null) for (x in l.items) x]',
			comprehension('if (c) if (d) for (x in l.items ?? []) x')
		);
	}

	/** A condition past another loop, or one the grammar does not join, stays as it is: the test gets a clause of its own. */
	@:pin('control')
	@:killer('M-GUARDED-LOOP-CONDITION-PAST-LOOP')
	@:killer('M-GUARDED-LOOP-OWN-CLAUSE')
	public function testNestedLoopOpensAClauseOfItsOwnWhereNothingJoins(): Void {
		assertFixed(
			'[for (l in ls) if (c) for (i in 0...2) if (l.items != null) for (x in l.items) x]',
			comprehension('if (c) for (i in 0...2) for (x in l.items ?? []) x')
		);
		final fixed: String = CheckFixture.fixedSource(
			new PreferNullGuardedLoop(), comprehension('if (c) for (x in l.items ?? []) x'),
			new RefusingConstructsPlugin(build -> RefusingConstructs.withoutCopyOf(build, 'c'))
		);
		Assert.isTrue(fixed.contains('[for (l in ls) if (c) if (l.items != null) for (x in l.items) x]'), fixed);
	}

	/** On the `else` side the condition above does not hold, so the test joins nothing. */
	@:pin('control')
	@:killer('M-GUARDED-LOOP-JOIN-ELSE')
	public function testNestedLoopOnTheElseSideJoinsNothing(): Void {
		assertFixed(
			'[for (l in ls) if (c) 0 else if (l.items != null) for (x in l.items) x]',
			comprehension('if (c) 0 else for (x in l.items ?? []) x')
		);
	}

	@:pin('control')
	@:killer('M-GUARDED-LOOP-NESTED-ELSE')
	public function testNestedLoopBeforeAnElseReportedNotRewritten(): Void {
		assertRefused('else', comprehension('if (c) for (x in l.items ?? []) x else 0'));
	}

	/** What refuses a statement loop refuses a nested one, with the same report. */
	@:pin('control')
	@:killer('M-GUARDED-LOOP-TWICE')
	@:killer('M-GUARDED-LOOP-INDEX')
	@:killer('M-GUARDED-LOOP-SAFE-NAV')
	@:killer('M-GUARDED-LOOP-GETTER')
	@:killer('M-GUARDED-LOOP-CONTAINER')
	@:killer('M-GUARDED-LOOP-COMMENT')
	public function testNestedLoopRefusedAsAStatementIs(): Void {
		assertRefused('evaluate the call', comprehension('for (x in g(l) ?? []) x'));
		assertRefused('index read', comprehension('for (x in m[l.name] ?? []) x'));
		assertRefused('safe-navigation', comprehension('for (x in l?.items ?? []) x'));
		assertRefused('getter', comprehension('for (x in l.computed ?? []) x'));
		assertRefused('not a container', comprehension('for (x in l.byName ?? []) x'));
		assertRefused('comment', comprehension('for (x in l.items /* keep */ ?? []) x'));
	}

	/** A comprehension's loops are clauses; a loop handed on as a value elsewhere is none. */
	public function testLoopOutsideTheClausesOfAComprehensionNotFlagged(): Void {
		Assert.equals(0, violations(comprehension('h(() -> for (x in l.items ?? []) trace(x))')).length);
	}

	/** Two nested fallbacks of one comprehension are rewritten in one pass, and the result is a fixed point. */
	public function testNestedLoopsOfOneComprehensionRewrittenInOnePass(): Void {
		final fixed: String = CheckFixture.fixedSource(
			new PreferNullGuardedLoop(), comprehension('for (x in l.items ?? []) if (c) for (y in l.others ?? []) x + y')
		);
		Assert.isTrue(
			fixed.contains('[for (l in ls) if (l.items != null) for (x in l.items) if (c && l.others != null) for (y in l.others) x + y]'),
			fixed
		);
		Assert.equals(0, violations(fixed).length);
	}

	/** A loop's edit takes in the condition it joins, so a call flagged in that condition is written in another pass. */
	@:pin('control')
	@:killer('M-GUARDED-LOOP-OVERLAP')
	public function testNestedLoopAndACallInItsConditionRewrittenOnePerPass(): Void {
		assertFixedInTwoPasses(
			'(l.others ?? []).exists(v -> v > 1)', 'if (l.others != null && l.others.exists(v -> v > 1)) for (x in l.items ?? []) x',
			'if (l.others != null && l.others.exists(v -> v > 1) && l.items != null) for (x in l.items) x'
		);
		assertFixedInTwoPasses(
			'c && (l.others ?? []).exists(v -> v > 1)',
			'if (c && (l.others ?? []).exists(v -> v > 1) && l.items != null) for (x in l.items) x',
			'if (c && (l.others != null && l.others.exists(v -> v > 1)) && l.items != null) for (x in l.items) x'
		);
	}

	/** A grammar that builds no construct, or opens no conditional where one is needed, gets the report and no edit. */
	public function testAGrammarWithoutConstructsWritesNothing(): Void {
		final rule: PreferNullGuardedLoop = new PreferNullGuardedLoop();
		final src: String = comprehension('for (x in l.items ?? []) x');
		final found: Array<Violation> = violations(src);
		Assert.equals(1, found.length);
		Assert.equals(0, CheckFixture.fixOf(rule, src, found, new RefusingConstructsPlugin(_ -> null)).length);
		final unopened: RefusingConstructsPlugin = new RefusingConstructsPlugin(build ->
			new RefusingConstructs(build, [], [], false, true)
		);
		Assert.equals(0, CheckFixture.fixOf(rule, src, found, unopened).length);
	}

	/** The guard form is the fixed point: neither this rule nor `prefer-null-coalescing` flags what the fix wrote. */
	public function testFixedFormIsStable(): Void {
		final fixed: String = CheckFixture.fixedSource(
			new PreferNullGuardedLoop(), host('var a: Null<Array<Int>>;', 'for (x in a ?? []) trace(x);')
		);
		Assert.equals(0, violations(fixed).length);
		Assert.equals(0, CheckFixture.violations(new PreferNullCoalescing(), fixed).length);
	}

	public function testRegisteredAndDefaultOff(): Void {
		final check: Null<Check> = Linter.byId('prefer-null-guarded-loop');
		Assert.notNull(check);
		Assert.isTrue(Std.isOfType(check, DefaultOff), 'prefer-null-guarded-loop is opt-in');
	}

	public function testSkipParseNoCrash(): Void {
		Assert.equals(0, violations('class Bad { function f() { ').length);
	}

	@:pin('control')
	@:killer('M-GUARDED-LOOP-SAFE-NAV')
	public function testSafeNavigationReadReportedNotRewritten(): Void {
		final src: String = 'class O {\n\tpublic var items: Null<Array<Int>>;\n}\n\nclass C {\n\tvar o: Null<O>;\n\n'
			+ '\tfunction f(): Void {\n\t\tfor (x in o?.items ?? []) trace(x);\n\t}\n}';
		assertRefused('safe-navigation', src);
	}

	/** A property read runs its getter: twice under the guard, once under the fallback. */
	@:pin('control')
	@:killer('M-GUARDED-LOOP-GETTER')
	public function testGetterBackedValueReportedNotRewritten(): Void {
		final path: String = 'class Q {\n\tpublic var items(get, never): Null<Array<Int>>;\n\n'
			+ '\tfunction get_items(): Null<Array<Int>> return null;\n}\n\nclass C {\n\tvar q: Q;\n\n'
			+ '\tfunction f(): Void {\n\t\tfor (x in q.items ?? []) trace(x);\n\t}\n}';
		assertRefused('getter', path);
		assertRefused(
			'getter',
			host(
				'var prop(get, never): Null<Array<Int>>;\n\n\tfunction get_prop(): Null<Array<Int>> return null;',
				'for (x in prop ?? []) trace(x);'
			)
		);
	}

	/** A step the index cannot resolve is not a proof of a plain read. */
	@:pin('control')
	@:killer('M-GUARDED-LOOP-GETTER')
	public function testUnresolvedStepReportedNotRewritten(): Void {
		assertRefused('getter', host('', 'for (x in u.items ?? []) trace(x);', 'u'));
	}

	@:pin('control')
	@:killer('M-GUARDED-CALL-FIX')
	public function testExistsCallRewritten(): Void {
		assertFixed('final r: Bool = a != null && a.exists(v -> v > 1);', lambdaHost('final r: Bool = (a ?? []).exists(v -> v > 1);'));
	}

	@:pin('control')
	@:killer('M-GUARDED-CALL-JUNCTION')
	public function testForeachCallRewritten(): Void {
		assertFixed('final r: Bool = a == null || a.foreach(v -> v > 1);', lambdaHost('final r: Bool = (a ?? []).foreach(v -> v > 1);'));
	}

	/** A count over an empty receiver is a number, not a truth value: the null test chooses it. */
	@:pin('control')
	@:killer('M-GUARDED-CALL-COUNT')
	public function testCountCallRewritten(): Void {
		assertFixed('final r: Int = a != null ? a.count(v -> v > 1) : 0;', lambdaHost('final r: Int = (a ?? []).count(v -> v > 1);'));
	}

	@:pin('control')
	@:killer('M-GUARDED-CALL-QUALIFIED')
	public function testQualifiedCallRewritten(): Void {
		assertFixed(
			'final r: Bool = a != null && Lambda.exists(a, v -> v > 1);', lambdaHost('final r: Bool = Lambda.exists(a ?? [], v -> v > 1);')
		);
	}

	/** The rewrite is one operand of its host: parenthesized where the host binds tighter, bare where it does not. */
	@:pin('control')
	@:killer('M-GUARDED-CALL-HOST-PARENS')
	public function testCallRewrittenInsideATighterHost(): Void {
		assertFixed('final r: Bool = !(a != null && a.exists(v -> v > 1));', lambdaHost('final r: Bool = !(a ?? []).exists(v -> v > 1);'));
		assertFixed(
			'final r: Int = 1 + (a != null ? a.count(v -> v > 1) : 0);', lambdaHost('final r: Int = 1 + (a ?? []).count(v -> v > 1);')
		);
		assertFixed(
			'final r: Bool = c || a != null && a.exists(v -> v > 1);', lambdaHost('final r: Bool = c || (a ?? []).exists(v -> v > 1);')
		);
	}

	/** A loop rewritten in the same pass, a statement or a nested one, leaves a call the parentheses its own host needs. */
	@:pin('control')
	@:killer('M-GUARDED-CALL-BESIDE-LOOP')
	public function testCallBesideARewrittenLoopKeepsItsParens(): Void {
		assertFixed(
			'for (x in a) trace(1 + (a != null ? a.count(v -> v > x) : 0));',
			lambdaHost('for (x in a ?? []) trace(1 + (a ?? []).count(v -> v > x));')
		);
		assertFixed(
			'if (l.items != null) for (x in l.items) 1 + (l.others != null ? l.others.count(v -> v > x) : 0)]',
			'using Lambda;\n\n' + comprehension('for (x in l.items ?? []) 1 + (l.others ?? []).count(v -> v > x)')
		);
		assertFixed(
			'if (c && l.items != null) for (x in l.items) 1 + (l.others != null ? l.others.count(v -> v > x) : 0)]',
			'using Lambda;\n\n' + comprehension('if (c) for (x in l.items ?? []) 1 + (l.others ?? []).count(v -> v > x)')
		);
	}

	/** A second lookup reads the map twice, and a null check narrows no index read: the motivating site stays, with the reason. */
	@:pin('control')
	@:killer('M-GUARDED-LOOP-INDEX')
	public function testIndexReadCallReportedNotRewritten(): Void {
		assertRefused(
			'index read',
			'using Lambda;\n\nclass C {\n\tvar statics: Map<String, Array<Int>> = [];\n\n\tfunction f(x: String): Void {\n'
			+ '\t\tfinal r: Bool = (statics[x] ?? []).foreach(v -> v > 1);\n\t}\n}'
		);
	}

	@:pin('control')
	@:killer('M-GUARDED-LOOP-TWICE')
	public function testCallReceiverReportedNotRewritten(): Void {
		assertRefused(
			'evaluate the call',
			lambdaHost('final r: Bool = (g() ?? []).exists(v -> v > 1);', 'function g(): Null<Array<Int>> return null;')
		);
	}

	@:pin('control')
	@:killer('M-GUARDED-CALL-METHOD')
	public function testAnotherMethodNotFlagged(): Void {
		Assert.equals(0, violations(lambdaHost('final r: Array<Int> = (a ?? []).map(v -> v);')).length);
		Assert.equals(0, violations(lambdaHost('final r: Array<Int> = Lambda.map(a ?? [], v -> v);')).length);
	}

	@:pin('control')
	@:killer('M-GUARDED-LOOP-FALLBACK-EMPTY')
	public function testCallOnAnotherFallbackNotFlagged(): Void {
		Assert.equals(0, violations(lambdaHost('final r: Bool = (a ?? [1]).exists(v -> v > 1);')).length);
	}

	/** Without the module's `using` the method is not proven to be the module's: nothing is claimed. */
	@:pin('control')
	@:killer('M-READING-EXTENSION-NEEDS-USING')
	public function testExtensionCallWithoutTheUsingNotFlagged(): Void {
		Assert.equals(0, violations(host('var a: Null<Array<Int>>;', 'final r: Bool = (a ?? []).exists(v -> v > 1);')).length);
	}

	/** The three call forms are fixed points: neither this rule nor `prefer-null-coalescing` flags what the fix wrote. */
	public function testFixedCallFormsAreStable(): Void {
		for (stmt in [
			'final r: Bool = (a ?? []).exists(v -> v > 1);',
			'final r: Bool = (a ?? []).foreach(v -> v > 1);',
			'final r: Int = (a ?? []).count(v -> v > 1);'
		]) {
			final fixed: String = CheckFixture.fixedSource(new PreferNullGuardedLoop(), lambdaHost(stmt));
			Assert.isFalse(fixed.contains('??'), fixed);
			Assert.equals(0, violations(fixed).length, fixed);
			Assert.equals(0, CheckFixture.violations(new PreferNullCoalescing(), fixed).length, fixed);
		}
	}

	/** Of two nested rewrites the inner one waits for the next pass; neither is lost or spliced into the other. */
	public function testNestedCallsRewrittenOnePerPass(): Void {
		final src: String = lambdaHost('final r: Bool = (a ?? []).exists(v -> (b ?? []).exists(w -> w > v));', 'var b: Null<Array<Int>>;');
		final once: String = CheckFixture.fixedSource(new PreferNullGuardedLoop(), src);
		Assert.isTrue(once.contains('a != null && a.exists(v -> (b ?? []).exists(w -> w > v))'), once);
		final twice: String = CheckFixture.fixedSource(new PreferNullGuardedLoop(), once);
		Assert.isTrue(twice.contains('a != null && a.exists(v -> b != null && b.exists(w -> w > v))'), twice);
	}

	private function host(members: String, stmt: String, ?param: String): String {
		return 'class C {\n\t$members\n\n\tfunction f(${param ?? ''}): Void {\n\t\t$stmt\n\t}\n}';
	}

	/** A class under `using Lambda` holding the nullable array `a`, `members` and a method running `stmt`. */
	private function lambdaHost(stmt: String, members: String = ''): String {
		return 'using Lambda;\n\n' + host('var a: Null<Array<Int>>; var c: Bool = false; $members', stmt);
	}

	/** A comprehension over `ls` whose clauses after the first loop, body included, are `clauses`; `l` is that loop's binder. */
	private function comprehension(clauses: String): String {
		return
			'class L {\n\tpublic final name: String;\n\tpublic final items: Null<Array<Int>>;\n\tpublic final others: Null<Array<Int>>;\n'
				+ '\tpublic final byName: Null<Map<String, Int>>;\n\tpublic var computed(get, never): Null<Array<Int>>;\n\n'
				+ '\tfunction get_computed(): Null<Array<Int>> return null;\n}\n\n'
				+ host('var m: Map<String, Array<Int>> = [];', 'final r = [for (l in ls) $clauses];', 'ls: Array<L>, c: Bool, d: Bool');
	}

	private function violations(src: String): Array<Violation> {
		return CheckFixture.violations(new PreferNullGuardedLoop(), src);
	}

	/** One finding, rewritten: the fixed source holds `expected`. */
	private function assertFixed(expected: String, src: String, ?pos: PosInfos): Void {
		final fixed: String = CheckFixture.fixedSource(new PreferNullGuardedLoop(), src);
		Assert.isTrue(fixed.contains(expected), fixed, pos);
	}

	/** One finding whose message gives `reason`, and no edit. */
	private function assertRefused(reason: String, src: String, ?pos: PosInfos): Void {
		final vs: Array<Violation> = violations(src);
		Assert.equals(1, vs.length, pos);
		if (vs.length == 1) Assert.isTrue(vs[0].message.contains(reason), vs[0].message, pos);
		Assert.equals(0, CheckFixture.edits(new PreferNullGuardedLoop(), src).length, pos);
	}

	/** The loop over `l.items` under `condition` takes one fix to `once` and a second to `twice`, which has no finding left. */
	private function assertFixedInTwoPasses(condition: String, once: String, twice: String, ?pos: PosInfos): Void {
		final first: String = CheckFixture.fixedSource(
			new PreferNullGuardedLoop(), 'using Lambda;\n\n' + comprehension('if ($condition) for (x in l.items ?? []) x')
		);
		Assert.isTrue(first.contains('[for (l in ls) $once]'), first, pos);
		final second: String = CheckFixture.fixedSource(new PreferNullGuardedLoop(), first);
		Assert.isTrue(second.contains('[for (l in ls) $twice]'), second, pos);
		Assert.equals(0, violations(second).length, second, pos);
	}

}
