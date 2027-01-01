package unit.check.common.types;

import anyparse.check.Check.DefaultOff;
import anyparse.check.Severity;
import anyparse.check.common.types.PreferTypedThrow;
import anyparse.query.CachingGrammarPlugin;
import anyparse.query.StdResolver;
import haxe.io.Path;

using StringTools;

/**
 * The `prefer-typed-throw` check: `throw '<string>'` is flagged `Info` and — when the
 * catch-clause gate passes — boxed into `throw new Exception('<string>')` with the exception
 * reference spelled by `TypeRefPrinter`. Covers fix mode, the degraded report-only mode a
 * `String` / `Dynamic` / `Any` catch anywhere in scope forces, the short-name collision
 * fallback to the qualified path, the import insertion position, and the std-exclusion of
 * the catch-clause gate (a std-only catch does not degrade, a project one still does).
 */
class PreferTypedThrowCheckTest extends Test {

	// --- helpers -------------------------------------------------------------------

	/** The thrower every scoped test reports on. */
	private static final THROWER: String = 'class C {\n\n\tpublic function f():Void {\n\t\tthrow \'boom\';\n\t}\n\n}\n';

	/** A source carrying one blocking `catch (e:String)` clause — the gate's trigger shape. */
	private static final STRING_CATCH: String = 'class H {\n\n\tpublic function g():Void {\n\t\ttry h() catch (e:String) {}\n\t}\n\n}\n';

	/** A source the grammar cannot read, carrying NO catch clause. */
	private static final UNREADABLE: String = 'class B {\n\tfunction q(: {{{\n}\n';

	/** The same unreadable source, differing in ONE thing: it carries the blocking clause. */
	private static final UNREADABLE_CATCH: String = 'class B {\n\tfunction q(: {{{\n\ttry h() catch (e:String) {}\n}\n';

	// --- what is flagged ---

	public function testStringThrowFlagged(): Void {
		final vs: Array<Violation> = violations('class C {\n\n\tpublic function f():Void {\n\t\tthrow \'boom\';\n\t}\n\n}\n');
		Assert.equals(1, vs.length);
		Assert.equals('prefer-typed-throw', vs[0].rule);
		Assert.equals(Severity.Info, vs[0].severity);
	}

	public function testSpanIsTheLiteral(): Void {
		final src: String = 'class C {\n\n\tpublic function f():Void {\n\t\tthrow \'boom\';\n\t}\n\n}\n';
		final vs: Array<Violation> = violations(src);
		Assert.equals(1, vs.length);
		Assert.equals('\'boom\'', src.substring(vs[0].span.from, vs[0].span.to));
	}

	public function testInterpolatedStringThrowFlagged(): Void {
		// Double-quoted fixture source: the `$id` inside it is fixture text, not interpolation.
		Assert.equals(1, violations("class C {\n\n\tpublic function f():Void {\n\t\tthrow 'bad $id';\n\t}\n\n}\n").length);
	}

	public function testDoubleQuotedStringThrowFlagged(): Void {
		Assert.equals(1, violations('class C {\n\n\tpublic function f():Void {\n\t\tthrow "boom";\n\t}\n\n}\n').length);
	}

	public function testParenthesisedLiteralFlagged(): Void {
		Assert.equals(1, violations('class C {\n\n\tpublic function f():Void {\n\t\tthrow (\'boom\');\n\t}\n\n}\n').length);
	}

	public function testConstructedThrowNotFlagged(): Void {
		Assert.equals(0, violations('class C {\n\n\tpublic function f():Void {\n\t\tthrow new E(\'boom\');\n\t}\n\n}\n').length);
	}

	public function testExpressionThrowNotFlagged(): Void {
		Assert.equals(0, violations('class C {\n\n\tpublic function f():Void {\n\t\tthrow err;\n\t}\n\n}\n').length);
	}

	// --- fix mode ---

	public function testFixBoxesAndAddsImport(): Void {
		final out: String = applyFix('class C {\n\n\tpublic function f():Void {\n\t\tthrow \'boom\';\n\t}\n\n}\n');
		Assert.isTrue(out.indexOf('throw new Exception(\'boom\');') != -1, 'literal boxed, got: $out');
		Assert.isTrue(out.indexOf('import haxe.Exception;') != -1, 'import added, got: $out');
	}

	public function testFixKeepsInterpolatedLiteralVerbatim(): Void {
		final out: String = applyFix("class C {\n\n\tpublic function f():Void {\n\t\tthrow 'bad $id';\n\t}\n\n}\n");
		Assert.isTrue(out.indexOf("throw new Exception('bad $id');") != -1, 'interpolation carried through, got: $out');
	}

