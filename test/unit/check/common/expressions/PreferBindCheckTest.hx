package unit.check.common.expressions;

import anyparse.check.Severity;
import anyparse.check.common.expressions.PreferBind;

using StringTools;

/**
 * The `prefer-bind` check: an arrow lambda wrapping a single call with arguments (`() -> f(a, b)`) is
 * flagged `Info` and rewritten to `f.bind(a, b)`; a parameter that is one whole argument of that call becomes
 * `_` (`(m) -> f(m, a)` is `f.bind(_, a)`). A block body, a zero-argument call, and a reordered, repeated or
 * nested parameter are not; nor is one whose receiver or argument could read differently at creation than at
 * the call — a written local, a field, a nullable binding into a non-nullable parameter, a field receiver.
 */
class PreferBindCheckTest extends Test {

	public function testWrapperLambdaFlagged(): Void {
		final vs: Array<Violation> = violations(
			'class C {\n\tfunction h(a:Int, b:String):Void {}\n\tfunction f(a:Int, b:String):Void {\n\t\tvar g = () -> h(a, b);\n\t}\n}'
		);
		Assert.equals(1, vs.length);
		Assert.equals('prefer-bind', vs[0].rule);
		Assert.equals(Severity.Info, vs[0].severity);
	}

	public function testParamLambdaNotFlagged(): Void {
		Assert.equals(0, violations('class C {\n\tfunction f():Void {\n\t\tvar g = x -> h(x);\n\t}\n}').length);
	}

	public function testParenParamLambdaNotFlagged(): Void {
		Assert.equals(0, violations('class C {\n\tfunction f():Void {\n\t\tvar g = (x) -> h(x);\n\t}\n}').length);
	}

	/** A parameter-bearing lambda whose parameters are whole arguments becomes a `bind` with `_` in their slots. */
	@:pin('control')
	@:killer('M-BIND-PARAM-LAMBDA-NEVER')
	public function testParamLambdaFixedWithFreeSlots(): Void {
		Assert.equals("plain.bind(_, 'a', b, 'x')", fixed("(m) -> plain(m, 'a', b, 'x')"));
		Assert.equals("plain.bind(1, _, b, 'x')", fixed("(a) -> plain(1, a, b, 'x')"));
		Assert.equals("plain.bind(_, 'a', b)", fixed("(m, t) -> plain(m, 'a', b, t)"));
	}

	/** A trailing free slot stays over a parameter a call may leave out: `bind` would drop it from the callback's type. */
	@:pin('control')
	@:killer('M-BIND-TRAILING-OPTIONAL-POP')
	public function testTrailingOptionalSlotKeepsPlaceholder(): Void {
		Assert.equals("edit.bind(_, 'a', b, _)", fixed("(m, t) -> edit(m, 'a', b, t)"));
		Assert.equals("plain.bind(_, 'a', b)", fixed("(m, t) -> plain(m, 'a', b, t)"));
	}

	/** A trailing free slot over a parameter with a default keeps its `_` too, for a method and for a local function. */
	@:pin('control')
	@:killer('M-BIND-DEFAULTED-NOT-OPTIONAL')
	@:killer('M-BIND-LOCAL-OPTIONAL-KIND')
	@:killer('M-BIND-LOCAL-DEFAULT-NOT-OPTIONAL')
	public function testTrailingDefaultedSlotKeepsPlaceholder(): Void {
		Assert.equals("dflt.bind(_, 'a', _)", fixed("(m, t) -> dflt(m, 'a', t)"));
		final local: String = 'class C {\n\tfunction f():Void {\n\t\tfunction loc(m:Int, a:String, PARAM):String return a;\n'
			+ '\t\tfinal g = (m, t) -> loc(m, \'a\', t);\n\t}\n}';
		for (param in ['?t:Int', 't:Int = 3'])
			Assert.equals("loc.bind(_, 'a', _)", CheckFixture.edits(new PreferBind(), local.replace('PARAM', param))[0].text, param);
		Assert.equals(
			"loc.bind(_, 'a')", CheckFixture.edits(new PreferBind(), local.replace('PARAM', 't:Int'))[0].text, 'a plain parameter'
		);
	}

