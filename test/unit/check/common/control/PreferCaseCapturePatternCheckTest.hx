package unit.check.common.control;

import anyparse.check.Check;
import anyparse.check.common.control.PreferCaseCapturePattern;
import anyparse.check.common.control.PreferCaseGuard;
import unit.check.haxe.expressions.RefusingConstructsPlugin;

/**
 * The `prefer-case-capture-pattern` check: a case guard that only compares a binder of the arm's pattern with a constant
 * becomes a capture pattern, or the bare constant when nothing else reads the binder; every guard whose `==` is not the
 * pattern's own equality stays.
 */
@:nullSafety(Strict) class PreferCaseCapturePatternCheckTest extends Test {

	private static inline final TYPES: String = 'enum abstract Kind(Int) {\n\tvar Purchases;\n\tvar Other;\n}\n\n'
		+ 'enum Color {\n\tRed;\n\tGreen;\n}\n\n'
		+ 'enum Item {\n\tVIRTUAL(k:Kind);\n\tPAINT(c:Color);\n\tTINT(c:Null<Color>);\n\tSHADE(?c:Color);\n'
		+ '\tBLEND(?a:Color, b:Color);\n\tNAMED(s:String);\n\tSIZED(f:Float);\n\tMAYBE(k:Null<Kind>);\n\tLOCAL;\n}\n\n';

	/** The body reads the binder, so the capture stays and the guard goes. */
	@:pin('control')
	@:killer('M-CAPTURE-KEPT-NEVER')
	@:killer('M-CAPTURE-SLOT-UNNAMED')
	public function testAReadBinderBecomesACapture(): Void {
		final fixed: String = fixed(sw('case VIRTUAL(type) if (type == Kind.Purchases): names[type] = \'a\';'));
		Assert.isTrue(fixed.indexOf('case VIRTUAL(type = Kind.Purchases): names[type] = \'a\';') != -1, fixed);
	}

	/** Nothing but the guard reads the binder, so the constant takes its place whole. */
	public function testAnUnreadBinderBecomesTheConstant(): Void {
		final fixed: String = fixed(sw('case VIRTUAL(type) if (type == Kind.Purchases): trace(1);'));
		Assert.isTrue(fixed.indexOf('case VIRTUAL(Kind.Purchases): trace(1);') != -1, fixed);
	}

	/** The constant may stand on either side of the `==`. */
	public function testTheConstantMayComeFirst(): Void {
		final fixed: String = fixed(sw('case VIRTUAL(type) if (Kind.Other == type): trace(1);'));
		Assert.isTrue(fixed.indexOf('case VIRTUAL(Kind.Other): trace(1);') != -1, fixed);
	}

	/**
	 * An enum constructor without arguments moves into a slot admitting null, by its type or as an optional parameter.
	 */
	@:pin('control')
	@:killer('M-CAPTURE-CONSTRUCTOR-REFUSED')
	@:killer('M-CAPTURE-OPTIONAL-SLOT')
	public function testAnArglessEnumConstructorMovesIntoThePattern(): Void {
		final nullable: String = fixed(sw('case TINT(c) if (c == Color.Red): trace(c);'));
		Assert.isTrue(nullable.indexOf('case TINT(c = Color.Red): trace(c);') != -1, nullable);
		final optional: String = fixed(sw('case SHADE(c) if (c == Color.Red): trace(1);'));
		Assert.isTrue(optional.indexOf('case SHADE(Color.Red): trace(1);') != -1, optional);
	}

	/** A literal of the slot's own type is a pattern too. */
	public function testALiteralOfTheSlotTypeMovesIntoThePattern(): Void {
		final fixed: String = fixed(sw('case NAMED(s) if (s == \'x\'): trace(1);'));
		Assert.isTrue(fixed.indexOf('case NAMED(\'x\'): trace(1);') != -1, fixed);
	}

	/** The fix leaves nothing to report and nothing to fix again. */
	public function testTheFixIsAFixedPoint(): Void {
		final once: String = fixed(sw('case VIRTUAL(type) if (type == Kind.Purchases): names[type] = \'a\';'));
		Assert.equals(0, violations(once).length);
		Assert.equals(once, fixed(once));
	}

	@:pin('guard')
	public function testAGuardWithAnotherConjunctStays(): Void {
		Assert.equals(0, violations(sw('case VIRTUAL(type) if (type == Kind.Purchases && names.exists(type)): trace(1);')).length);
	}

	@:pin('guard')
	public function testANonConstantSideStays(): Void {
		Assert.equals(0, violations(sw('case VIRTUAL(type) if (type == other): trace(1);')).length);
	}

	/** A static field that is not inline is no pattern constant, whatever its type. */
	@:pin('control')
	@:killer('M-CAPTURE-ARGLESS-ANY')
	public function testAFieldThatIsNoPatternConstantStays(): Void {
		final source: String = 'class Slot {\n\tpublic static var DEFAULT: Slot = new Slot();\n\n\tpublic function new() {}\n}\n\n'
			+ 'enum Held {\n\tHELD(s:Null<Slot>);\n}\n\nclass C {\n\tfunction f(h:Held):Void {\n\t\tswitch h {\n'
			+ '\t\t\tcase HELD(s) if (s == Slot.DEFAULT): trace(s);\n\t\t\tcase _:\n\t\t}\n\t}\n}\n';
		Assert.equals(0, violations(source).length);
	}

	/** Another type's field spelled as a constructor of the slot's enum holds whatever that type gave it. */
	public function testAFieldOfAnotherTypeNamedLikeAConstructorStays(): Void {
		final palette: String = 'class Palette {\n\tpublic static final Red: Color = Color.Green;\n}\n\n';
		Assert.equals(0, violations(palette + sw('case TINT(c) if (c == Palette.Red): trace(c);')).length);
	}

	@:pin('guard')
	public function testABinderOfAnotherScopeStays(): Void {
		Assert.equals(0, violations(sw('case VIRTUAL(type) if (other == Kind.Purchases): trace(type);')).length);
	}

	/** An enum abstract declaring its own `==` compares otherwise than its pattern matches. */
	@:pin('control')
	@:killer('M-CAPTURE-OVERLOADED-EQ')
	public function testAnAbstractWithItsOwnEqualityStays(): Void {
		final source: String = 'enum abstract Op(Int) {\n\tvar A = 1;\n\tvar B = 2;\n\n'
			+ '\t@:op(A == B) static function same(a: Op, b: Op): Bool return true;\n}\n\nenum Held {\n\tHELD(o:Op);\n}\n\nclass C {\n'
			+ '\tfunction f(h:Held):Void {\n\t\tswitch h {\n\t\t\tcase HELD(o) if (o == Op.A): trace(o);\n\t\t\tcase _:\n\t\t}\n\t}\n}\n';
		Assert.equals(0, violations(source).length);
	}

	/** A real-typed slot keeps its guard, literal of either numeric type alike. */
	@:pin('control')
	@:killer('M-CAPTURE-REAL-ADMITTED')
	public function testARealSlotStays(): Void {
		Assert.equals(0, violations(sw('case SIZED(f) if (f == 1.5): trace(f);')).length);
		Assert.equals(0, violations(sw('case SIZED(f) if (f == 1): trace(f);')).length);
	}

	@:pin('guard')
	public function testACommentInTheLabelStays(): Void {
		Assert.equals(0, violations(sw('case VIRTUAL(type) /* why */ if (type == Kind.Purchases): trace(type);')).length);
	}

	/** Both rules run to a fixed point over a file holding each one's shape, and neither undoes the other. */
	@:pin('guard')
	public function testItAndPreferCaseGuardReachAFixedPointTogether(): Void {
		final source: String = '${TYPES}class C {\n\tfunction f(it:Item, s:String, b:Bool, names:Map<Kind, String>):Void {\n'
			+ '\t\tswitch it {\n\t\t\tcase VIRTUAL(type) if (type == Kind.Purchases): names[type] = \'a\';\n'
			+ '\t\t\tcase VIRTUAL(t) if (t == Kind.Other): if (b) trace(1);\n\t\t\tcase _:\n\t\t}\n'
			+ '\t\tswitch s {\n\t\t\tcase "a": if (b) trace(2);\n\t\t\tcase "b": trace(3);\n\t\t}\n\t}\n}\n';
		final rules: Array<Check> = [new PreferCaseCapturePattern(), new PreferCaseGuard()];
		var current: String = source;
		var passes: Int = 0;
		var moved: Bool = true;
		while (moved && passes < 4) {
			moved = false;
			for (rule in rules) {
				final next: String = CheckFixture.fixedSource(rule, current);
				if (next != current) moved = true;
				current = next;
			}
			passes++;
		}
		Assert.isFalse(moved, 'the two fixes keep rewriting each other:\n$current');
		Assert.isTrue(current.indexOf('case VIRTUAL(type = Kind.Purchases): names[type] = \'a\';') != -1, current);
		Assert.isTrue(current.indexOf('case VIRTUAL(Kind.Other): if (b) trace(1);') != -1, current);
		Assert.isTrue(current.indexOf('case "a" if (b): trace(2);') != -1, current);
	}

	/** A grammar that builds no capture gets no edit. */
	public function testAGrammarWithoutConstructsWritesNothing(): Void {
		final source: String = sw('case VIRTUAL(type) if (type == Kind.Purchases): names[type] = \'a\';');
		final rule: PreferCaseCapturePattern = new PreferCaseCapturePattern();
		final found: Array<Violation> = violations(source);
		Assert.equals(1, found.length);
		Assert.equals(0, CheckFixture.fixOf(rule, source, found, new RefusingConstructsPlugin(_ -> null)).length);
	}

	/** A binder standing for the whole subject takes the constant as its capture. */
	public function testAWholePatternBinderBecomesACapture(): Void {
		final source: String = '${TYPES}class C {\n\tfunction f(k:Kind):Void {\n\t\tswitch k {\n'
			+ '\t\t\tcase t if (t == Kind.Purchases): trace(t);\n\t\t\tcase _:\n\t\t}\n\t}\n}\n';
		final fixed: String = fixed(source);
		Assert.isTrue(fixed.indexOf('case t = Kind.Purchases: trace(t);') != -1, fixed);
	}

	/** A binder read only inside string interpolation is still read, so its capture stays. */
	public function testABinderReadInInterpolationKeepsItsCapture(): Void {
		final fixed: String = fixed(sw('case VIRTUAL(t) if (t == Kind.Purchases): trace(\'v$$t\');'));
		Assert.isTrue(fixed.indexOf('case VIRTUAL(t = Kind.Purchases): trace(\'v$$t\');') != -1, fixed);
	}

	/** Parentheses around the whole guard are peeled before the comparison is read. */
	public function testAParenthesizedGuardIsPeeled(): Void {
		final fixed: String = fixed(sw('case VIRTUAL(t) if ((t == Kind.Other)): trace(1);'));
		Assert.isTrue(fixed.indexOf('case VIRTUAL(Kind.Other): trace(1);') != -1, fixed);
	}

	/** Rewriting one alternative of an or-pattern alone would change which values match. */
	@:pin('guard')
	public function testAnOrPatternBindingTwiceStays(): Void {
		Assert.equals(0, violations(sw('case VIRTUAL(t) | MAYBE(t) if (t == Kind.Purchases): trace(1);')).length);
	}

	/** A `Null<T>` slot compares as its `T`: a null fails the value's pattern as it fails the guard. */
	public function testANullableSlotTakesTheConstant(): Void {
		final fixed: String = fixed(sw('case MAYBE(m) if (m == Kind.Other): trace(1);'));
		Assert.isTrue(fixed.indexOf('case MAYBE(Kind.Other): trace(1);') != -1, fixed);
	}

	public function testRegisteredInBuiltins(): Void {
		CheckFixture.assertRegistered('prefer-case-capture-pattern');
	}

	/** A null in a slot whose type admits none makes a constructor pattern throw where the guard's `==` passes it over. */
	@:pin('control')
	@:killer('M-CAPTURE-NULL-SLOT-UNASKED')
	public function testAConstructorInASlotAdmittingNoNullStays(): Void {
		Assert.equals(0, violations(sw('case PAINT(c) if (c == Color.Red): trace(c);')).length);
		Assert.equals(0, violations(sw('case PAINT(c) if (Color.Red == c): trace(1);')).length);
	}

	/** A required parameter after an optional one is as plain as any: only the optional one's null is tested for. */
	@:pin('control')
	@:killer('M-CAPTURE-LATER-SLOT-OPTIONAL')
	public function testAConstructorInARequiredSlotAfterAnOptionalOneStays(): Void {
		Assert.equals(0, violations(sw('case BLEND(_, c) if (c == Color.Red): trace(c);')).length);
		Assert.equals(1, violations(sw('case BLEND(c, _) if (c == Color.Red): trace(c);')).length);
	}


	/** A binder standing for the whole subject is held to the subject's own type: a constructor needs it to admit null. */
	@:pin('control')
	@:killer('M-CAPTURE-NULL-SLOT-UNASKED')
	@:killer('M-CAPTURE-CONSTRUCTOR-REFUSED')
	public function testAConstructorAsTheWholePatternNeedsANullableSubject(): Void {
		final arm: String = 'case t if (t == Color.Red): trace(t);';
		final over: (String) -> String = type ->
			'${TYPES}class C {\n\tfunction f(c:$type):Void {\n\t\tswitch c {\n\t\t\t$arm\n\t\t\tcase _:\n\t\t}\n\t}\n}\n';
		Assert.equals(0, violations(over('Color')).length);
		final fixed: String = fixed(over('Null<Color>'));
		Assert.isTrue(fixed.indexOf('case t = Color.Red: trace(t);') != -1, fixed);
	}

	/** `arms` in a switch over an `Item`, the fixture types declared beside it. */
	private function sw(arms: String): String {
		return '${TYPES}class C {\n\tfunction f(it:Item, other:Kind, names:Map<Kind, String>):Void {\n\t\tswitch it {\n\t\t\t$arms\n'
			+ '\t\t\tcase _:\n\t\t}\n\t}\n}\n';
	}

	private function violations(source: String): Array<Violation> {
		return CheckFixture.violations(new PreferCaseCapturePattern(), source);
	}

	private function fixed(source: String): String {
		return CheckFixture.fixedSource(new PreferCaseCapturePattern(), source);
	}

}
