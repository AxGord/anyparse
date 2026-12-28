package unit.query;

import anyparse.check.Check;
import anyparse.check.common.control.PreferArrayPattern;
import anyparse.check.common.control.PreferSwitchExpressionAssignment;
import anyparse.check.common.control.ReturnReassignTernary;
import anyparse.check.common.design.ExtractRepeatedExpression;
import anyparse.check.common.design.PreferFinalTypedefFields;
import anyparse.check.common.design.PreferReadOnlyArray;
import anyparse.check.common.design.RepeatedCast;
import anyparse.check.common.expressions.JoinOverrideChain;
import anyparse.check.common.expressions.JoinSingleUseLocal;
import anyparse.check.common.expressions.PreferBind;
import anyparse.check.common.expressions.PreferFinal;
import anyparse.check.common.expressions.PreferLocalFunction;
import anyparse.check.common.expressions.RedundantLambdaWrapper;
import anyparse.check.common.loops.LoopBoundLengthMismatch;
import anyparse.check.common.loops.MapKeysLookup;
import anyparse.check.common.loops.PreferComprehension;
import anyparse.check.common.loops.PreferKeyValueLoop;
import anyparse.check.common.loops.PreferRangeLoop;
import anyparse.check.common.loops.PreferValueLoop;
import anyparse.check.common.loops.RedundantMapExists;
import anyparse.check.common.members.InlineConstant;
import anyparse.check.common.members.PreferFinalField;
import anyparse.check.common.members.PreferFinalPublicField;
import anyparse.check.common.members.PreferInline;
import anyparse.check.common.members.ScratchField;
import anyparse.check.common.nullsafety.DeadNullGuard;
import anyparse.check.common.nullsafety.PossibleNullDereference;
import anyparse.check.common.unused.DeadStore;
import anyparse.query.Cli;
import anyparse.query.Refs;
import unit.cli.CliFixture;

using StringTools;

/**
 * Storage handed to code the engine cannot read is written there: every rule that asks "is it ever written", or carries a
 * value over a statement, answers the same for a target-code splice and for a call that takes an address. Each fixture
 * holds `HERE` where the storage is handed over; the control run hands it to an ordinary call and must still be reported.
 */
class UnseenWritesTest extends Test {

	/** The spellings that paste target code, which may assign `X`. */
	private static final SPLICES: Array<String> = [
		"untyped __cpp__('read_size(&{0})', X)",
		"untyped __js__('{0} = 7', X)",
		"js.Syntax.code('{0} = 7', X)"
	];

	/** The spellings that keep the address of `X`, so any later call may write it. */
	private static final ADDRESSES: Array<String> = ['cpp.Pointer.addressOf(X)', 'cpp.RawPointer.addressOf(X)'];

	private static final HAND_OVERS: Array<String> = SPLICES.concat(ADDRESSES);

	/** The types two of the fixtures read a chain of fields through. */
	private static final CHAIN: String = 'class A { public final b:B; } class B { public var c:Int; } ';

	@:pin('control')
	@:killer('M-UNSEEN-SPLICE-NOT-SEEN')
	@:killer('M-UNSEEN-ADDRESS-NOT-SEEN')
	@:killer('M-UNSEEN-PREFER-FINAL')
	public function testALocalStaysAVar(): Void {
		assertWritten(new PreferFinal(), 'class C { function f():Int { var n:Int = 0; HERE; return n; } }', 'n');
	}

	/** The storage under parentheses or a cast is handed over like the bare one. */
	@:pin('control')
	@:killer('M-UNSEEN-REFS-WRAPPED')
	@:killer('M-UNSEEN-STORAGE-WRAPPED')
	public function testStorageUnderParenthesesOrACastIsWritten(): Void {
		for (storage in ['(n)', 'cast n', 'cast(n, Int)'])
			assertWritten(new PreferFinal(), 'class C { function f():Int { var n:Int = 0; HERE; return n; } }', storage);
		assertWritten(new PreferFinalPublicField(), 'class C { public var n:Int = 0; function f():Int { HERE; return n; } }', '(n)');
	}

	@:pin('control')
	@:killer('M-UNSEEN-MEMBER-SCAN')
	public function testAPrivateFieldStaysAVar(): Void {
		final source: String = 'class C { private var _n:Int = 0; function f():Int { HERE; return _n; } }';
		assertWritten(new PreferFinalField(), source, '_n');
		assertWritten(new PreferFinalField(), source, 'this._n');
	}