	/** Each parameter must be one whole argument, in the lambda's order. */
	@:pin('control')
	@:killer('M-BIND-FREE-ORDER')
	public function testReorderedParameterNotFlagged(): Void {
		Assert.equals(0, flagged("(m, t) -> plain(t, 'a', b, m)"));
		Assert.equals(1, flagged("(m, t) -> plain(m, 'a', b, t)"), 'the ordered twin');
	}

	/** A parameter read a second time, nested in an argument, typed, or with nothing left bound is not a bind. */
	@:pin('control')
	@:killer('M-BIND-FREE-READS')
	public function testParameterReadElsewhereNotFlagged(): Void {
		Assert.equals(0, flagged("(m) -> plain(m, m, b, 'x')"));
		Assert.equals(0, flagged("(m) -> plain(m + 1, 'a', b, 'x')"));
		Assert.equals(0, flagged("(m: Int) -> plain(m, 'a', b, 'x')"));
		Assert.equals(0, flagged('(m, a, c, t) -> plain(m, a, c, t)'));
	}

	/** A nullable binding passes into a callee parameter that takes null, and only there. */
	@:pin('control')
	@:killer('M-BIND-NULLABLE-PARAM-OFF')
	public function testNullableArgumentIntoNullableParameter(): Void {
		final cls: String = 'class C {\n\tfunction put(k:String, v:Null<String>, w:String):Void {}\n\tfunction f(?o:String):Void {\n'
			+ "\t\tfinal d:Null<String> = Sys.getEnv('X');\n\t\tfinal g = LAMBDA;\n\t}\n}";
		final edits: (String) -> Array<{ span: Span, text: String }> = lambda ->
			CheckFixture.edits(new PreferBind(), cls.replace('LAMBDA', lambda));
		Assert.equals("put.bind('K', d)", edits("(w) -> put('K', d, w)")[0].text);
		Assert.equals("put.bind('K', o)", edits("(w) -> put('K', o, w)")[0].text);
		Assert.equals(0, edits("(v) -> put('K', v, d)").length);
	}

	/** A binding with no written type (a `final` initialised by a literal, a lambda parameter) passes as a typed one does. */
	@:pin('control')
	@:killer('M-BIND-INFERRED-REFUSED')
	public function testInferredBindingFlagged(): Void {
		final cls: String = 'class C {\n\tfunction h(n:String):Void {}\n\tfunction f():Void {\n\t\tBODY\n\t}\n}';
		Assert.equals(1, violations(cls.replace('BODY', "final k = 'x';\n\t\tfinal g = () -> h(k);")).length);
		Assert.equals(1, violations(cls.replace('BODY', 'final o = (s) -> { final g = () -> h(s); };')).length);
		Assert.equals(0, violations(cls.replace('BODY', 'final k = null;\n\t\tfinal g = () -> h(k);')).length, 'null-initialised');
	}

	public function testBlockBodyNotFlagged(): Void {
		Assert.equals(0, violations('class C {\n\tfunction f():Void {\n\t\tvar g = () -> { h(a); };\n\t}\n}').length);
	}

	public function testZeroArgCallNotFlagged(): Void {
		Assert.equals(0, violations('class C {\n\tfunction f():Void {\n\t\tvar g = () -> h();\n\t}\n}').length);
	}

	/** A `new X()` argument allocates — `.bind` would move the allocation to creation time; not flagged. */
	public function testAllocationArgNotFlagged(): Void {
		Assert.equals(0, violations('class C {\n\tfunction f():Void {\n\t\tvar g = () -> h(new StringBuf());\n\t}\n}').length);
	}

	/** A call argument computes — `.bind` would evaluate it eagerly; not flagged. */
	public function testCallArgNotFlagged(): Void {
		Assert.equals(0, violations('class C {\n\tfunction f():Void {\n\t\tvar g = () -> h(compute());\n\t}\n}').length);
	}

