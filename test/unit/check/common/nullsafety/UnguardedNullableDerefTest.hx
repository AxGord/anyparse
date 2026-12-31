package unit.check.common.nullsafety;

import anyparse.check.Severity;
import anyparse.check.common.nullsafety.UnguardedNullableDeref;

using StringTools;

/**
 * The `unguarded-nullable-deref` check (mechanism A): a local bound from a nullable
 * source (`map[key]`, `Array` / `List` `pop` / `shift`, a `Null<T>`-returning call)
 * and dereferenced with no null check on the path is flagged `Warning`. The
 * flow-sensitive sibling of the point-wise `possible-null-dereference` — it catches
 * the binding-then-use `var u = m[k]; ...; u.f` that the point-wise check is blind to,
 * while a guard (`if (u != null)`, early return, `&&`, non-null reassignment, `??=`)
 * narrows the fact away. A non-nullable source, a direct-expression receiver, a plain param, and a
 * multi-binding declaration are safe misses. A closure body is not one: it is its own analysis
 * unit, so a binding made and dereferenced inside a callback is flagged there, while a name the
 * callback merely captures gets no facts at all.
 */
class UnguardedNullableDerefTest extends Test {

	/**
	 * A stand-in for the standard library's `Reflect`, so the fixture below reaches the seed it
	 * is about.
	 *
	 * `Reflect.copy` is seeded through `NullableSource.crossFileReturnCallSource`, which needs
	 * the INDEX to hold a type of that name whose member returns a `Null<T>`. A one-file probe
	 * never reaches that arc at all, so a fixture written as one passes whatever the exclusion
	 * list says — it survived `M-NULLABLE-FLOW-EXCLUDE-NONE` while its `Array.pop`
	 * neighbours died. `other` is the same signature under a name the list does not carry, and
	 * it is what makes the pair discriminate.
	 */
	private static final REFLECT: { file: String, source: String } = {
		file: 'Reflect.hx',
		source: 'class Reflect { public static function copy<T>(o:Null<T>):Null<T> return o;'
			+ ' public static function other<T>(o:Null<T>):Null<T> return o; }'
	};

	public function testMapBindingFieldFlagged(): Void {
		final vs: Array<Violation> = violations('class C { function f(m:Map<String,Int>) { var u = m[k]; g(); u.foo; } function g() {} }');
		Assert.equals(1, vs.length);
		Assert.equals('unguarded-nullable-deref', vs[0].rule);
		Assert.equals(Severity.Warning, vs[0].severity);
	}

	public function testArrayPopBindingNotFlagged(): Void {
		// Array.pop / shift, List.pop / first / last are excluded from the flow seed:
		// their dominant `while (c.length > 0) c.pop()` idiom is length-guarded, a guard
		// flow cannot model, so seeding them would be a systematic false positive. The
		// point-wise `possible-null-dereference` still flags them at `Info`.
		Assert.equals(0, violations('class C { function f(arr:Array<Int>) { var u = arr.pop(); u.bar(); } }').length);
	}

	public function testLengthGuardedPopNotFlagged(): Void {
		Assert.equals(
			0, violations('class C { function f(arr:Array<Int>) { while (arr.length > 0) { var u = arr.pop(); u.foo; } } }').length
		);
	}

	public function testMapGetBindingFlagged(): Void {
		Assert.equals(1, violations('class C { function f(m:Map<String,Foo>) { var u = m.get(k); u.bar(); } }').length);
	}

	/**
	 * The seed through the chain resolver: the bound expression's receiver is a field PATH, which
	 * carries no annotation, so `declaredTypes` cannot name it and only
	 * `CheckScan.typeNominalResolver` reaches the `Map`. Real shape — `pony`'s
	 * `ReusableBitmapData.getPowTwo` binds `_instance._cache[width]` exactly this way.
	 */
	@:pin('control')
	@:killer('M-NULLABLE-NO-CHAIN')
	public function testFieldPathMapSeedFlagged(): Void {
		Assert.equals(
			1,
			violations('class C { var cache:Map<String,Int>; function f(o:C) { final v = o.cache[k]; g(); v.foo(); } function g() {} }')
				.length
		);
	}

	public function testCrossFileInstanceReturnFlagged(): Void {
		Assert.equals(
			1,
			violationsFiles([
				{ file: 'Helper.hx', source: 'class Helper { public function findUser(s:String):Null<Foo> return null; }' },
				{ file: 'Caller.hx', source: 'class Caller { function f(h:Helper) { var u = h.findUser(k); u.name; } }' }
			]).length
		);
	}

	public function testCrossFileStaticReturnFlagged(): Void {
		Assert.equals(
			1,
			violationsFiles([
				{ file: 'Helper.hx', source: 'class Helper { public static function make():Null<Foo> return null; }' },
				{ file: 'Caller.hx', source: 'class Caller { function g() { var u = Helper.make(); u.name; } }' }
			]).length
		);
	}

	public function testCrossFileNonNullReturnNotFlagged(): Void {
		Assert.equals(
			0,
			violationsFiles([
				{ file: 'Helper.hx', source: 'class Helper { public function plain():Foo return null; }' },
				{ file: 'Caller.hx', source: 'class Caller { function f(h:Helper) { var u = h.plain(); u.name; } }' }
			]).length
		);
	}