	public function testFixUsesExistingImportWithoutAddingASecond(): Void {
		final src: String = 'import haxe.Exception;\n\nclass C {\n\n\tpublic function f():Void {\n\t\tthrow \'boom\';\n\t}\n\n}\n';
		final out: String = applyFix(src);
		Assert.isTrue(out.indexOf('throw new Exception(\'boom\');') != -1, 'literal boxed, got: $out');
		Assert.equals(1, occurrences(out, 'import haxe.Exception;'));
	}

	// --- degraded report-only mode ---

	public function testStringCatchInScopeDegradesToReportOnly(): Void {
		final thrower: String = 'class C {\n\n\tpublic function f():Void {\n\t\tthrow \'boom\';\n\t}\n\n}\n';
		final handler: String = 'class D {\n\n\tpublic function g():Void {\n\t\ttry h() catch (e:String) {}\n\t}\n\n}\n';
		final check: PreferTypedThrow = new PreferTypedThrow();
		final files: Array<{ file: String, source: String }> = [{ file: 'C.hx', source: thrower }, { file: 'D.hx', source: handler }];
		final vs: Array<Violation> = CheckFixture.violationsIn(check, files);
		Assert.equals(1, vs.length);
		Assert.isTrue(vs[0].message.indexOf('report-only') != -1, 'degraded message, got: ${vs[0].message}');
		Assert.equals(0, CheckFixture.fixIn(check, files, vs).length, 'a degraded finding yields no edit');
	}

	public function testDynamicCatchInScopeDegradesToReportOnly(): Void {
		final thrower: String = 'class C {\n\n\tpublic function f():Void {\n\t\tthrow \'boom\';\n\t}\n\n}\n';
		final handler: String = 'class D {\n\n\tpublic function g():Void {\n\t\ttry h() catch (e : Dynamic) {}\n\t}\n\n}\n';
		final check: PreferTypedThrow = new PreferTypedThrow();
		final vs: Array<Violation> = CheckFixture.violationsIn(
			check, [{ file: 'C.hx', source: thrower }, { file: 'D.hx', source: handler }]
		);
		Assert.equals(1, vs.length);
		Assert.isTrue(vs[0].message.indexOf('report-only') != -1, 'degraded message, got: ${vs[0].message}');
	}

	public function testValueExceptionCatchInScopeDegradesToReportOnly(): Void {
		// `haxe.ValueException` is the wrapper the RUNTIME builds for a raw throw — it matches
		// `throw 'boom'` and does NOT match `throw new Exception('boom')`, exactly like a String
		// catch. Verified against the compiler before the name joined the gate.
		final thrower: String = 'class C {\n\n\tpublic function f():Void {\n\t\tthrow \'boom\';\n\t}\n\n}\n';
		final handler: String = 'class D {\n\n\tpublic function g():Void {\n\t\ttry h() catch (e:haxe.ValueException) {}\n\t}\n\n}\n';
		final check: PreferTypedThrow = new PreferTypedThrow();
		final files: Array<{ file: String, source: String }> = [{ file: 'C.hx', source: thrower }, { file: 'D.hx', source: handler }];
		final vs: Array<Violation> = CheckFixture.violationsIn(check, files);
		Assert.equals(1, vs.length);
		Assert.isTrue(vs[0].message.indexOf('report-only') != -1, 'degraded message, got: ${vs[0].message}');
		Assert.equals(0, CheckFixture.fixIn(check, files, vs).length);
	}

	public function testLineBrokenCatchParameterDegrades(): Void {
		final thrower: String = 'class C {\n\n\tpublic function f():Void {\n\t\tthrow \'boom\';\n\t}\n\n}\n';
		final handler: String = 'class D {\n\n\tpublic function g():Void {\n\t\ttry h() catch (\n\t\t\te:String\n\t\t) {}\n\t}\n\n}\n';
		final check: PreferTypedThrow = new PreferTypedThrow();
		final vs: Array<Violation> = CheckFixture.violationsIn(
			check, [{ file: 'C.hx', source: thrower }, { file: 'D.hx', source: handler }]
		);
		Assert.isTrue(vs[0].message.indexOf('report-only') != -1, 'degraded message, got: ${vs[0].message}');
	}