	/** An interpolated single-quoted string evaluates at bind time; not flagged. */
	public function testInterpolatedStringArgNotFlagged(): Void {
		Assert.equals(0, violations("class C {\n\tfunction f(x:Int):Void {\n\t\tvar g = () -> h('id-$x');\n\t}\n}").length);
	}

	/** An operator expression computes; not flagged. */
	public function testOperatorArgNotFlagged(): Void {
		Assert.equals(0, violations('class C {\n\tfunction f(a:Int):Void {\n\t\tvar g = () -> h(a + 1);\n\t}\n}').length);
	}

	/** Stable values — a parameter, a final local, a plain string, a negated literal — still convert. */
	public function testStableArgsFixed(): Void {
		final src: String = 'class C {\n\tfunction h(i:Int, k:String, n:Int, s:String):Void {}\n\tfunction f(i:Int):Void {\n'
			+ "\t\tfinal k:String = 'k';\n\t\tvar g = () -> h(i, k, -1, 'plain');\n\t}\n}";
		final check: PreferBind = new PreferBind();
		final edits: Array<{ span: Span, text: String }> = CheckFixture.edits(check, src);
		Assert.equals(1, edits.length);
		Assert.equals("h.bind(i, k, -1, 'plain')", edits[0].text);
	}

	public function testFixToBind(): Void {
		final src: String =
			'class C {\n\tfunction h(a:Int, b:String):Void {}\n\tfunction f(a:Int, b:String):Void {\n\t\tvar g = () -> h(a, b);\n\t}\n}';
		final check: PreferBind = new PreferBind();
		final edits: Array<{ span: Span, text: String }> = CheckFixture.edits(check, src);
		Assert.equals(1, edits.length);
		Assert.equals('h.bind(a, b)', edits[0].text);
	}

	public function testFixFieldAccessCallee(): Void {
		final src: String = 'class Obj {\n\tpublic function m(x:Int):Void {}\n}\nclass C {\n\tfunction f(obj:Obj, x:Int):Void {\n'
			+ '\t\tvar g = () -> obj.m(x);\n\t}\n}';
		final check: PreferBind = new PreferBind();
		final edits: Array<{ span: Span, text: String }> = CheckFixture.edits(check, src);
		Assert.equals(1, edits.length);
		Assert.equals('obj.m.bind(x)', edits[0].text);
	}

	/**
	 * `bind` reads its arguments when the callback is CREATED, the lambda when it is CALLED: a local
	 * written after the lambda exists would hand the callback a stale value.
	 */
	@:pin('control')
	@:killer('M-BIND-WRITES-IGNORED')
	public function testReassignedLocalNotFlagged(): Void {
		final cls: String = 'class C {\n\tfunction h(n:Int):Void {}\n\tfunction f(p:Int):Void {\n\t\tBODY\n\t}\n}';
		Assert.equals(0, violations(cls.replace('BODY', 'var v:Int = 1;\n\t\tfinal g = () -> h(v);\n\t\tv = 2;')).length);
		Assert.equals(0, violations(cls.replace('BODY', 'final g = () -> h(p);\n\t\tp++;')).length);
		Assert.equals(1, violations(cls.replace('BODY', 'final g = () -> h(p);')).length, 'the unwritten twin');
	}

	/** A field — bare, through `this`, or a static — may change between creation and call. */
	@:pin('control')
	@:killer('M-BIND-FIELD-ARG')
	public function testFieldArgumentNotFlagged(): Void {
		final cls: String =
			'class C {\n\tvar count:Int = 0;\n\tfunction h(n:Int):Void {}\n\tfunction f(p:Int):Void {\n\t\tfinal g = () -> h(ARG);\n\t}\n}';
		Assert.equals(0, violations(cls.replace('ARG', 'count')).length);
		Assert.equals(0, violations(cls.replace('ARG', 'this.count')).length);
		Assert.equals(0, violations(cls.replace('ARG', 'MouseEvent.CLICK')).length);
		Assert.equals(1, violations(cls.replace('ARG', 'p')).length, 'the parameter twin');
	}