	public function testCrossFileAmbiguousReturnNotFlagged(): Void {
		Assert.equals(
			0,
			violationsFiles([
				{ file: 'A.hx', source: 'class Helper { public function findUser(s:String):Null<Foo> return null; }' },
				{ file: 'B.hx', source: 'class Helper { public function findUser(s:String):Foo return null; }' },
				{ file: 'Caller.hx', source: 'class Caller { function f(h:Helper) { var u = h.findUser(k); u.name; } }' }
			]).length
		);
	}

	public function testInferredLocalNotMisresolvedAsType(): Void {
		// A bound local whose type is inferred (unannotated `var Box = new Safe()`) must NOT be
		// reinterpreted as a same-named indexed class — the static-fallback collision (R1).
		Assert.equals(
			0,
			violationsFiles([
				{ file: 'Box.hx', source: 'class Box { public function get():Null<Foo> return null; }' },
				{
					file: 'Main.hx',
					source: 'class Safe { public function get():Foo return null; } class Main { function run() {'
					+ ' var Box = new Safe(); var v = Box.get(); v.name; } }'
				}
			]).length
		);
	}

	public function testSwitchNullCaseThenWildcardNotFlagged(): Void {
		Assert.equals(
			0,
			violations('class C { function f(m:Map<String,Foo>) { var u = m[k]; switch (u) { case null: return; case _: u.foo; } } }')
				.length
		);
	}

	public function testSwitchNullCaseNonExitingNotFlagged(): Void {
		Assert.equals(
			0,
			violations('class C { function f(m:Map<String,Foo>) { var u = m[k]; switch (u) { case null: trace(0); case _: u.foo; } } }')
				.length
		);
	}

	public function testCaseGuardNarrowsNotFlagged(): Void {
		Assert.equals(
			0,
			violations('class C { function f(m:Map<String,Foo>, x:Int) { var u = m[k]; switch (x) { case _ if (u != null): u.foo; } } }')
				.length
		);
	}

	public function testNullAssertionNarrowsNotFlagged(): Void {
		Assert.equals(0, violations('class C { function f(m:Map<String,Foo>) { var u = m[k]; Assert.notNull(u); u.foo; } }').length);
	}

	public function testSwitchNoNullCaseFlagged(): Void {
		Assert.equals(1, violations('class C { function f(m:Map<String,Foo>) { var u = m[k]; switch (u) { case _: u.foo; } } }').length);
	}

	public function testNullReturnBindingFlagged(): Void {
		Assert.equals(
			1,
			violations('class C { function findUser(s:String):Null<Foo> { return null; } function g() { var u = findUser("x"); u.baz; } }')
				.length
		);
	}

	public function testForceNavFlagged(): Void {
		Assert.equals(1, violations('class C { function f(m:Map<String,Foo>) { var u = m[k]; u!.foo; } }').length);
	}

	public function testIndexDerefFlagged(): Void {
		Assert.equals(1, violations('class C { function f(m:Map<String,Foo>) { var u = m[k]; u[0]; } }').length);
	}

	public function testBareCallFlagged(): Void {
		Assert.equals(
			1,
			violations('class C { function findUser(s:String):Null<Foo> { return null; } function g() { var u = findUser("x"); u(); } }')
				.length
		);
	}

	public function testReassignBindingFlagged(): Void {
		Assert.equals(1, violations('class C { function f(m:Map<String,Int>) { var u = 0; u = m[k]; u.foo; } }').length);
	}

	public function testGuardedNotFlagged(): Void {
		Assert.equals(0, violations('class C { function f(m:Map<String,Int>) { var u = m[k]; if (u != null) u.foo; } }').length);
	}

	public function testEarlyReturnNotFlagged(): Void {
		Assert.equals(0, violations('class C { function f(m:Map<String,Int>) { var u = m[k]; if (u == null) return; u.foo; } }').length);
	}

	public function testShortCircuitNotFlagged(): Void {
		Assert.equals(0, violations('class C { function f(m:Map<String,Int>) { var u = m[k]; var ok = u != null && u.foo > 0; } }').length);
	}

	public function testReassignNonNullNotFlagged(): Void {
		Assert.equals(0, violations('class C { function f(m:Map<String,Foo>) { var u = m[k]; u = new Foo(); u.foo; } }').length);
	}

	public function testNullCoalesceAssignNotFlagged(): Void {
		Assert.equals(0, violations('class C { function f(m:Map<String,Foo>) { var u = m[k]; u ??= new Foo(); u.foo; } }').length);
	}

	public function testArrayIndexBindingNotFlagged(): Void {
		Assert.equals(0, violations('class C { function f(arr:Array<Int>) { var u = arr[i]; u.foo; } }').length);
	}

	public function testNonNullReturnBindingNotFlagged(): Void {
		Assert.equals(
			0, violations('class C { function getFoo():Foo { return null; } function g() { var u = getFoo(); u.bar(); } }').length
		);
	}