	/** A handler a macro builds with a reified binder catches the raw throw like any other, so the gate stays closed on it. */
	@:pin('control')
	@:killer('M-CATCH-BINDER-NOT-REIFIED')
	public function testACatchWithAReifiedBinderDegrades(): Void {
		final message: String = messageBeside(
			"class M {\n\n\tmacro static function g(name:String, b:Expr):Expr {\n\t\treturn macro try $b catch ($name:String) {};\n"
			+ '\t}\n\n}\n'
		);
		Assert.isTrue(message.indexOf('report-only') != -1, 'degraded message, got: $message');
	}

	/** A type path with layout at its dot names the same type, so the gate stays closed on it. */
	@:pin('control')
	@:killer('M-CATCH-HEAD-PATH-LAYOUT-KEPT')
	public function testACatchWithLayoutInItsTypePathDegrades(): Void {
		final message: String = messageBeside(
			'class D {\n\n\tfunction g():Void {\n\t\ttry h() catch (e : haxe . ValueException) {}\n\t}\n\n}\n'
		);
		Assert.isTrue(message.indexOf('report-only') != -1, 'degraded message, got: $message');
	}

	public function testThrowInExpressionPositionFlaggedAndFixed(): Void {
		// `ThrowExpr` is a distinct grammar kind from `ThrowStmt` — both must be reached.
		final src: String = 'class C {\n\n\tpublic function f(c:Bool):Int {\n\t\treturn c ? 1 : throw \'nope\';\n\t}\n\n}\n';
		Assert.equals(1, violations(src).length);
		Assert.isTrue(applyFix(src).indexOf('throw new Exception(\'nope\')') != -1);
	}

	public function testTwoThrowsShareOneImport(): Void {
		final src: String = 'class C {\n\n\tpublic function f():Void {\n\t\tthrow \'a\';\n\t}\n\n\tpublic function g():Void {\n'
			+ '\t\tthrow \'b\';\n\t}\n\n}\n';
		final out: String = applyFix(src);
		Assert.isTrue(out.indexOf('throw new Exception(\'a\');') != -1, 'first boxed, got: $out');
		Assert.isTrue(out.indexOf('throw new Exception(\'b\');') != -1, 'second boxed, got: $out');
		Assert.equals(1, occurrences(out, 'import haxe.Exception;'));
	}

	public function testSameFileCatchAllDegrades(): Void {
		final src: String = 'class C {\n\n\tpublic function f():Void {\n\t\ttry g() catch (e:Any) {}\n\t\tthrow \'boom\';\n\t}\n\n}\n';
		final check: PreferTypedThrow = new PreferTypedThrow();
		final vs: Array<Violation> = CheckFixture.violations(check, src);
		Assert.equals(1, vs.length);
		Assert.equals(0, CheckFixture.fixOf(check, src, vs).length);
	}

	public function testTypedCatchDoesNotDegrade(): Void {
		final thrower: String = 'class C {\n\n\tpublic function f():Void {\n\t\tthrow \'boom\';\n\t}\n\n}\n';
		final handler: String = 'class D {\n\n\tpublic function g():Void {\n\t\ttry h() catch (e:Exception) {}\n\t}\n\n}\n';
		final check: PreferTypedThrow = new PreferTypedThrow();
		final files: Array<{ file: String, source: String }> = [{ file: 'C.hx', source: thrower }, { file: 'D.hx', source: handler }];
		final vs: Array<Violation> = CheckFixture.violationsIn(check, files);
		Assert.equals(1, vs.length);
		Assert.isTrue(vs[0].message.indexOf('report-only') == -1, 'not degraded, got: ${vs[0].message}');
		Assert.isTrue(CheckFixture.fixIn(check, files, vs).length > 0, 'a non-degraded finding yields edits');
	}

	public function testUntypedCatchDoesNotDegrade(): Void {
		final thrower: String = 'class C {\n\n\tpublic function f():Void {\n\t\tthrow \'boom\';\n\t}\n\n}\n';
		final handler: String = 'class D {\n\n\tpublic function g():Void {\n\t\ttry h() catch (e) {}\n\t}\n\n}\n';
		final check: PreferTypedThrow = new PreferTypedThrow();
		final vs: Array<Violation> = CheckFixture.violationsIn(
			check, [{ file: 'C.hx', source: thrower }, { file: 'D.hx', source: handler }]
		);
		Assert.isTrue(vs[0].message.indexOf('report-only') == -1, 'not degraded, got: ${vs[0].message}');
	}

	// --- std exclusion ---