	/**
	 * Null safety accepts a `Null<String>` capture passed on inside the lambda and rejects the same
	 * value as a `bind` argument into a non-nullable parameter (`Cannot assign nullable value here`); an optional
	 * parameter and a `null`-initialised local are nullable the same way.
	 */
	@:pin('control')
	@:killer('M-BIND-NULLABLE-ARG')
	public function testNullableArgumentNotFlagged(): Void {
		final cls: String = 'class C {\n\tfunction put(k:String, v:String):Void {}\n\tfunction f(?o:String, s:String):Void {\n'
			+ "\t\tfinal d:Null<String> = Sys.getEnv('X');\n\t\tfinal g = () -> put('K', ARG);\n\t}\n}";
		Assert.equals(0, violations(cls.replace('ARG', 'd')).length);
		Assert.equals(0, violations(cls.replace('ARG', 'o')).length);
		Assert.equals(1, violations(cls.replace('ARG', 's')).length, 'the non-nullable twin');
	}

	/** `bind` reads a field receiver at creation time, and throws there on a null one. */
	@:pin('control')
	@:killer('M-BIND-FIELD-RECEIVER')
	public function testFieldReceiverNotFlagged(): Void {
		final cls: String = 'class Tool {\n\tpublic static function m(n:Int):Void {}\n}\nclass View {\n\tpublic function m(n:Int):Void {}\n'
			+ '}\nclass C {\n\tvar view:View;\n\tfunction m(n:Int):Void {}\n\tfunction f():Void {\n'
			+ '\t\tfinal g = () -> CALLEE(1);\n\t}\n}';
		Assert.equals(0, violations(cls.replace('CALLEE', 'view.m')).length);
		Assert.equals(0, violations(cls.replace('CALLEE', 'this.view.m')).length);
		Assert.equals(0, violations(cls.replace('CALLEE', 'pkg.Tool.m')).length);
		Assert.equals(1, violations(cls.replace('CALLEE', 'this.m')).length);
		Assert.equals(1, violations(cls.replace('CALLEE', 'Tool.m')).length);
	}

	/**
	 * A `dynamic` method, or a `var` holding a function, may be REBOUND after the callback is created:
	 * the lambda calls the new function, `bind` keeps calling the old one.
	 */
	@:pin('control')
	@:killer('M-BIND-METHOD-UNPROVEN')
	@:killer('M-BIND-DYNAMIC-CALLEE')
	public function testRebindableCalleeNotFlagged(): Void {
		final cls: String = 'class Foo {\n\tpublic var cb:Int->Void;\n\tpublic dynamic function dm(x:Int):Void {}\n}\n'
			+ 'class C {\n\tdynamic function dyn(x:Int):Void {}\n\tfunction f(foo:Foo):Void {\n\t\tfinal g = () -> CALLEE(1);\n\t}\n}';
		Assert.equals(0, violations(cls.replace('CALLEE', 'this.dyn')).length);
		Assert.equals(0, violations(cls.replace('CALLEE', 'dyn')).length);
		Assert.equals(0, violations(cls.replace('CALLEE', 'foo.dm')).length);
		Assert.equals(0, violations(cls.replace('CALLEE', 'foo.cb')).length);
	}