	public function testReassignUnknownNotFlagged(): Void {
		Assert.equals(
			0,
			violations(
				'class C { function f(m:Map<String,Int>) { var u = m[k]; u = compute(); u.foo; } function compute() { return null; } }'
			).length
		);
	}

	public function testDerefInClosureNotFlagged(): Void {
		Assert.equals(
			0, violations('class C { function f(m:Map<String,Foo>) { var u = m[k]; var g = function() { return u.foo; }; } }').length
		);
	}

	public function testDirectExprReceiverNotFlagged(): Void {
		Assert.equals(0, violations('class C { function f(m:Map<String,Int>) { m[k].foo; } }').length);
	}

	public function testMultiBindingNotFlagged(): Void {
		Assert.equals(0, violations('class C { function f(m:Map<String,Int>) { var u = m[k], v = 1; u.foo; } }').length);
	}

	public function testParamNotFlagged(): Void {
		Assert.equals(0, violations('class C { function f(u:Foo) { u.foo; } }').length);
	}

	public function testFixReturnsEmpty(): Void {
		final src: String = 'class C { function f(m:Map<String,Int>) { var u = m[k]; u.foo; } }';
		final check: UnguardedNullableDeref = new UnguardedNullableDeref();
		Assert.equals(0, CheckFixture.edits(check, src).length);
	}

	public function testRegisteredInBuiltins(): Void {
		CheckFixture.assertRegistered('unguarded-nullable-deref');
	}

	public function testSkipParseNoCrash(): Void {
		Assert.equals(0, violations('class Bad { function f() { ').length);
	}

	public function testExistsGuardSuppressed(): Void {
		// A `var u = m[k]` inside `if (m.exists(k))` is proven present — not seeded MaybeNull (feature 3).
		Assert.equals(
			0, violations('class C { function f(m:Map<String,Foo>, k:String) { if (m.exists(k)) { var u = m[k]; u.foo; } } }').length
		);
	}

	public function testExistsGuardKeyRewrittenFlagged(): Void {
		// Rewriting the key between the guard and the binding invalidates the present fact.
		Assert.equals(
			1,
			violations(
				'class C { function f(m:Map<String,Foo>, k:String) { if (m.exists(k)) { k = other(); var u = m[k]; u.foo; } } '
				+ 'function other():String return ""; }'
			).length
		);
	}

	public function testExistsGuardMapRewrittenFlagged(): Void {
		// Rewriting the map between the guard and the binding invalidates the present fact.
		Assert.equals(
			1,
			violations(
				'class C { function f(m:Map<String,Foo>, k:String) { if (m.exists(k)) { m = other(); var u = m[k]; u.foo; } } '
				+ 'function other():Map<String,Foo> return null; }'
			).length
		);
	}

	public function testExistsGuardWrongKeyFlagged(): Void {
		// The guard proves `k` present, not `k2` — a different-key binding is still seeded.
		Assert.equals(
			1,
			violations('class C { function f(m:Map<String,Foo>, k:String, k2:String) { if (m.exists(k)) { var u = m[k2]; u.foo; } } }')
				.length
		);
	}

	public function testExistsGuardWrongMapFlagged(): Void {
		// The guard proves membership in `m`, not `m2` — a different-map binding is still seeded.
		Assert.equals(
			1,
			violations(
				'class C { function f(m:Map<String,Foo>, m2:Map<String,Foo>, k:String) { if (m.exists(k)) { var u = m2[k]; u.foo; } } }'
			).length
		);
	}

	// --- Relational assert narrowing (feature 1): Assert.isTrue(u != null) / Assert.isFalse(u == null) ---

	public function testAssertIsTrueBareNarrowsNotFlagged(): Void {
		// The truth-asserted `u != null` clears u's MaybeNull fact (maybe-only) — sibling of Assert.notNull.
		Assert.equals(0, violations('class C { function f(m:Map<String,Foo>) { var u = m[k]; Assert.isTrue(u != null); u.foo; } }').length);
	}

	public function testAssertIsFalseBareNarrowsNotFlagged(): Void {
		// `Assert.isFalse(u == null)` proves u non-null on the false outcome (the else-arm polarity).
		Assert.equals(
			0, violations('class C { function f(m:Map<String,Foo>) { var u = m[k]; Assert.isFalse(u == null); u.foo; } }').length
		);
	}

	public function testAssertIsTrueParenNarrowsNotFlagged(): Void {
		Assert.equals(
			0, violations('class C { function f(m:Map<String,Foo>) { var u = m[k]; Assert.isTrue((u != null)); u.foo; } }').length
		);
	}

	public function testAssertIsTrueNotWrapNarrowsNotFlagged(): Void {
		// `!(u == null)` = `u != null` via the De-Morgan `!` unwind in collectNarrow.
		Assert.equals(
			0, violations('class C { function f(m:Map<String,Foo>) { var u = m[k]; Assert.isTrue(!(u == null)); u.foo; } }').length
		);
	}

	public function testAssertUnknownMethodStillFlagged(): Void {
		// A method NOT in assertTrueCalls/assertFalseCalls narrows nothing (method-name gate).
		Assert.equals(1, violations('class C { function f(m:Map<String,Foo>) { var u = m[k]; Assert.thing(u != null); u.foo; } }').length);
	}