	/**
	 * A `String` catch that lives ONLY in the auto-discovered std does NOT degrade the rule.
	 * The clause guards std-internal throws, which boxing a project throw cannot reach — and
	 * before the exclusion the std's own ~31 such clauses made the fix arm unreachable on every
	 * Haxe-equipped machine.
	 */
	public function testStdOnlyCatchDoesNotDegrade(): Void {
		final std: Null<String> = StdResolver.stdDir();
		if (std == null) {
			Assert.pass('no installed Haxe std on this machine');
			return;
		}
		final report: Array<{ file: String, source: String }> = [{ file: 'C.hx', source: THROWER }];
		final scoped: CachingGrammarPlugin = scopedPlugin(report, [{
			file: Path.join([std, 'haxe', 'ds', 'BalancedTree.hx']),
			source: STRING_CATCH
		}]);
		final check: PreferTypedThrow = new PreferTypedThrow();
		final vs: Array<Violation> = CheckFixture.violationsIn(check, report, scoped);
		Assert.equals(1, vs.length);
		Assert.isTrue(vs[0].message.indexOf('report-only') == -1, 'a std-only catch does not degrade, got: ${vs[0].message}');
		Assert.isTrue(CheckFixture.fixIn(check, report, vs, scoped).length > 0, 'the fix arm is open');
	}

	/** A `String` catch in a PROJECT library root — not std — still degrades the whole rule. */
	public function testProjectLibraryCatchDegrades(): Void {
		final report: Array<{ file: String, source: String }> = [{ file: 'C.hx', source: THROWER }];
		final scoped: CachingGrammarPlugin = scopedPlugin(report, [{ file: 'vendor/crashreport/CrashReport.hx', source: STRING_CATCH }]);
		final check: PreferTypedThrow = new PreferTypedThrow();
		final vs: Array<Violation> = CheckFixture.violationsIn(check, report, scoped);
		Assert.equals(1, vs.length);
		Assert.isTrue(vs[0].message.indexOf('report-only') != -1, 'a project catch degrades, got: ${vs[0].message}');
		Assert.equals(0, CheckFixture.fixIn(check, report, vs, scoped).length, 'a degraded finding yields no edit');
	}

	/**
	 * An UNREADABLE library file degrades nothing on its own. The clause gate is a text scan and
	 * the index retains a skipped file's bytes, so parse status withholds nothing from it — asked
	 * as `skippedFiles().length > 0` one unparseable file anywhere put the whole rule on
	 * report-only, whatever it contained.
	 */
	public function testUnreadableLibraryFileWithoutAClauseDoesNotDegrade(): Void {
		final message: String = unreadableLibraryOutcome(UNREADABLE);
		Assert.isTrue(message.indexOf('report-only') == -1, 'no clause in the unreadable file, got: $message');
	}

	/** The twin of the test above, differing ONLY in the clause inside the unreadable file: it degrades. */
	public function testUnreadableLibraryFileCarryingAClauseDegrades(): Void {
		final message: String = unreadableLibraryOutcome(UNREADABLE_CATCH);
		Assert.isTrue(message.indexOf('report-only') != -1, 'the clause is read out of the unreadable file, got: $message');
	}

	/** Excluding std must not MASK a project clause sitting in the same scope alongside it. */
	public function testStdExclusionDoesNotMaskAProjectCatch(): Void {
		final std: Null<String> = StdResolver.stdDir();
		if (std == null) {
			Assert.pass('no installed Haxe std on this machine');
			return;
		}
		final report: Array<{ file: String, source: String }> = [{ file: 'C.hx', source: THROWER }];
		final scoped: CachingGrammarPlugin = scopedPlugin(report, [
			{ file: Path.join([std, 'haxe', 'ds', 'BalancedTree.hx']), source: STRING_CATCH },
			{ file: 'vendor/crashreport/CrashReport.hx', source: STRING_CATCH }
		]);
		final vs: Array<Violation> = CheckFixture.violationsIn(new PreferTypedThrow(), report, scoped);
		Assert.isTrue(vs[0].message.indexOf('report-only') != -1, 'the project clause still degrades, got: ${vs[0].message}');
	}