	/** The receiver of a handed member is read, not written: only the member the path ends in is. */
	@:pin('control')
	@:killer('M-UNSEEN-RECEIVER-WRITTEN')
	public function testTheReceiverOfAHandedMemberIsNoWrite(): Void {
		for (handOver in HAND_OVERS)
			assertReported(
				new PreferFinalField(), 'class C { private var _b:Box = new Box(); function f():Int { HERE; return _b.n; } }', '_b.n',
				handOver
			);
	}

	@:pin('control')
	@:killer('M-UNSEEN-FIELD-INDEX')
	public function testAPublicFieldStaysAVar(): Void {
		final source: String = 'class C { public var n:Int = 0; function f():Int { HERE; return n; } }';
		assertWritten(new PreferFinalPublicField(), source, 'n');
		assertWritten(new PreferFinalPublicField(), source, 'this.n');
	}

	/** A local handed over under `untyped` is that local, and says nothing of a field of its name. */
	@:pin('control')
	@:killer('M-UNSEEN-FIELD-INDEX-UNTYPED')
	public function testALocalHandedOverWritesNoFieldOfItsName(): Void {
		for (handOver in HAND_OVERS)
			assertReported(
				new PreferFinalPublicField(), 'class C { public var n:Int = 0; function f(n:Int):Void { HERE; } }', 'n', handOver
			);
	}

	@:pin('control')
	@:killer('M-UNSEEN-TYPEDEF-FIELDS')
	public function testAStructureFieldStaysAVar(): Void {
		assertWritten(
			new PreferFinalTypedefFields(), 'typedef Box = { n:Int }\nclass C { function f(box:Box):Int { HERE; return box.n; } }', 'box.n'
		);
	}

	@:pin('control')
	@:killer('M-UNSEEN-PREFER-BIND')
	public function testALambdaOverALocalWrittenLaterIsNoBind(): Void {
		assertWritten(
			new PreferBind(), 'class C { function take(k:Int):Void {} function f(k:Int):Void { use(() -> take(k)); HERE; } }', 'k'
		);
	}

	@:pin('control')
	@:killer('M-UNSEEN-LAMBDA-WRAPPER')
	public function testAWrapperOverAFunctionTheCodeWritesStays(): Void {
		assertWritten(
			new RedundantLambdaWrapper(),
			'class C { function f(go:()->Void):Void { use(() -> go()); HERE; } function use(f:()->Void):Void f(); }', 'go'
		);
	}

	@:pin('control')
	@:killer('M-UNSEEN-LOOP-COUNT')
	public function testACounterWrittenInTheLoopIsNoRange(): Void {
		assertWritten(new PreferRangeLoop(), 'class C { function f(n:Int):Void { var i = 0; while (i < n) { HERE; i++; } } }', 'i');
	}

	@:pin('control')
	@:killer('M-UNSEEN-LOOP-TARGET')
	public function testAnElementTheCodeWritesKeepsTheIndexedLoop(): Void {
		assertWritten(
			new PreferValueLoop(),
			'class C { function f(items:Array<Int>):Void { for (i in 0...items.length) { HERE; trace(items[i]); } } }', 'items[i]'
		);
	}

	@:pin('control')
	@:killer('M-UNSEEN-LOOP-COUNT')
	public function testAKeyTheCodeWritesKeepsTheIndexedLoop(): Void {
		assertWritten(
			new PreferKeyValueLoop(),
			'class C { function f(xs:Array<Int>):Void { for (i in 0...xs.length) { final x:Int = xs[i]; HERE; trace(x); } } }', 'i'
		);
	}

	@:pin('control')
	@:killer('M-UNSEEN-JOIN-READ')
	public function testACopyTheCodeWritesIsNotInlined(): Void {
		assertWritten(
			new JoinSingleUseLocal(), 'class C {\n\tfunction f(p:Int):Void {\n\t\tfinal copy:Int = p;\n\t\tHERE;\n\t}\n}', 'copy'
		);
	}

	/** `before` holds what `p` was: read at its one use, `p` holds what the code wrote. */
	@:pin('control')
	@:killer('M-UNSEEN-JOIN-SOURCE')
	public function testACopyOfALocalTheCodeWritesStays(): Void {
		assertWritten(
			new JoinSingleUseLocal(),
			'class C {\n\tfunction f(p:Int):Int {\n\t\tfinal before:Int = p;\n\t\tHERE;\n\t\treturn before;\n\t}\n}', 'p'
		);
	}