	public function testAssertIsTrueWrongPolarityStillFlagged(): Void {
		// `Assert.isTrue(u == null)` proves u IS null, not non-null — narrows nothing on the truth path.
		Assert.equals(1, violations('class C { function f(m:Map<String,Foo>) { var u = m[k]; Assert.isTrue(u == null); u.foo; } }').length);
	}

	public function testAssertIsFalseWrongPolarityStillFlagged(): Void {
		// `Assert.isFalse(u != null)` proves u IS null — narrows nothing.
		Assert.equals(
			1, violations('class C { function f(m:Map<String,Foo>) { var u = m[k]; Assert.isFalse(u != null); u.foo; } }').length
		);
	}

	public function testAssertIsTrueOrDisjunctStillFlagged(): Void {
		// A disjunction (`x || u != null`) in a truth assert proves no single operand — narrows nothing.
		Assert.equals(
			1,
			violations('class C { function f(m:Map<String,Foo>, x:Bool) { var u = m[k]; Assert.isTrue(x || u != null); u.foo; } }').length
		);
	}

	public function testAssertIsTrueReassignedStillFlagged(): Void {
		// A write after the assert re-seeds the nullable-source fact.
		Assert.equals(
			1, violations('class C { function f(m:Map<String,Foo>) { var u = m[k]; Assert.isTrue(u != null); u = m[k2]; u.foo; } }').length
		);
	}

	public function testAssertIsTrueInClosureNotLeaked(): Void {
		// An assert inside a nested function value never narrows the outer local.
		Assert.equals(
			1,
			violations(
				'class C { function f(m:Map<String,Foo>) { var u = m[k]; var g = function() {'
				+ ' Assert.isTrue(u != null); return 0; }; u.foo; } }'
			).length
		);
	}

	public function testAssertIsTrueInTryNotLeakedToCatch(): Void {
		// The throw may fire before the assert, so its narrowing must not reach the catch clause.
		Assert.equals(
			1,
			violations(
				'class C { function f(m:Map<String,Foo>) { var u = m[k]; try { Assert.isTrue(u != null); } catch (e:Dynamic) { u.foo; } } }'
			).length
		);
	}

	public function testAssertIsTrueShadowConfined(): Void {
		// A shadow local's assert (`w`) narrows only w — the outer u, never asserted, stays flagged.
		Assert.equals(
			1,
			violations(
				'class C { function f(m:Map<String,Foo>) { var u = m[k]; { var w = m[k2]; Assert.isTrue(w != null); w.foo; } u.foo; } }'
			).length
		);
	}

	/**
	 * A lambda body is its own analysis unit, so this check — like every consumer of
	 * `NullFlow.analyze` — now sees inside one. It saw nothing there before: the flow walk refuses
	 * to carry the enclosing state into a function value (it may run at any later time), and
	 * `forEachFunctionUnit` named no lambda kind, so no lambda body was ever visited by anybody.
	 * The binding, the deref and the guard are all INSIDE the lambda here, which is what makes
	 * the fact sound: nothing about the enclosing unit is assumed. Both halves are asserted TOGETHER
	 * against ONE fixture — the unguarded binding is reported BY NAME and its guarded sibling in the
	 * same lambda is not — so neither "the lambda is not a unit" (0 findings) nor "the guard stopped
	 * narrowing inside one" (2) can satisfy it.
	 */
	public function testNullableBindingInsideLambdaFlagged(): Void {
		final src: String = 'class C { function f(m:Map<String,Foo>, a:Array<String>) { a.map(k -> { var u1 = m[k]; u1.foo;'
			+ ' var u2 = m[k]; if (u2 != null) u2.foo; return k; }); } }';
		final vs: Array<Violation> = violations(src);
		Assert.equals(1, vs.length);
		Assert.equals('unguarded-nullable-deref', vs[0].rule);
		final span: Null<Span> = vs[0].span;
		Assert.equals('u1.foo', span == null ? 'no span' : src.substring(span.from, span.to));
	}

	/**
	 * A `?.` guard narrows its ROOT: `u?.b != null` cannot be true with a null `u`, because `?.`
	 * short-circuits the whole remaining chain to null. Live site — a client
	 * file writes exactly this and was reported until the arm below existed.
	 */
	@:pin('control')
	@:killer('M-SAFENAV-NO-NARROW')
	public function testSafeNavGuardNarrowsRoot(): Void {
		Assert.equals(0, violations('class C { function f(m:Map<String,Foo>) { var u = m[k]; if (u?.b != null) u.b.c(); } }').length);
	}

	/** The call spelling of the same chain — `u?.b()` is null whenever `u` is, so the guard proves the same thing. */
	public function testSafeNavCallGuardNarrowsRoot(): Void {
		Assert.equals(0, violations('class C { function f(m:Map<String,Foo>) { var u = m[k]; if (u?.b() != null) u.d(); } }').length);
	}