	/**
	 * With the std channel DECLINED (`APQ_NO_STD`) there is no root to attribute a file to, so
	 * the exclusion excludes NOTHING and a std-path source degrades exactly as any other would.
	 * Uses the `resetCache` seam on BOTH sides, since `stdDir` memoises per process.
	 */
	public function testDeclinedStdExcludesNothing(): Void {
		#if (sys || nodejs)
		final live: Null<String> = StdResolver.stdDir();
		if (live == null) {
			Assert.pass('no installed Haxe std on this machine');
			return;
		}
		final report: Array<{ file: String, source: String }> = [{ file: 'C.hx', source: THROWER }];
		final scoped: CachingGrammarPlugin = scopedPlugin(report, [{
			file: haxe.io.Path.join([live, 'haxe', 'ds', 'BalancedTree.hx']),
			source: STRING_CATCH
		}]);
		StdResolver.resetCache();
		Sys.putEnv('APQ_NO_STD', '1');
		final vs: Array<Violation> = CheckFixture.violationsIn(new PreferTypedThrow(), report, scoped);
		Sys.putEnv('APQ_NO_STD', '');
		StdResolver.resetCache();
		Assert.equals(live, StdResolver.stdDir(), 'the memo is re-primed for the rest of the suite');
		Assert.isTrue(vs[0].message.indexOf('report-only') != -1, 'a declined std excludes nothing, got: ${vs[0].message}');
		#else
		Assert.pass('non-sys target');
		#end
	}

	// --- collision mode ---

	public function testCollidingExceptionNameUsesQualifiedPath(): Void {
		final src: String =
			'package pkg;\n\nimport pkg.err.Exception;\n\nclass C {\n\n\tpublic function f():Void {\n\t\tthrow \'boom\';\n\t}\n\n}\n';
		final out: String = applyFix(src);
		Assert.isTrue(out.indexOf('throw new haxe.Exception(\'boom\');') != -1, 'qualified on collision, got: $out');
		Assert.equals(0, occurrences(out, 'import haxe.Exception;'));
	}

	public function testLocalExceptionTypeUsesQualifiedPath(): Void {
		final src: String =
			'package pkg;\n\nclass Exception {}\n\nclass C {\n\n\tpublic function f():Void {\n\t\tthrow \'boom\';\n\t}\n\n}\n';
		final out: String = applyFix(src);
		Assert.isTrue(out.indexOf('throw new haxe.Exception(\'boom\');') != -1, 'qualified on a module-local type, got: $out');
	}

	public function testConditionalRegionQualifiedWithNoImport(): Void {
		final src: String = 'class C {\n\n\tpublic function f():Void {\n\t\t#if debug\n\t\tthrow \'boom\';\n\t\t#end\n\t}\n\n}\n';
		final out: String = applyFix(src);
		Assert.isTrue(out.indexOf('throw new haxe.Exception(\'boom\');') != -1, 'qualified inside #if, got: $out');
		Assert.equals(0, occurrences(out, 'import haxe.Exception;'));
	}

	// --- import insertion position ---

	public function testImportKeepsASortedImportBlockSorted(): Void {
		final src: String =
			'package pkg;\n\nimport a.Alpha;\nimport z.Zeta;\n\nclass C {\n\n\tpublic function f():Void {\n\t\tthrow \'boom\';\n\t}\n\n}\n';
		final out: String = applyFix(src);
		Assert.isTrue(
			out.indexOf('import a.Alpha;\nimport haxe.Exception;\nimport z.Zeta;') != -1, 'import lands in sorted position, got: $out'
		);
	}

	public function testImportAppendsAfterAnUnsortedBlock(): Void {
		final src: String =
			'package pkg;\n\nimport z.Zeta;\nimport a.Alpha;\n\nclass C {\n\n\tpublic function f():Void {\n\t\tthrow \'boom\';\n\t}\n\n}\n';
		final out: String = applyFix(src);
		Assert.isTrue(out.indexOf('import a.Alpha;\nimport haxe.Exception;') != -1, 'import appended after the block, got: $out');
	}

	// --- registration ---

	public function testRegisteredInBuiltins(): Void {
		CheckFixture.assertRegistered('prefer-typed-throw');
	}

	public function testIsDefaultOff(): Void {
		Assert.isTrue(new PreferTypedThrow() is DefaultOff);
	}

	public function testSkipParseNoCrash(): Void {
		Assert.equals(0, violations('class Bad { function f() { throw').length);
	}

	/**
	 * The degraded verdict has to reach `--fix`, which prints no findings at all — which is exactly
	 * how a tree's worth of degraded findings came to be read as "this rule has no autofix" and a queue
	 * item was written on it. `declineReason` is that verdict in the slot the fix ledger reads, and
	 * asserting it is a SUBSTRING of the message pins the two spellings to one text.
	 */
	public function testDegradedFindingCarriesTheDeclineReasonTheFixLedgerReads(): Void {
		final check: PreferTypedThrow = new PreferTypedThrow();
		final vs: Array<Violation> = CheckFixture.violationsIn(
			check, [{ file: 'C.hx', source: THROWER }, { file: 'H.hx', source: STRING_CATCH }]
		);
		Assert.equals(1, vs.length);
		final reason: Null<String> = vs[0].declineReason;
		Assert.notNull(reason, 'a degraded finding must say WHY no edit is available');
		Assert.isTrue(reason.indexOf('catch clause') != -1, 'the reason names the gate that closed, got: $reason');
		Assert.isTrue(vs[0].message.indexOf(reason) != -1, 'report message and decline reason are ONE constant, got: ${vs[0].message}');
	}