	/**
	 * A function that has no single closure — a macro (`Macro functions must be called immediately`), a
	 * `@:generic` one, an `extern inline` one, one of several overloads — cannot be `bind`-ed at all.
	 */
	@:pin('control')
	@:killer('M-BIND-METHOD-UNPROVEN')
	@:killer('M-BIND-CLOSURELESS-CALLEE')
	public function testClosurelessCalleeNotFlagged(): Void {
		final cls: String = 'class U {\n\tpublic static macro function mac(e:Expr):Expr return e;\n'
			+ '\t@:generic public static function gen<T>(x:T):Void {}\n\tpublic static extern inline function ei(x:Int):Void {}\n'
			+ '\tpublic static overload extern inline function ov(x:Int):Void {}\n'
			+ '\t@:overload(function(x:String):Void {}) public static function om(x:Int):Void {}\n}\n'
			+ 'class C {\n\textern inline function mei(x:Int):Void {}\n\tfunction f():Void {\n\t\tfinal g = () -> CALLEE(1);\n\t}\n}';
		for (callee in ['U.mac', 'U.gen', 'U.ei', 'U.ov', 'U.om', 'mei', 'this.mei'])
			Assert.equals(0, violations(cls.replace('CALLEE', callee)).length, callee);
	}

	/** A bare name the enclosing type does not declare — inherited, a static import — is not proven a plain method. */
	@:pin('control')
	@:killer('M-BIND-UNDECLARED-BARE')
	public function testUndeclaredBareCalleeNotFlagged(): Void {
		Assert.equals(0, violations('class C extends B {\n\tfunction f():Void {\n\t\tfinal g = () -> inherited(1);\n\t}\n}').length);
	}

	/**
	 * A method of a library or standard-library type is one view among the target's overrides —
	 * `std/js/_std` makes `String.charCodeAt` `extern inline`, which has no closure — and a member of
	 * an `extern` type may be native. Only a project type's method is bound.
	 */
	@:pin('control')
	@:killer('M-BIND-LIBRARY-CALLEE')
	@:killer('M-BIND-EXTERN-TYPE')
	public function testLibraryOrExternCalleeNotFlagged(): Void {
		// `Ext` is the main type of its own module: a second type of `Lib.hx` is out of `C.hx`'s scope without an import, so the
		// call would not resolve at all and the extern half of this test would pass on a callee nobody bound.
		final lib: String = 'class Lib {\n\tpublic static function m(n:Int):Void {}\n}\n';
		final ext: String = 'extern class Ext {\n\tpublic static function e(n:Int):Void;\n}\n';
		final src: String = 'class C {\n\tfunction f(p:Int):Void {\n\t\tfinal g = () -> CALLEE(p);\n\t}\n}';
		function edits(callee: String, thirdParty: Array<String>): Int {
			final files: Array<{ file: String, source: String }> = [
				{ file: 'C.hx', source: src.replace('CALLEE', callee) },
				{ file: 'Lib.hx', source: lib },
				{ file: 'Ext.hx', source: ext }
			];
			final plugin: HaxeQueryPlugin = new HaxeQueryPlugin();
			final check: PreferBind = new PreferBind();
			final own: Array<Violation> = CheckFixture.violationsIn(check, files, plugin).filter(v -> v.file == 'C.hx');
			return check.fix(files[0].source, own, plugin, CheckFixture.index(files, plugin, thirdParty)).length;
		}
		Assert.equals(0, edits('Lib.m', ['Lib.hx']), 'a library method');
		Assert.equals(1, edits('Lib.m', []), 'the project twin');
		Assert.equals(0, edits('Ext.e', []), 'an extern type');
	}

	/**
	 * Through an implicit `this`, an abstract's instance method is bound to the value `this` holds at
	 * creation, and an abstract may reassign `this` before the call (`200` became `6`). A static one is
	 * unaffected.
	 */
	@:pin('control')
	@:killer('M-BIND-ABSTRACT-SELF')
	public function testAbstractInstanceMethodNotFlagged(): Void {
		final src: String = 'abstract W(Int) {\n\tpublic function plain(x:Int):Int return this * x;\n'
			+ '\tpublic static function st(x:Int):Int return x;\n\tpublic inline function run(v:Int):Void {\n'
			+ '\t\tfinal c:() -> Int = () -> CALLEE(v);\n\t\tthis = 100;\n\t}\n}';
		Assert.equals(0, violations(src.replace('CALLEE', 'plain')).length);
		Assert.equals(0, violations(src.replace('CALLEE', 'this.plain')).length);
		Assert.equals(1, violations(src.replace('CALLEE', 'st')).length, 'the static twin');
	}