	/** `u?.b == null` proves NOTHING about `u` — the member may be null on a perfectly non-null receiver. */
	public function testSafeNavNullTestDoesNotNarrow(): Void {
		Assert.equals(1, violations('class C { function f(m:Map<String,Foo>) { var u = m[k]; if (u?.b == null) u.b.c(); } }').length);
	}

	/**
	 * The negations, both directions: `!(u?.b == null)` is the guard, `!(u?.b != null)` is its
	 * opposite. `collectNarrow` decides by the SLOT it is filling, not by the operator it matched,
	 * and this pair is what tells the two apart — an implementation keyed on the operator gets both
	 * of these backwards while every un-negated fixture above stays green.
	 */
	public function testNegatedSafeNavGuardsKeepTheirPolarity(): Void {
		Assert.equals(0, violations('class C { function f(m:Map<String,Foo>) { var u = m[k]; if (!(u?.b == null)) u.d(); } }').length);
		Assert.equals(1, violations('class C { function f(m:Map<String,Foo>) { var u = m[k]; if (!(u?.b != null)) u.d(); } }').length);
	}

	/**
	 * The step directly off the root must be the SAFE one. With a null `u`, `u.b?.c != null`
	 * THROWS rather than evaluating to null, so reading it as evidence would be the "it did not
	 * crash, therefore it was non-null" argument — and the crash is what this check reports. Two
	 * findings: the condition's own `u.b`, and the unnarrowed `u.d()` after it.
	 */
	public function testUnsafeFirstStepDoesNotNarrow(): Void {
		Assert.equals(2, violations('class C { function f(m:Map<String,Foo>) { var u = m[k]; if (u.b?.c != null) u.d(); } }').length);
	}

	/**
	 * `Reflect.copy` is excluded for a DIFFERENT reason from the collection accessors above,
	 * and it is a NAME in the list rather than a rule because no rule can derive it.
	 *
	 * Its signature is `Reflect.copy<T>(o: Null<T>): Null<T>` — identity-nullable by
	 * SEMANTICS — and parametricity admits `function f<T>(x: Null<T>): Null<T> return null;`
	 * with exactly that type, so nothing over the signature separates the two. The sound
	 * alternative, `TypeResolver.isProvablyNonNull`, needs `@:nullSafety` active at both ends
	 * and moves NONE of the real sites this exclusion moves: `opt.<field> = …` writes
	 * after `Reflect.copy(HaxeFormat.instance.defaultWriteOptions)` in this project and
	 * `s.<field> = …` writes in `pony/pixi/PixiExtends.hx`, whose arguments are a non-null
	 * field and a required parameter.
	 *
	 * The `Map` twin is the must-not-fire half: a call that really can answer null still
	 * seeds, so the exclusion is a name and not a hole in the seed.
	 */
	@:pin('control')
	@:killer('M-NULLABLE-FLOW-EXCLUDE-NONE')
	public function testReflectCopyBindingNotFlagged(): Void {
		Assert.equals(
			0,
			violationsFiles([
				REFLECT,
				{ file: 'C.hx', source: 'class C { function f(o:Foo) { var s = Reflect.copy(o); s.fill = 1; } }' }
			]).length,
			'an identity-nullable copy of a non-null value does not seed the flow'
		);
		Assert.equals(
			1,
			violationsFiles([
				REFLECT,
				{ file: 'C.hx', source: 'class C { function f(o:Foo) { var s = Reflect.other(o); s.fill = 1; } }' }
			]).length,
			'while the same-shaped neighbour the list does not name still does'
		);
	}

	/**
	 * The exists-guard widened: an EARLY-RETURN test, and a key that is a field path
	 * rather than a plain ident. The real site is
	 * `pony/src/pony/ui/touch/starling/touchManager/touchInputs/StarlingTouchInputVisualized.hx:69`,
	 * which this rule reported twice until the guard reached both shapes. The control asserts
	 * the same binding IS seeded without the guard, so neither half is vacuous.
	 */
	@:pin('control')
	@:killer('M-EXISTS-GUARD-BLIND')
	public function testExistsGuardEarlyReturnPathKeySuppressed(): Void {
		Assert.equals(
			1, violations('class C { function f(m:Map<String,Foo>, t:Foo) { var u = m[t.id]; u.foo; } }').length,
			'the unguarded binding is seeded MaybeNull'
		);
		Assert.equals(
			0,
			violations('class C { function f(m:Map<String,Foo>, t:Foo) { if (!m.exists(t.id)) return; var u = m[t.id]; u.foo; } }').length,
			'the early-return exists-guard on a field-path key proves it present'
		);
	}

	/** A guard on a DIFFERENT field path proves nothing about this one. */
	public function testExistsGuardWrongPathKeyFlagged(): Void {
		Assert.equals(
			1,
			violations('class C { function f(m:Map<String,Foo>, t:Foo) { if (!m.exists(t.other)) return; var u = m[t.id]; u.foo; } }')
				.length
		);
	}

	// --- The DECLARATION-side seed: a local whose written annotation is `Null<T>` ---