	/** A finding the gate left FIXABLE declines nothing, so it carries no reason — the field is not a description slot. */
	public function testFixableFindingCarriesNoDeclineReason(): Void {
		final vs: Array<Violation> = violations(THROWER);
		Assert.equals(1, vs.length);
		Assert.isTrue(vs[0].declineReason == null, 'nothing declined this finding, got: ${vs[0].declineReason}');
	}

	/** A `catch (e:String)` written only in a comment or a string is no handler, so the gate does not degrade. */
	@:pin('guard')
	public function testCatchClauseInACommentOrStringDoesNotDegrade(): Void {
		final handler: String = 'class D {\n\n\t// try h() catch (e:String) {}\n\tpublic function g():Void {\n'
			+ '\t\tfinal s: String = \'catch (e:String)\';\n\t}\n\n}\n';
		final check: PreferTypedThrow = new PreferTypedThrow();
		final vs: Array<Violation> = CheckFixture.violationsIn(
			check, [{ file: 'C.hx', source: THROWER }, { file: 'D.hx', source: handler }]
		);
		Assert.equals(1, vs.length);
		Assert.isTrue(vs[0].message.indexOf('report-only') == -1, 'not degraded, got: ${vs[0].message}');
	}

	/** A `catch (e:String)` written as CODE inside a string-interpolation hole is a handler: the gate still degrades. */
	@:pin('control')
	@:killer('M-TYPEDTHROW-CATCH-HOLE-UNSEEN')
	public function testCatchClauseInAnInterpolationHoleStillDegrades(): Void {
		final handler: String = 'class H {\n\n\tpublic function g():String {\n\t\treturn \'$${try h() catch (e: String) "x"}\';\n\t}\n\n'
			+ '\tfunction h():String return \'a\';\n\n}\n';
		final check: PreferTypedThrow = new PreferTypedThrow();
		final vs: Array<Violation> = CheckFixture.violationsIn(
			check, [{ file: 'C.hx', source: THROWER }, { file: 'H.hx', source: handler }]
		);
		Assert.equals(1, vs.length);
		Assert.isTrue(vs[0].message.indexOf('report-only') != -1, 'degraded, got: ${vs[0].message}');
	}

	/**
	 * A degraded finding names each blocking clause by file and line, the project's own before a library's, whose path sorts
	 * first and whose file the scan reads first, as one the index could not parse.
	 */
	@:pin('control')
	@:killer('M-TYPEDTHROW-CLAUSE-LIBRARY-FIRST')
	public function testDegradedFindingNamesProjectClausesBeforeLibraryOnes(): Void {
		final report: Array<{ file: String, source: String }> = [{ file: 'C.hx', source: THROWER }];
		final scoped: CachingGrammarPlugin = scopedPlugin(
			report, [{ file: 'lib/broken/B.hx', source: UNREADABLE_CATCH }], [{ file: 'src/H.hx', source: STRING_CATCH }]
		);
		final reason: Null<String> = CheckFixture.violationsIn(new PreferTypedThrow(), report, scoped)[0].declineReason;
		Assert.notNull(reason);
		if (reason != null) Assert.isTrue(reason.endsWith(': src/H.hx:4, lib/broken/B.hx:3'), 'got: $reason');
	}

	/** A clause in a file the run reports on is the project's own: it is named before a library's, whose path sorts first. */
	@:pin('control')
	@:killer('M-TYPEDTHROW-CLAUSE-REPORT-AS-LIBRARY')
	public function testAClauseInAReportFileIsNamedBeforeALibraryOne(): Void {
		final report: Array<{ file: String, source: String }> =
			[{ file: 'C.hx', source: THROWER }, { file: 'src/H.hx', source: STRING_CATCH }];
		final scoped: CachingGrammarPlugin = scopedPlugin(report, [{ file: 'lib/broken/B.hx', source: UNREADABLE_CATCH }]);
		final reason: Null<String> = CheckFixture.violationsIn(new PreferTypedThrow(), report, scoped)[0].declineReason;
		Assert.notNull(reason);
		if (reason != null) Assert.isTrue(reason.endsWith(': src/H.hx:4, lib/broken/B.hx:3'), 'got: $reason');
	}