	@:pin('control')
	@:killer('M-UNSEEN-LOCAL-FUNCTION')
	public function testAFunctionValueTheCodeWritesIsNoDeclaration(): Void {
		assertWritten(
			new PreferLocalFunction(),
			'class C { function f():Int { var g = function(x:Int):Int { trace(x); return x + 1; }; HERE; return g(1) + g(2); } }', 'g'
		);
	}

	@:pin('control')
	@:killer('M-UNSEEN-SWITCH-EXPRESSION')
	public function testASwitchBeforeTheHandOverIsNoFinal(): Void {
		assertWritten(
			new PreferSwitchExpressionAssignment(),
			'class C { function f(k:Int):Int { var n:Int = 0; switch k { case 1: n = 1; case _: n = 2; } HERE; return n; } }', 'n'
		);
	}

	@:pin('control')
	@:killer('M-UNSEEN-RETURN-TERNARY')
	public function testAReassignmentReadingTheHandedLocalIsNoTernary(): Void {
		assertWritten(new ReturnReassignTernary(), 'class C { function f(r:Int, c:Bool):Int { if (c) r = g(HERE); return r; } }', 'r');
	}

	/** The pattern would bind the element before the rest runs, so a rest that hands the element over reads a stale name. */
	@:pin('control')
	@:killer('M-UNSEEN-ARRAY-PATTERN')
	public function testAnElementHandedOverInAConjunctionIsNoPattern(): Void {
		assertWritten(
			new PreferArrayPattern(),
			'class P { public var kids:Array<Int> = []; }'
			+ ' class C { function f(p:P):Bool { return p.kids.length == 1 && HERE && p.kids[0] == 7; } }',
			'p.kids[0]'
		);
	}

	/** The collapsed run declares a `final` only where nothing writes the local after it. */
	@:pin('control')
	@:killer('M-UNSEEN-OVERRIDE-CHAIN')
	public function testACollapsedChainTheCodeWritesStaysAVar(): Void {
		assertFixKeepsVar(
			new JoinOverrideChain(),
			'class E { public var k:Int; }\nclass C {\n\tfunction f(a:E, b:E) {\n\t\tvar x:String = null;\n\t\tswitch a.k {\n\t\t\tcase '
			+ '1: x = \'p\';\n\t\t\tcase _:\n\t\t}\n\t\tswitch b.k {\n\t\t\tcase 3: x = \'r\';\n\t\t\tcase _:\n\t\t}\n\t\tHERE;\n\t}\n}\n',
			'x'
		);
	}

	@:pin('control')
	@:killer('M-UNSEEN-COMPREHENSION')
	public function testAComprehensionTheCodeWritesStaysAVar(): Void {
		assertFixKeepsVar(
			new PreferComprehension(),
			'class C {\n\tfunction f(ys:Array<Int>):Array<Int> {\n\t\tvar xs:Array<Int> = [];\n'
			+ '\t\tfor (y in ys) xs.push(y + 1);\n\t\tHERE;\n\t\treturn xs;\n\t}\n}\n',
			'xs'
		);
	}

	@:pin('control')
	@:killer('M-UNSEEN-NULL-FLOW')
	public function testAGuardAfterTheHandOverStays(): Void {
		assertWritten(
			new DeadNullGuard(), 'class C { function f(?s:String):Void { if (s != null) { HERE; if (s != null) trace(s); } } }', 's'
		);
	}

	/** The other direction: the key the guard proved present may be another one after the hand-over, so the read is reported. */
	@:pin('control')
	@:killer('M-UNSEEN-NULL-FLOW')
	public function testAKeyTheCodeWritesIsNoLongerProvedPresent(): Void {
		final template: String =
			'class C { function f(m:Map<String, Foo>, k:String):Void { if (!m.exists(k)) return; HERE; m[k].foo(); } }';
		Assert.equals(0, CheckFixture.violations(new PossibleNullDereference(), filled(template, 'k', 'read(X)')).length);
		for (handOver in HAND_OVERS) assertFound(new PossibleNullDereference(), filled(template, 'k', handOver));
	}