	/**
	 * A local DECLARED `Null<T>` is seeded `MaybeNull` even when nothing in its initializer says
	 * so — the real site is `pony/src/pony/heaps/ui/gui/TextWithSplitter.hx:79`, `final e:
	 * Null<FontChar> = font.getChar(cc); e.getKerningOffset(...)`. The control drops the
	 * annotation and nothing else, so the pin cannot pass on the initializer alone.
	 */
	@:pin('control')
	@:killer('M-DECL-NULLABLE-BLIND')
	public function testDeclaredNullableLocalFlagged(): Void {
		Assert.equals(
			1, violations('class C { function f(t:Tex) { final e: Null<Char> = t.getChar(1); e.width; } }').length,
			'the written Null<Char> is the whole evidence'
		);
		Assert.equals(
			0, violations('class C { function f(t:Tex) { final e = t.getChar(1); e.width; } }').length,
			'without the annotation the same initializer says nothing'
		);
	}

	/** A `Null<T>` local under an `if (e != null)` arm, and after an early `if (e == null) return;`, is narrowed. */
	public function testDeclaredNullableGuardedNotFlagged(): Void {
		Assert.equals(
			0, violations('class C { function f(t:Tex) { final e: Null<Char> = t.getChar(1); if (e != null) e.width; } }').length
		);
		Assert.equals(
			0, violations('class C { function f(t:Tex) { final e: Null<Char> = t.getChar(1); if (e == null) return; e.width; } }').length
		);
	}

	/**
	 * A PARAMETER declared `Null<T>` is NOT seeded from its annotation: nullability there is a
	 * contract with callers this walk cannot see, and the dominant idiom is an argument valid
	 * under a mode a companion argument establishes. Over two real trees, seeding
	 * parameters added findings nearly all of which were that one shape.
	 */
	public function testDeclaredNullableParamNotFlagged(): Void {
		Assert.equals(0, violations('class C { function f(e: Null<Char>) { e.width; } }').length);
	}

	/**
	 * The declaration seed must not undo the `m.exists(k)` guard: a map read the guard proves
	 * present stays silent even though the binding it feeds is written `Null<V>`. The control is
	 * the same declaration without the guard, so the suppression half is not vacuous.
	 */
	@:pin('control')
	@:killer('M-DECL-NULLABLE-OVERRIDES-EXISTS')
	public function testDeclaredNullableUnderExistsGuardNotFlagged(): Void {
		Assert.equals(
			0,
			violations('class C { function f(m:Map<String,Foo>, k:String) { if (m.exists(k)) { final u: Null<Foo> = m[k]; u.foo; } } }')
				.length,
			'the exists-guard verdict on the initializer wins over the annotation'
		);
		Assert.equals(
			1, violations('class C { function f(m:Map<String,Foo>, k:String) { final u: Null<Foo> = m[k]; u.foo; } }').length,
			'without the guard the same declaration is seeded'
		);
	}

	/** A write of an unknown value clears the seed — the annotation is evidence about the BINDING, not about every later value. */
	public function testDeclaredNullableRewrittenNotFlagged(): Void {
		Assert.equals(0, violations('class C { function f(t:Tex) { var e: Null<Char> = t.getChar(1); e = t.other(); e.width; } }').length);
	}

	/**
	 * An EXCLUDED nullable call reaches the flow again once the author annotated the binding
	 * `Null<T>`: `nullableFlowExcludedCalls` covers what the seed INFERS about the dominant
	 * `while (c.length > 0) c.pop()` idiom, not what the author wrote down. Over three real trees
	 * the length-guarded idiom is never written WITH the annotation, while
	 * `final entry: Null<Entry> = entries.first()` dereferenced inside an array literal is
	 * (a client unit test) and is a real NPE. The residual: an annotated
	 * length-guarded `pop` would be a false positive, unmeasured because no tree writes one.
	 */
	public function testDeclaredNullableExcludedCallStillFlagged(): Void {
		Assert.equals(1, violations('class C { function f(arr:Array<Int>) { final u: Null<Int> = arr.pop(); u.foo; } }').length);
	}

	/** A non-`Null` annotation seeds nothing, `Dynamic` included — a deref of an untyped value is not a clear NPE. */
	public function testNonNullableDeclarationNotFlagged(): Void {
		Assert.equals(0, violations('class C { function f(t:Tex) { final e: Char = t.getChar(1); e.width; } }').length);
		Assert.equals(0, violations('class C { function f(t:Tex) { final e: Dynamic = t.getChar(1); e.width; } }').length);
	}