	/** Every clause of a file counts, and a list past the cap names its first three and says how many it leaves out. */
	@:pin('control')
	@:killer('M-TYPEDTHROW-CLAUSE-FIRST-ONLY')
	public function testDegradedFindingCountsTheClausesItDoesNotName(): Void {
		final clause: String = '\t\ttry h() catch (e: String) {}\n';
		final handler: String = 'class H {\n\n\tpublic function g():Void {\n$clause$clause$clause$clause$clause\t}\n\n}\n';
		final vs: Array<Violation> = CheckFixture.violationsIn(
			new PreferTypedThrow(), [{ file: 'C.hx', source: THROWER }, { file: 'H.hx', source: handler }]
		);
		Assert.isTrue(vs[0].message.endsWith(': H.hx:4, H.hx:5, H.hx:6 (+2 more))'), 'got: ${vs[0].message}');
	}

	/** A blocking clause that moves to another line, or one more of them, leaves the finding the same one; an opened gate does not. */
	@:pin('control')
	@:killer('M-TYPEDTHROW-IDENTITY-UNMASKED')
	public function testFindingIdentityIgnoresWhichClausesBlock(): Void {
		final check: PreferTypedThrow = new PreferTypedThrow();
		final messageWith: (String) -> String = handler ->
			CheckFixture.violationsIn(check, [{ file: 'C.hx', source: THROWER }, { file: 'H.hx', source: handler }])[0].message;
		final before: String = messageWith(STRING_CATCH);
		final moved: String = messageWith('\n\n$STRING_CATCH');
		Assert.notEquals(before, moved);
		Assert.equals(check.messageIdentity(before), check.messageIdentity(moved));
		Assert.notEquals(check.messageIdentity(before), check.messageIdentity(messageWith('class H {}\n')));
	}

	/** The clauses stand by path, not in the order the run was handed its files, so two runs over one scope word the finding alike. */
	@:pin('control')
	@:killer('M-TYPEDTHROW-CLAUSE-BY-READ-ORDER')
	public function testDegradedFindingOrdersItsClausesByPath(): Void {
		final vs: Array<Violation> = CheckFixture.violationsIn(new PreferTypedThrow(), [
			{ file: 'C.hx', source: THROWER },
			{ file: 'b/H.hx', source: STRING_CATCH },
			{ file: 'a/H.hx', source: STRING_CATCH }
		]);
		Assert.isTrue(vs[0].message.endsWith(': a/H.hx:4, b/H.hx:4)'), 'got: ${vs[0].message}');
	}