	/** Under a kept address a later call writes the local; what a splice did is over when it returns. */
	@:pin('control')
	@:killer('M-UNSEEN-KEPT-REBOUND')
	public function testAGuardAfterACallUnderAKeptAddressStays(): Void {
		final source: String =
			'class C { function f(?s:String):Int { final p = HERE; if (s == null) return 0; clobber(p); return s == null ? 1 : 2; } }';
		assertWritten(new DeadNullGuard(), source, 's', ADDRESSES);
		assertReported(new DeadNullGuard(), source, 's', SPLICES[2]);
	}

	/** One value over a call: a kept address lets the call write the local between the two readings. */
	@:pin('control')
	@:killer('M-UNSEEN-KEPT-CALLS')
	public function testACastRepeatedOverACallUnderAKeptAddressStays(): Void {
		final source: String = 'class C { function f(o:Base):Int { final p = HERE; final x:Int = cast(o, Foo).a; clobber(p);'
			+ ' final y:Int = cast(o, Foo).b; return x + y; } }';
		assertWritten(new RepeatedCast(), source, 'o', ADDRESSES);
		assertReported(new RepeatedCast(), source, 'o', SPLICES[2]);
	}

	@:pin('control')
	@:killer('M-UNSEEN-DEAD-STORE')
	public function testAStoreAKeptAddressReadsStays(): Void {
		assertWritten(new DeadStore(), 'class C { function f():Void { var n = 0; final p = HERE; n = 2; use(p); } }', 'n', ADDRESSES);
	}

	/** The third reading is the handed storage itself, which no shared local can stand for. */
	@:pin('control')
	@:killer('M-EXTRACT-REPEAT-TARGET-COUNTED')
	public function testAHandedChainIsNoRepeatedReading(): Void {
		assertWritten(
			new ExtractRepeatedExpression(),
			'${CHAIN}class C { function m(a:A):Void { k(a.b.c); k(a.b.c); HERE; } function k(v:Int):Void {} }', 'a.b.c'
		);
	}

	@:pin('control')
	@:killer('M-UNSEEN-MAP-KEYS')
	public function testAnEntryTheCodeWritesIsLookedUpAgain(): Void {
		assertWritten(
			new MapKeysLookup(), 'class C { function f(m:Map<String, Int>):Void { for (k in m.keys()) { HERE; trace(m[k]); } } }', 'm[k]'
		);
	}

	@:pin('control')
	@:killer('M-UNSEEN-MAP-EXISTS')
	public function testAnEntryHandedOverIsNoOnceReadLocal(): Void {
		assertWritten(
			new RedundantMapExists(),
			'class C { private final m:Map<String, Int> = ["a" => 1]; function f(k:String):Void { if (m.exists(k)) { HERE; } } }', 'm[k]'
		);
	}

	/** The code may store a null in the entry, which is what separates a missing key from a null value. */
	@:pin('control')
	@:killer('M-UNSEEN-MAP-VALUE')
	public function testAMapTheCodeWritesMayHoldANull(): Void {
		final template: String = 'class C { private final m:Map<String, String> = ["a" => "b"]; function g(k:String):Void { HERE; }'
			+ ' function f(k:String):String { return m.exists(k) ? m[k] : "z"; } }';
		function unproven(use: String): Bool {
			final found: Array<Violation> = CheckFixture.violations(new RedundantMapExists(), template.replace('HERE', use));
			return found.length == 1 && found[0].message.indexOf('cannot be ruled out') != -1;
		}
		Assert.isFalse(unproven('read(m[k])'));
		for (handOver in HAND_OVERS) Assert.isTrue(unproven(handOver.replace('X', 'm[k]')), handOver);
	}

	@:pin('control')
	@:killer('M-UNSEEN-LOOP-BOUND')
	public function testAnArrayTheCodeMayResizeHasNoKnownLength(): Void {
		assertWritten(
			new LoopBoundLengthMismatch(),
			'class C { function f(numPoints:Int):Void { final points:Array<Int> = [];'
			+ ' for (i in 0...numPoints) points.push(i); HERE; for (i in 0...7) trace(points[i]); } }',
			'points[0]'
		);
	}

	@:pin('control')
	@:killer('M-UNSEEN-READ-ONLY-ARRAY')
	public function testAnArrayWhoseElementTheCodeWritesIsNotReadOnly(): Void {
		assertWritten(new PreferReadOnlyArray(), 'final class C { function f(xs:Array<Int>):Int { HERE; return xs[1]; } }', 'xs[0]');
	}