	/**
	 * The annotation is evidence only where the INITIALIZER has none. When the initializer's
	 * own type is resolvable and not nullable, a `Null<T>` on the declaration is a redundant
	 * annotation, not a fact about the value — seeding from it reports a dereference that
	 * cannot be null.
	 */
	@:pin('control')
	@:killer('M-DECL-INIT-NONNULL-BLIND')
	@:killer('M-DECL-INIT-LITERAL-BLIND')
	public function testDeclaredNullableWithProvablyNonNullInitializerNotFlagged(): Void {
		Assert.equals(
			0, violations('class C { function f(flag:Bool, a:Foo, b:Foo) { final p: Null<Foo> = flag ? a : b; p.foo; } }').length,
			'both ternary branches are non-null bindings'
		);
		Assert.equals(
			0, violations('class C { function make():Foo { return null; } function f() { final p: Null<Foo> = make(); p.foo; } }').length,
			'the call declares a non-null return type'
		);
		Assert.equals(
			0, violations('class C { function f(flag:Bool, a:Foo) { final p: Null<Foo> = flag ? a : 0; p.foo; } }').length,
			'a bare literal arm is non-null by kind'
		);
		// The chain resolver types an `Int` literal itself, and an array or object literal by the type its slot expects, so
		// only a literal whose slot names a type the resolver cannot see (a typedef declared elsewhere) is left to the kind gate.
		Assert.equals(
			0, violations('class C { function f(flag:Bool, a:IntList) { final p: Null<IntList> = flag ? a : []; p.length; } }').length,
			'an array-literal arm is non-null by kind — the resolver cannot type `[]` against an unseen typedef'
		);
		Assert.equals(
			0, violations('class C { function f(flag:Bool, a:Point) { final p: Null<Point> = flag ? a : {x: 1}; p.x; } }').length,
			'an object-literal arm is non-null by kind'
		);
		Assert.equals(
			1, violations('class C { function f(t:Tex) { final e: Null<Char> = t.getChar(1); e.width; } }').length,
			'an initializer the resolver cannot type still leaves the annotation as the whole evidence'
		);
	}

	/** A ternary is only as non-null as its WEAKEST arm — one unproven arm leaves the seed standing. */
	@:pin('control')
	@:killer('M-DECL-INIT-TERNARY-ANY-ARM')
	public function testDeclaredNullableTernaryWithANullableArmStillFlagged(): Void {
		Assert.equals(
			1, violations('class C { function f(flag:Bool, a:Foo) { final p: Null<Foo> = flag ? a : null; p.foo; } }').length,
			'a null literal arm is not proof of anything'
		);
		Assert.equals(
			1,
			violations('class C { function f(flag:Bool, a:Foo, t:Tex) { final p: Null<Foo> = flag ? a : t.getChar(1); p.foo; } }').length,
			'an arm the resolver cannot type leaves the ternary unproven'
		);
	}

	/**
	 * A `Null<T>`-declared FIELD read as the initializer keeps the seed. The resolver this check
	 * builds for its receiver lookups peels the `Null<>` wrapper by design, so asking it here
	 * answered `Foo` for a genuinely nullable field and dropped a real seed — the predicate reads
	 * a second resolver in VALUE mode instead.
	 */
	@:pin('control')
	@:killer('M-DECL-INIT-RECEIVER-MODE-NOMINAL')
	public function testDeclaredNullableFromANullableFieldStillFlagged(): Void {
		Assert.equals(
			1,
			violationsFiles([
				{ file: 'Ev.hx', source: 'class Ev { public final itemData:Null<Foo>; public function new() { itemData = null; } }' },
				{ file: 'C.hx', source: 'class C { function f(event:Ev) { final item: Null<Foo> = event.itemData; item.bar; } }' }
			]).length,
			'the field is declared Null<Foo>, so its read proves nothing'
		);
	}

	/**
	 * A call to a NON-NULL PREDICATE guards its argument like `x != null` does: a same-type member
	 * that nothing can replace (`inline`, `static`, `final`) and whose whole body returns a
	 * conjunction with `param != null` (a client file).
	 */
	@:pin('control')
	@:killer('M-NULLFLOW-PREDICATE-BLIND')
	public function testInlinePredicateGuardNotFlagged(): Void {
		for (fn in [
			'private inline function check(i:Null<Item>):Bool {\n\t\treturn i != null && i.id != null;\n\t}',
			'static function check(i:Null<Item>):Bool\n\t\treturn (i != null);',
			'final function check(i:Null<Item>):Bool\n\t\treturn true && i != null;'
		]) {
			Assert.equals(0, violations(predicateFixture(fn, 'if (!check(item)) return;\n\t\titem.id;')).length, fn);
			Assert.equals(0, violations(predicateFixture(fn, 'if (check(item)) item.id;')).length, fn);
		}
	}

	/**
	 * Everything the whitelist does not name stays unguarded: an overridable member, a disjunction, a
	 * body of more than one statement, the wrong polarity, a name something else in the file also
	 * declares, a non-identifier argument, and a call carrying fewer arguments than parameters.
	 */
	@:pin('control')
	@:killer('M-NULLFLOW-PREDICATE-UNCHECKED')
	public function testUnprovenPredicateStillFlagged(): Void {
		final guarded: String = 'if (!check(item)) return;\n\t\titem.id;';
		for (pair in [
			[
				'private function check(i:Null<Item>):Bool {\n\t\treturn i != null;\n\t}',
				guarded
			],
			[
				'inline function check(i:Null<Item>):Bool\n\t\treturn i != null || true;',
				guarded
			],
			[
				'inline function check(i:Null<Item>):Bool {\n\t\ttrace(1);\n\t\treturn i != null;\n\t}',
				guarded
			],
			['dynamic function check(i:Null<Item>):Bool\n\t\treturn i != null;', guarded],
			[
				'inline function check(i:Null<Item>):Bool\n\t\treturn i != null;',
				'if (check(item)) return;\n\t\titem.id;'
			],
			[
				'inline function check(i:Null<Item>):Bool\n\t\treturn i != null;',
				'function check(i:Null<Item>):Bool return true;\n\t\t$guarded'
			],
			[
				'inline function check(i:Null<Item>):Bool\n\t\treturn i != null;',
				'if (!check((item))) return;\n\t\titem.id;'
			],

			[
				'inline function check(?j:Null<Item>, i:Null<Item>):Bool\n\t\treturn i != null;',
				'if (!check(item)) return;\n\t\titem.id;'
			]
		]) Assert.equals(1, violations(predicateFixture(pair[0], pair[1])).length, pair.join(' / '));
	}