	/** A clause in a file a resolution root found, which spells it absolute, is named as a run handed that file would name it. */
	@:pin('control')
	@:killer('M-TYPEDTHROW-CLAUSE-AS-HELD')
	public function testAClauseFoundThroughARootIsNamedFromTheWorkingDirectory(): Void {
		#if (sys || nodejs)
		final report: Array<{ file: String, source: String }> = [{ file: 'C.hx', source: THROWER }];
		final found: String = Path.join([Sys.getCwd(), 'src/H.hx']);
		final scoped: CachingGrammarPlugin = scopedPlugin(report, [], [{ file: found, source: STRING_CATCH }]);
		final vs: Array<Violation> = CheckFixture.violationsIn(new PreferTypedThrow(), report, scoped);
		Assert.isTrue(vs[0].message.endsWith(': src/H.hx:4)'), 'got: ${vs[0].message}');
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** The clause scan reads every source in scope, so a run that flags nothing never asks for that scope. */
	@:pin('control')
	@:killer('M-TYPEDTHROW-SCAN-WITHOUT-A-FINDING')
	public function testARunWithNoFindingReadsNoScope(): Void {
		final asked: Array<String> = [];
		final runOn: (String) -> Int = source -> {
			final report: Array<{ file: String, source: String }> = [{ file: 'C.hx', source: source }];
			final scoped: CachingGrammarPlugin = new CachingGrammarPlugin(new HaxeQueryPlugin());
			scoped.setResolutionScope({
				declared: true,
				sources: () -> {
					asked.push(source);
					return { report: report, projectRoots: [], library: new LibrarySources([]) };
				}
			});
			return CheckFixture.violationsIn(new PreferTypedThrow(), report, scoped).length;
		};
		Assert.equals(0, runOn(STRING_CATCH));
		Assert.same([], asked);
		Assert.equals(1, runOn(THROWER));
		Assert.isTrue(asked.contains(THROWER), 'a finding does ask for the scope');
	}

	/** In a source the grammar cannot read, a `catch` with no `(` after it is no clause, whatever a later parenthesis types. */
	@:pin('control')
	@:killer('M-TYPEDTHROW-CATCH-UNTYPED-CLOSES')
	public function testACatchWordWithNoHeadDoesNotDegrade(): Void {
		final message: String = unreadableLibraryOutcome('class B {\n\tfunction q(: {{{\n\tcatch\n\tfinal s = (b : String);\n}\n');
		Assert.isTrue(message.indexOf('report-only') == -1, 'no clause head follows the word, got: $message');
	}

	/** A source cut off inside a clause head holds no whole clause there, so it does not degrade the rule. */
	@:pin('control')
	@:killer('M-TYPEDTHROW-CATCH-UNTYPED-CLOSES')
	public function testACatchHeadTheSourceLeavesOpenDoesNotDegrade(): Void {
		final message: String = unreadableLibraryOutcome('class B {\n\tfinal q = {{{\n\ttry h catch (e: String {');
		Assert.isTrue(message.indexOf('report-only') == -1, 'the head never closes, got: $message');
	}

	/** An untyped clause catches by no type, a binder spelled like a blocking one included. */
	@:pin('control')
	@:killer('M-TYPEDTHROW-CATCH-UNTYPED-CLOSES')
	public function testAnUntypedCatchWhoseBinderIsNamedLikeATypeDoesNotDegrade(): Void {
		final handler: String = 'class H {\n\n\tpublic function g():Void {\n\t\ttry h() catch (Dynamic) {}\n\t}\n\n}\n';
		final vs: Array<Violation> = CheckFixture.violationsIn(
			new PreferTypedThrow(), [{ file: 'C.hx', source: THROWER }, { file: 'H.hx', source: handler }]
		);
		Assert.equals(1, vs.length);
		Assert.isTrue(vs[0].message.indexOf('report-only') == -1, 'the clause names no type, got: ${vs[0].message}');
	}

	private function scopedPlugin(
		report: Array<{ file: String, source: String }>, library: Array<{ file: String, source: String }>,
		?projectRoots: Array<{ file: String, source: String }>
	): CachingGrammarPlugin {
		final scoped: CachingGrammarPlugin = new CachingGrammarPlugin(new HaxeQueryPlugin());
		final roots: Array<{ file: String, source: String }> = projectRoots ?? [];
		scoped.setResolutionScope(
			{ declared: true, sources: () -> { report: report, projectRoots: roots, library: new LibrarySources(library.concat(roots)) } }
		);
		return scoped;
	}

	/**
	 * The report message for `THROWER` with `unreadable` as the one library file, after asserting the
	 * fix arm agrees with it: one finding, and an edit exactly when the message is not degraded.
	 */
	private function unreadableLibraryOutcome(unreadable: String): String {
		final report: Array<{ file: String, source: String }> = [{ file: 'C.hx', source: THROWER }];
		final scoped: CachingGrammarPlugin = scopedPlugin(report, [{ file: 'vendor/broken/B.hx', source: unreadable }]);
		final check: PreferTypedThrow = new PreferTypedThrow();
		final vs: Array<Violation> = CheckFixture.violationsIn(check, report, scoped);
		Assert.equals(1, vs.length);
		if (vs.length != 1) return '';
		final degraded: Bool = vs[0].message.indexOf('report-only') != -1;
		Assert.equals(degraded, CheckFixture.fixIn(check, report, vs, scoped).length == 0, 'the fix arm follows the message');
		return vs[0].message;
	}

	/** The message of the one finding on `THROWER` with `handler` beside it in the run. */
	private function messageBeside(handler: String): String {
		return CheckFixture.violationsIn(
			new PreferTypedThrow(), [{ file: 'C.hx', source: THROWER }, { file: 'H.hx', source: handler }]
		)[0].message;
	}

	private function violations(src: String): Array<Violation> {
		return CheckFixture.violations(new PreferTypedThrow(), src);
	}

	private function applyFix(src: String): String {
		return CheckFixture.fixedSource(new PreferTypedThrow(), src);
	}

	private function occurrences(haystack: String, needle: String): Int {
		var count: Int = 0;
		var i: Int = haystack.indexOf(needle);
		while (i >= 0) {
			count++;
			i = haystack.indexOf(needle, i + needle.length);
		}
		return count;
	}

}