	/** A constant made `inline` is a literal at the hand-over, which has no address and cannot be assigned. */
	@:pin('control')
	@:killer('M-UNSEEN-INLINE-CONSTANT')
	public function testAConstantTheCodeTakesAsStorageIsNotInlined(): Void {
		assertWritten(new InlineConstant(), 'class C { static final N:Int = 5; static function f():Int { HERE; return N; } }', 'N');
	}

	/** Inlined, the function would hand over the caller's own variable instead of its copy. */
	@:pin('control')
	@:killer('M-UNSEEN-PREFER-INLINE')
	public function testAFunctionHandingItsParameterOverIsNotInlined(): Void {
		assertWritten(new PreferInline(), 'class C { static function f(v:Int):Void HERE; }', 'v');
	}

	/** A field stays the same field wherever the body is inlined. */
	@:pin('control')
	@:killer('M-UNSEEN-PREFER-INLINE-ANY-NAME')
	public function testAFunctionHandingAFieldOverIsStillInlined(): Void {
		for (handOver in ["js.Syntax.code('{0} = 7', X)", 'cpp.Pointer.addressOf(X)'])
			assertReported(new PreferInline(), 'class C { static var n:Int = 0; static function f(v:Int):Void HERE; }', 'n', handOver);
	}

	/** An address outlives the call, a local does not; the target code is done when its call returns. */
	@:pin('control')
	@:killer('M-UNSEEN-SCRATCH-FIELD')
	public function testAFieldWhoseAddressIsKeptIsNoLocal(): Void {
		final source: String = 'class C { private var _t:Int = 0; public function f():Void { _t = 1; HERE; trace(_t); } }';
		assertWritten(new ScratchField(), source, '_t', ADDRESSES);
		assertReported(new ScratchField(), source, '_t', SPLICES[2]);
	}

	@:pin('control')
	@:killer('M-UNSEEN-REFS-ANY-DEPTH')
	public function testAnArgumentThatNamesNoStorageIsNoWrite(): Void {
		for (argument in ['n + 1', 'f(n)', '-n', '[n]']) for (handOver in HAND_OVERS)
			assertReported(new PreferFinal(), 'class C { function f(a:Int):Int { var n:Int = 0; HERE; return n; } }', argument, handOver);
	}

	/** The first argument of a splice is its text, whose value is only read. */
	@:pin('control')
	@:killer('M-UNSEEN-TEXT-WRITTEN')
	public function testTheTextOfASpliceIsNoWrite(): Void {
		for (handOver in ['untyped __cpp__(X)', 'js.Syntax.code(X)'])
			assertReported(new PreferFinal(), "class C { function f():Void { var n:String = 'x'; HERE; use(n); } }", 'n', handOver);
	}

	@:pin('control')
	@:killer('M-UNSEEN-HOST-IGNORED')
	public function testAMethodOfTheSameNameIsNoSplice(): Void {
		for (call in ["c.code('x', X)", 'c.addressOf(X)', 'addressOf(X)'])
			assertReported(new PreferFinal(), 'class C { function f(c:Coder):Int { var n:Int = 0; HERE; return n; } }', 'n', call);
	}

	/** A handed name stays the read it is, marked: a rename still counts it once, a question about writes asks `writes`. */
	@:pin('control')
	@:killer('M-UNSEEN-REFS-WRITES')
	public function testAHandedNameIsAReadThatWrites(): Void {
		final plugin: HaxeQueryPlugin = new HaxeQueryPlugin();
		final source: String = "class C { function f():Int { var n:Int = 0; js.Syntax.code('{0} = 7', n); return n; } }";
		final hits: Array<RefHit> = Refs.find('n', plugin.parseFile(source), plugin.refShape());
		Assert.same([RefKind.Decl, RefKind.Read, RefKind.Read], [ for (hit in hits) hit.kind ]);
		Assert.same([false, true, false], [ for (hit in hits) hit.writes ]);
	}