	/**
	 * A predicate proves its PARAMETER non-null, and the argument is that parameter only when no
	 * implicit conversion stands between them. An abstract's `@:from` (here turning a null `String`
	 * into a non-null `Name`) or `@:to` (a null `Tag` into a non-null `Item`) makes the call true on a
	 * null argument, so an argument counts only when its binding is written with the parameter's own
	 * type.
	 */
	@:pin('control')
	@:killer('M-NULLFLOW-PREDICATE-TYPE-UNCHECKED')
	public function testPredicateAcrossAConversionStillFlagged(): Void {
		final from: String = 'abstract Name(String) to String {\n\tinline function new(s:String)\n\t\tthis = s;\n\n'
			+ '\t@:from public static function fromMaybe(s:Null<String>):Name\n\t\treturn new Name(s == null ? \'anon\' : s);\n}\n\n'
			+ 'class C {\n\tstatic function valid(n:Null<Name>):Bool\n\t\treturn n != null;\n\n\tfunction f(src:{ v:Null<String> }):Void {'
			+ '\n\t\tfinal s:Null<String> = src.v;\n\t\tif (!valid(s)) return;\n\t\ts.length;\n\t}\n}\n';
		Assert.equals(1, violations(from).length);
		// The control: the same guard over an argument written with the parameter's own type.
		Assert.equals(0, violations(from.replace('final s:Null<String> = src.v;', 'final s:Null<Name> = src.v;')).length);
		final to: String = 'class Item {\n\tpublic var id:Null<Int>;\n}\n\nabstract Tag(String) {\n'
			+ '\t@:to public function toItem():Null<Item>\n\t\treturn new Item();\n}\n\n'
			+ 'class C {\n\tstatic function check(i:Null<Item>):Bool\n\t\treturn i != null;\n\n'
			+ '\tfunction f(src:{ v:Null<Tag> }):Void {\n\t\tfinal t:Null<Tag> = src.v;\n\t\tif (!check(t)) return;\n\t\tt.toItem();\n'
			+ '\t}\n}\n';
		Assert.equals(1, violations(to).length);
		Assert.equals(
			0, violations(to.replace('final t:Null<Tag> = src.v;', 'final t:Null<Item> = src.v;').replace('t.toItem()', 't.id')).length
		);
	}

	/** A label spelled once per `#if` branch may be `case null:`, so the arms after it do not read the subject as maybe null. */
	@:pin('control')
	@:killer('M-NULLFLOW-RAW-LABEL-KEEPS-NULL')
	public function testARawLabelMayConsumeNull(): Void {
		Assert.equals(
			0,
			violations(
				'class C { function f(m:Map<String,Foo>) { var u = m[k]; switch (u) { #if a case null, 1: #else case null: #end return;'
				+ ' case _: u.foo; } } }'
			).length
		);
	}

	/** A `case null:` some build has consumes null for every arm after it: a build without it is a safe miss. */
	@:pin('control')
	@:killer('M-NULLFLOW-REGION-NULL-ARM-IGNORED')
	public function testANullArmOfARegionConsumesNull(): Void {
		Assert.equals(
			0,
			violations(
				'class C { function f(m:Map<String,Foo>) { var u = m[k]; switch (u) { #if a case null: return; #end case _: u.foo; } } }'
			).length
		);
	}

	/** An arm that matches no null leaves the subject maybe null for the arms after it. */
	public function testAnArmWithoutNullLeavesTheSubjectMaybeNull(): Void {
		Assert.equals(
			1,
			violations('class C { function f(m:Map<String,Foo>) { var u = m[k]; switch (u) { case A: return; case _: u.foo; } } }').length
		);
	}

	private function violations(src: String): Array<Violation> {
		return CheckFixture.violations(new UnguardedNullableDeref(), src);
	}

	private function violationsFiles(files: Array<{ file: String, source: String }>): Array<Violation> {
		return CheckFixture.violationsIn(new UnguardedNullableDeref(), files);
	}

	/** A class declaring the predicate `fn` and a method whose `item: Null<Item>` local then runs `use`. */
	private function predicateFixture(fn: String, use: String): String {
		return 'class Item {\n\tpublic var id:Null<Int>;\n}\n\nclass C {\n\t$fn\n\n\tfunction f(src:{ v:Null<Item> }):Void {\n'
			+ '\t\tfinal item:Null<Item> = src.v;\n\t\t$use\n\t}\n}\n';
	}

}