	public function testRegisteredInBuiltins(): Void {
		CheckFixture.assertRegistered('prefer-bind');
	}

	public function testSkipParseNoCrash(): Void {
		Assert.equals(0, violations('class Bad { function f() { var g = () -> h(a, ').length);
	}

	public function testNestedLambdaFlaggedOnce(): Void {
		Assert.equals(
			1, violations('class C {\n\tfunction k(n:Int):Void {}\n\tfunction f():Void {\n\t\tvar g = () -> h(() -> k(1));\n\t}\n}').length
		);
	}

	public function testGenericCallNotFlagged(): Void {
		Assert.equals(0, violations('class C {\n\tfunction f():Void {\n\t\tvar g = () -> fn<Int>(x);\n\t}\n}').length);
	}

	/** A `${...}` expression in a string evaluates at bind time like any other computed argument; not flagged. */
	@:pin('control')
	@:killer('M-PB-STRING-BLOCK')
	public function testBlockInterpolatedStringArgNotFlagged(): Void {
		final decl: String = 'class C {\n\tfunction h(a:String, b:Int):Void {}\n\tfunction f(n:Int):Void {\n\t\tvar g = () -> ';
		Assert.equals(1, violations('${decl}h(\'plain\', 0);\n\t}\n}').length);
		Assert.equals(0, violations('${decl}h(\'$${n + 1}\', 0);\n\t}\n}').length);
	}

	/**
	 * A local written only BEFORE the callback is created holds the same value at creation and at the call: a flag
	 * parsed in a loop and never touched again converts, and the fix binds it.
	 */
	@:pin('control')
	@:killer('M-BIND-WRITES-AFTER-IGNORED')
	public function testLocalWrittenOnlyBeforeFlaggedAndFixed(): Void {
		final cls: String = 'class C {\n\tfunction h(n:Bool):Void {}\n\tfunction f(args:Array<String>):Void {\n\t\tBODY\n\t}\n}';
		final parsed: String = "var flag:Bool = false;\n\t\tfor (a in args) if (a == 'x') flag = true;\n\t\t";
		Assert.equals(1, violations(cls.replace('BODY', '${parsed}final g = () -> h(flag);')).length);
		Assert.equals(0, violations(cls.replace('BODY', '${parsed}final g = () -> h(flag);\n\t\tflag = false;')).length, 'a write after');
		final edits: Array<{ span: Span, text: String }> = CheckFixture.edits(
			new PreferBind(), cls.replace('BODY', '${parsed}final g = () -> h(flag);')
		);
		Assert.equals(1, edits.length);
		Assert.equals('h.bind(flag)', edits[0].text);
	}

	/** A write in a loop around the callback runs again after an earlier turn created one, though it precedes it in the text. */
	@:pin('control')
	@:killer('M-BIND-LOOP-WRITE-UNWIDENED')
	public function testLocalWrittenInEnclosingLoopNotFlagged(): Void {
		final cls: String =
			'class C {\n\tfunction h(n:Int):Void {}\n\tfunction f(xs:Array<Int>, fs:Array<() -> Void>):Void {\n\t\tBODY\n\t}\n}';
		Assert.equals(
			0,
			violations(cls.replace('BODY', 'var v:Int = 0;\n\t\tfor (x in xs) {\n\t\t\tv = x;\n\t\t\tfs.push(() -> h(v));\n\t\t}')).length
		);
		Assert.equals(
			0, violations(cls.replace('BODY', 'var v:Int = 0;\n\t\twhile (v < 3) {\n\t\t\tv++;\n\t\t\tfs.push(() -> h(v));\n\t\t}')).length
		);
		Assert.equals(
			1,
			violations(cls.replace('BODY', 'for (x in xs) {\n\t\t\tvar v:Int = x;\n\t\t\tv = 2;\n\t\t\tfs.push(() -> h(v));\n\t\t}'))
				.length,
			'a local the loop declares'
		);
	}