	/** `apq refs --writes` answers with every occurrence that may write the name. */
	@:pin('control')
	@:killer('M-UNSEEN-REFS-COMMAND')
	public function testTheWritesFilterOfRefsShowsAHandedName(): Void {
		#if nodejs
		final source: String =
			"class C {\n\tfunction f():Int {\n\t\tvar n:Int = 0;\n\t\tjs.Syntax.code('{0} = 7', n);\n\t\treturn n;\n\t}\n}\n";
		final path: String = CliFixture.write('unseen_writes', source);
		final shown: String = CliFixture.captureStdout(() -> Assert.equals(0, Cli.run(['refs', 'n', path, '--writes'])));
		final declared: String = CliFixture.captureStdout(() -> Assert.equals(0, Cli.run(['refs', 'n', path, '--decls'])));
		sys.FileSystem.deleteFile(path);
		Assert.isTrue(shown.indexOf('4:29') != -1 && shown.indexOf('5:10') == -1, shown);
		Assert.isTrue(declared.indexOf('3:') != -1 && declared.indexOf('4:29') == -1, declared);
		#else
		Assert.pass('non-js target');
		#end
	}

	/** A name is one storage: what another binding, or a member, of the same name is given says nothing of this one. */
	public function testAWriteOfAnotherStorageOfTheNameIsNone(): Void {
		assertFound(
			new JoinSingleUseLocal(),
			'class C {\n\tfunction f(p:Int):Int {\n\t\tfinal before:Int = p;\n\t\ttrace(1);\n\t\treturn before;\n\t}\n'
			+ '\tfunction g(p:Int):Void { p = 2; }\n}'
		);
		assertFound(
			new PreferBind(),
			'class C { function take(k:Int):Void {} function f(k:Int):Void { use(() -> take(k)); box().n = 1; }'
			+ ' function g(k:Int):Void { k = 2; } }'
		);
		assertFound(new PreferRangeLoop(), 'class C { function f(o:C):Void { var i = 0; while (i < 10) { o.i = 5; trace(i); i++; } } }');
		assertFound(
			new DeadNullGuard(),
			'class C { function f(o:C, ?s:String):Void { if (s != null) { while (o.go()) { o.s = null; } if (s != null) trace(s); } } }'
		);
		assertReported(new PreferInline(), 'class C { static function f(o:C, v:Int):Void HERE; }', 'o.v', SPLICES[2]);
		assertReported(
			new ScratchField(), 'class C { private var _t:Int = 0; public function f(n:Int):Void { _t = 1; HERE; trace(_t); } }', 'n',
			ADDRESSES[0]
		);
		assertReported(
			new PreferReadOnlyArray(), 'final class C { function f(xs:Array<Int>):Int { HERE; return xs[1]; } }', 'n', SPLICES[2]
		);
	}

	/** Target code given the type it constructs: the return type of the function is no parameter of the type's name. */
	public function testATypeHandedToTargetCodeIsNoParameter(): Void {
		assertFound(new PreferInline(), "class C { static function f(v:Int):C return js.Syntax.code('new {0}()', C); }");
	}

	/** A write of the same name before the scope of the local, or after it, leaves the comprehension a `final`. */
	public function testAComprehensionIsAFinalWhenAnotherScopeWritesTheName(): Void {
		final comprehension: String =
			'function f(ys:Array<Int>):Array<Int> {\n\t\tvar xs:Array<Int> = [];\n\t\tfor (y in ys) xs.push(y + 1);\n\t\treturn xs;\n\t}';
		final writer: String = 'function g(xs:Array<Int>):Void {\n\t\txs = null;\n\t}';
		for (members in [[comprehension, writer], [writer, comprehension]]) {
			final fixed: String = CheckFixture.fixedSource(new PreferComprehension(), 'class C {\n\t${members.join('\n\n\t')}\n}\n');
			Assert.isTrue(fixed.indexOf('final xs') != -1, fixed);
		}
	}

	/** A field written above its own declaration is written. */
	public function testAWriteAboveTheDeclarationKeepsTheVar(): Void {
		final source: String = 'class C { function g():Void { HERE; } private var _n:Int = 0; function f():Int { return _n; } }';
		assertWritten(new PreferFinalField(), source, '_n');
		Assert.equals(0, CheckFixture.violations(new PreferFinalField(), source.replace('HERE', '_n = 5')).length);
	}

	/** A `??=` with a null right side stores a null like the target code may. */
	public function testANullCoalescingStoreMayHoldANull(): Void {
		final found: Array<Violation> = CheckFixture.violations(
			new RedundantMapExists(),
			'class C { private final m:Map<String, String> = ["a" => "b"]; function g(k:String):Void { m[k] ??= null; }'
			+ ' function f(k:String):String { return m.exists(k) ? m[k] : "z"; } }'
		);
		Assert.equals(1, found.length);
		Assert.stringContains('cannot be ruled out', found[0].message);
	}

	/** A closure keeps the local it reads alive, an interpolated reading too; a member of the name in it does not, nor does a splice. */
	public function testAStoreIsDeadUnlessSomethingLaterReadsTheLocal(): Void {
		assertFound(new DeadStore(), 'class C { function f(o:C):Void { var x = 0; use(x); use(() -> o.x); x = 2; } }');
		assertReported(new DeadStore(), 'class C { function f():Void { var n = 0; HERE; use(n); n = 2; } }', 'n', SPLICES[2]);
		final interpolated: String = "class C { function f():Void { var x = 0; use(x); final g = () -> trace('$x'); x = 2; g(); } }";
		Assert.equals(0, CheckFixture.violations(new DeadStore(), interpolated).length);
	}

	/** A closure called later reads what a kept address wrote in between; the function around it does not run while it does. */
	public function testAClosureReadsAChainOverAKeptAddress(): Void {
		final reads: String = 'k(a.b.c); k(a.b.c); k(a.b.c);';
		final source: String = '${CHAIN}class C { function m(a:A):Void { HERE; use(() -> { $reads }); } function k(v:Int):Void {} }';
		assertWritten(new ExtractRepeatedExpression(), source, 'a', ADDRESSES);
		assertReported(new ExtractRepeatedExpression(), source, 'a', SPLICES[2]);
		assertFound(
			new ExtractRepeatedExpression(),
			'${CHAIN}class C { var a:A; function set(x:A):Void { a = x; } function m():Void { $reads } function k(v:Int):Void {} }'
		);
	}

	/**
	 * Only a write of the local itself, in a closure the body holds, may
	 * run at a call: not a field's, not the body's own of an outer local.
	 */
	public function testACallKeepsTheFactOfALocalNoClosureWrites(): Void {
		final guarded: String = 'if (s != null) { h(); if (s != null) trace(s); }';
		assertFound(
			new DeadNullGuard(), 'class C { var s:String; function f():Void { use(() -> s = null); var s:Null<String> = g(); $guarded } }'
		);
		assertFound(
			new DeadNullGuard(), 'class C { function f(s:String):Void { use(() -> { s = "a"; var s:Null<String> = g(); $guarded }); } }'
		);
	}

	/** `check` reports `template` when `storage` is handed to an ordinary call and is silent for each of `handOvers`. */
	private function assertWritten(check: Check, template: String, storage: String, ?handOvers: Array<String>): Void {
		assertReported(check, template, storage, 'read(X)');
		for (handOver in handOvers ?? HAND_OVERS) {
			final source: String = filled(template, storage, handOver);
			Assert.equals(0, CheckFixture.violations(check, source).length, '${check.id()}: $source');
		}
	}

	/** `check` reports `template` once with `storage` handed over as `use` spells it. */
	private function assertReported(check: Check, template: String, storage: String, use: String): Void {
		final source: String = filled(template, storage, use);
		Assert.equals(1, CheckFixture.violations(check, source).length, '${check.id()} still reports: $source');
	}

	/** The fix of `check` declares a `final` when `storage` is handed to an ordinary call and keeps the `var` for each hand-over. */
	private function assertFixKeepsVar(check: Check, template: String, storage: String): Void {
		final declared: String -> Bool = use ->
			CheckFixture.fixedSource(check, filled(template, storage, use)).indexOf('final $storage') != -1;
		Assert.isTrue(declared('read(X)'), '${check.id()} control');
		for (handOver in HAND_OVERS) {
			final fixed: String = CheckFixture.fixedSource(check, filled(template, storage, handOver));
			Assert.isTrue(fixed.indexOf('var $storage') != -1, '${check.id()}: $fixed');
			Assert.notEquals(filled(template, storage, handOver), fixed);
		}
	}

	/** `check` reports `source` once. */
	private function assertFound(check: Check, source: String): Void {
		Assert.equals(1, CheckFixture.violations(check, source).length, '${check.id()} reports: $source');
	}

	private static function filled(template: String, storage: String, use: String): String {
		return template.replace('HERE', use.replace('X', storage));
	}

}