	/** Another closure that writes the local may run between the creation and the call, wherever its text stands. */
	@:pin('guard')
	public function testLocalWrittenByOtherClosureNotFlagged(): Void {
		final cls: String = 'class C {\n\tfunction h(n:Int):Void {}\n\tfunction f():Void {\n\t\tBODY\n\t}\n}';
		Assert.equals(0, violations(cls.replace('BODY', 'var v:Int = 0;\n\t\tfinal set = () -> v = 2;\n\t\tfinal g = () -> h(v);')).length);
	}

	/** A local RECEIVER takes the same proof as an argument: written only before the lambda it converts, written after it it does not. */
	@:pin('control')
	@:killer('M-BIND-RECEIVER-WRITES-IGNORED')
	public function testReceiverWrittenOnlyBeforeFlaggedAndFixed(): Void {
		final cls: String =
			'class Obj {\n\tpublic function m(x:Int):Void {}\n}\nclass C {\n\tfunction f(a:Obj, b:Obj):Void {\n\t\tBODY\n\t}\n}';
		final before: String = cls.replace('BODY', 'var o:Obj = a;\n\t\to = b;\n\t\tfinal g = () -> o.m(1);');
		Assert.equals(1, violations(before).length);
		final edits: Array<{ span: Span, text: String }> = CheckFixture.edits(new PreferBind(), before);
		Assert.equals(1, edits.length);
		Assert.equals('o.m.bind(1)', edits[0].text);
		Assert.equals(
			0, violations(cls.replace('BODY', 'var o:Obj = a;\n\t\tfinal g = () -> o.m(1);\n\t\to = b;')).length, 'a write after'
		);
	}

	/** A callee declaring a parameter the call leaves out keeps it in its function type, so `bind` is not the same callback. */
	@:pin('control')
	@:killer('M-BIND-ARITY')
	public function testCalleeWithUnpassedParameterNotFlagged(): Void {
		final cls: String =
			'class C {\n\tfunction h(a:Int, ?b:Int, c:Int = 0):Int return a;\n\tfunction f():Void {\n\t\tfinal g = () -> h(1);\n\t}\n}';
		Assert.equals(0, violations(cls).length);
		Assert.equals(1, violations(cls.replace('h(1)', 'h(1, 2, 3)')).length);
	}

	/** A local function declaring a parameter the call leaves out keeps it in its function type, as a method does. */
	@:pin('control')
	@:killer('M-BIND-ARITY-LOCAL')
	public function testLocalFunctionWithUnpassedParameterNotFlagged(): Void {
		final cls: String =
			'class C {\n\tfunction f():Void {\n\t\tfunction h(a:Int, ?b:Int):Int return a;\n\t\tfinal g = () -> h(1);\n\t}\n}';
		Assert.equals(0, violations(cls).length);
		Assert.equals(1, violations(cls.replace('h(1)', 'h(1, 2)')).length);
	}

	/** The finding count of `lambda` as the initialiser of a local in a type declaring `edit`, `plain` and the strings it reads. */
	private function flagged(lambda: String): Int {
		return violations(callees().replace('LAMBDA', lambda)).length;
	}

	/** The text the fix writes over `lambda` in the same type. */
	private function fixed(lambda: String): String {
		return CheckFixture.edits(new PreferBind(), callees().replace('LAMBDA', lambda))[0].text;
	}

	private function callees(): String {
		return 'class C {\n\tfunction edit(m:Int, a:String, b:String, ?t:String):String return a;\n'
			+ '\tfunction plain(m:Int, a:String, b:String, t:String):String return a;\n'
			+ '\tfunction dflt(m:Int, a:String, t:Int = 3):String return a;\n\tfunction f(b:String):Void {\n\t\tfinal g = LAMBDA;\n\t}\n}';
	}

	private function violations(src: String): Array<Violation> {
		return CheckFixture.violations(new PreferBind(), src);
	}

}
