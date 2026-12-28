package unit.check.common.members;

import anyparse.check.Check.WindowAnchored;
import anyparse.check.Linter;
import anyparse.check.common.members.MemberOrder;
import anyparse.query.CanonicalEdit;

using Lambda;

/**
 * `member-order` in a run narrowed to some members of a type that is out of order elsewhere: which of them it names, and
 * against which neighbour.
 */
class MemberOrderWindowTest extends Test {

	/** The old offender most cases hold: a constant standing below a method. */
	private static final OLD: String = 'public static final A: Int = 1;';

	private static final RUN: String = 'public function run(): Void {}';

	/** A construct the branch model refuses: a conditional nested inside a branch. */
	private static final UNMODELLED: String = '#if js\n\tvar x: Int;\n\t#if debug\n\tvar y: Int;\n\t#end\n\t#else\n\tvar z: Int;\n\t#end';

	private static final LATE: String = 'private function late(): Void {}';
	private static final NEW: String = 'public function new() {}';

	/** Three misplaced instance fields, which outnumber the members above them. */
	private static final FIELDS: Array<String> = ['private var a: Int = 1;', 'private var b: Int = 2;', 'private var c: Int = 3;'];

	/** The asked constant follows one of its own rank, so it contradicts no direct neighbour; the method above both does. */
	@:pin('control')
	@:killer('M-MO-WINDOW-UNREAD')
	public function testAMemberBehindAMisplacedOneOfItsRankIsNamed(): Void {
		final found: Array<Violation> = narrowed([RUN, OLD, 'private static final B: Int = 2;'], ['B: Int']);
		Assert.equals(1, found.length);
		Assert.isTrue(found[0].message.indexOf("type member 'B'") >= 0, found[0].message);
		Assert.isTrue(found[0].message.indexOf("'run'") >= 0, found[0].message);
	}

	/** A member put ABOVE what it should follow is the one at fault, though the pair's lower half is what a whole run flags. */
	@:pin('control')
	@:killer('M-MISPLACED-ABOVE-MISSED')
	public function testAMemberAboveTheOneItShouldFollowIsNamed(): Void {
		final found: Array<Violation> = narrowed(['private static function top(): Void {}', OLD, RUN], ['top()']);
		Assert.equals(1, found.length);
		Assert.isTrue(found[0].message.indexOf("type member 'top' is out of canonical order: it stands above 'A'") >= 0, found[0].message);
		Assert.isTrue(found[0].message.indexOf("must precede the private static method 'top'") >= 0, found[0].message);
	}

	/** Two misplaced members of one type are two findings: a fix of one says nothing about the other. */
	@:pin('control')
	@:killer('M-MO-WINDOW-UNREAD')
	public function testEveryMisplacedMemberInsideIsNamed(): Void {
		final found: Array<Violation> = narrowed(
			[RUN, OLD, 'private static final B: Int = 2;', 'private static final D: Int = 3;'], ['B: Int', 'D: Int']
		);
		Assert.equals(2, found.length);
	}

	/** A constant put right below another one is not at fault for the old method above both, which a whole run blames on the first. */
	@:pin('control')
	@:killer('M-MISPLACED-OLD-BLAMES')
	public function testAWellPlacedMemberBesideAnOldOffenderIsNotNamed(): Void {
		final members: Array<String> = [LATE, OLD, 'public static final B: Int = 2;', NEW, RUN];
		Assert.equals(0, narrowed(members, ['B: Int']).length);
	}

	/** Members of two branches of one `#if` never coexist, so neither stands on the wrong side of the other. */
	@:pin('control')
	@:killer('M-MO-WINDOW-BRANCHES-COMPARED')
	public function testAMemberOfAnotherBranchIsNoRival(): Void {
		final construct: String = '#if js\n\tpublic function a(): Void {}\n\t#else\n\tpublic static final K: Int = 1;\n\t#end';
		Assert.equals(0, narrowed([construct, 'private function late(): Void {}', OLD], ['K: Int']).length);
	}

	/** Members of ONE branch, or of a branch and the code around the `#if`, do coexist and keep one order. */
	@:pin('control')
	@:killer('M-MO-WINDOW-ALL-ALTERNATIVES')
	public function testAMemberOfTheSameBranchOrOutsideItIsARival(): Void {
		final sameBranch: String = '#if js\n\tpublic function a(): Void {}\n\n\tprivate var K: Int = 1;\n\t#end';
		Assert.equals(1, narrowed(['private static final P: Int = 0;', OLD, sameBranch, LATE], ['K: Int']).length);
		final otherBranch: String = '#if js\n\tpublic static final J: Int = 1;\n\t#else\n\tpublic static final K: Int = 1;\n\t#end';
		Assert.equals(1, narrowed([RUN, otherBranch], ['K: Int']).length);
	}

	/** The message names the neighbour closest to the member among those it contradicts. */
	@:pin('control')
	@:killer('M-MISPLACED-FAR-RIVAL')
	public function testTheClosestRivalIsNamed(): Void {
		final found: Array<Violation> = narrowed([RUN, 'public function walk(): Void {}', OLD], ['A: Int']);
		Assert.equals(1, found.length);
		Assert.isTrue(found[0].message.indexOf("'walk'") >= 0, found[0].message);
	}

	/** Each finding of a type the init phase pins is told of its OWN pin, and the type still gets its blank lines. */
	@:pin('control')
	@:killer('M-MO-PIN-OF-ANOTHER')
	public function testEachFindingOfAPinnedTypeIsToldItsOwnPin(): Void {
		final members: Array<String> = [
			'private static final W: Int = 1;',
			'private static final X: Int = make();\n\tpublic static final R: Int = W;',
			'public static final S: Int = 2;',
			'private static function make(): Int { return 1; }'
		];
		final found: Array<Violation> = narrowed(members, ['R: Int', 'S: Int']);
		Assert.equals(2, found.length);
		Assert.isTrue(new MemberOrder().fix(typeOf(members), found, new HaxeQueryPlugin()).length > 0);
		Assert.isTrue((found[0].declineReason ?? '').indexOf('reads a sibling field') >= 0, found[0].declineReason);
		Assert.isTrue((found[1].declineReason ?? '').indexOf('side-effecting field initializer') >= 0, found[1].declineReason);
	}

	/** An initializer that reads a sibling holds the pair in its source order, whatever the ranks ask. */
	@:pin('control')
	@:killer('M-MO-WINDOW-INIT-READ-FLIPPED')
	public function testAMemberReadingItsNeighbourIsNotNamed(): Void {
		final members: Array<String> = ['private static final X: Int = 1;', 'public static final Y: Int = X;', RUN, OLD];
		Assert.equals(0, narrowed(members, ['Y: Int']).length);
	}

	/** A type whose `#else` has no branch model answers for an asked member against its predecessor alone. */
	@:pin('control')
	@:killer('M-MO-WINDOW-ELSE-PLACED')
	public function testATypeWithAnUnmodelledElseAnswersByNeighbour(): Void {
		final members: Array<String> = [UNMODELLED, RUN, OLD, 'public static final B: Int = 2;'];
		final found: Array<Violation> = narrowed(members, ['A: Int']);
		Assert.equals(1, found.length);
		Assert.isTrue(found[0].message.indexOf("'run'") >= 0, found[0].message);
		Assert.equals(0, narrowed(members, ['B: Int']).length);
	}

	/** A file the narrowing leaves whole, and the next run nothing narrows, keep one finding per type. */
	@:pin('control')
	@:killer('M-MO-WINDOW-WHOLE-LISTS')
	public function testAWholeFileKeepsOneFindingPerType(): Void {
		final check: MemberOrder = new MemberOrder();
		final files: Array<{ file: String, source: String }> = [{
			file: 'C.hx',
			source: typeOf([RUN, OLD, 'private function late(): Void {}', 'private static final B: Int = 2;'])
		}];
		final whole: FindingNarrow = { window: (_, _) -> null, keep: found -> found };
		final none: FindingNarrow = { window: (_, _) -> _ -> false, keep: found -> found };
		Assert.equals(1, Linter.run(files, new HaxeQueryPlugin(), [check], null, false, whole).length);
		Assert.equals(0, Linter.run(files, new HaxeQueryPlugin(), [check], null, false, none).length);
		final anchored: WindowAnchored = check;
		anchored.setWindow((_, _) -> _ -> false);
		Assert.equals(1, Linter.run(files, new HaxeQueryPlugin(), [check]).length, 'a window set before the run is forgotten');
	}

	/** A reorder the type refuses tells every finding of it why, not the first alone. */
	@:pin('control')
	@:killer('M-MO-WINDOW-FIX-FIRST-ONLY')
	public function testARefusedReorderTellsEachFinding(): Void {
		final members: Array<String> = [
			UNMODELLED,
			RUN,
			OLD,
			'private function late(): Void {}',
			'private static final B: Int = 2;'
		];
		final found: Array<Violation> = narrowed(members, ['A: Int', 'B: Int']);
		Assert.equals(2, found.length);
		new MemberOrder().fix(typeOf(members), found, new HaxeQueryPlugin());
		for (v in found) Assert.notNull(v.declineReason, v.message);
	}

	/** A type whose build macro reads its annotated members in order keeps them, and each finding says the macro is why. */
	@:pin('control')
	@:killer('M-MO-MACRO-PIN-SILENT')
	public function testEachFindingOfAMacroBuiltTypeIsToldOfTheMacro(): Void {
		final members: Array<String> = ['@:arg $RUN', '@:arg $OLD', '@:arg public static final B: Int = 2;'];
		final source: String = '@:build(M.build())\n${typeOf(members)}';
		final found: Array<Violation> = narrowedSource(source, ['A: Int', 'B: Int']);
		Assert.equals(2, found.length);
		final plugin: HaxeQueryPlugin = new HaxeQueryPlugin();
		new MemberOrder().fix(source, found, plugin, CheckFixture.index([{ file: 'C.hx', source: source }], plugin));
		for (v in found) Assert.isTrue((v.declineReason ?? '').indexOf('built by a MACRO') >= 0, v.declineReason);
	}

	/** A build macro on a type of the same name in another package pins nothing here. */
	@:pin('control')
	@:killer('M-MO-MACRO-ANY-HOMONYM')
	public function testAMacroBuiltTypeOfTheSameNameElsewherePinsNothing(): Void {
		final source: String = typeOf(['@:arg $RUN', '@:arg $OLD']);
		final found: Array<Violation> = narrowedSource(source, ['A: Int']);
		Assert.equals(1, found.length);
		final plugin: HaxeQueryPlugin = new HaxeQueryPlugin();
		final files: Array<{ file: String, source: String }> = [
			{ file: 'C.hx', source: source },
			{ file: 'q/C.hx', source: 'package q;\n\n@:build(M.build())\nclass C {}\n' }
		];
		final fixed: String = CanonicalEdit.applyEdits(
			source, new MemberOrder().fix(source, found, plugin, CheckFixture.index(files, plugin))
		);
		Assert.isTrue(fixed.indexOf('A: Int') < fixed.indexOf('run()'), fixed);
	}

	/** A narrowed run never says less than a whole one about a line it holds, however many members of that rank follow it. */
	@:pin('control')
	@:killer('M-MO-WINDOW-FIRST-LOST')
	public function testTheMemberAWholeRunNamesIsNamedInsideTheWindow(): Void {
		Assert.equals(1, narrowed([NEW].concat(FIELDS), ['a: Int']).length);
		final members: Array<String> = [
			LATE,
			OLD,
			'public static final B: Int = 2;',
			'public static final D: Int = 3;',
			'public static final E: Int = 4;',
			NEW
		];
		final found: Array<Violation> = narrowed(members, ['A: Int']);
		Assert.equals(1, found.length);
		Assert.isTrue(found[0].message.indexOf("type member 'A'") >= 0, found[0].message);
	}

	/** The findings of one type come in source order, the whole run's first offender among them. */
	@:pin('control')
	@:killer('M-MO-WINDOW-FIRST-UNSORTED')
	public function testFindingsComeInSourceOrder(): Void {
		final members: Array<String> = [
			LATE,
			OLD,
			'public static final B: Int = 2;',
			NEW,
			'public static final Z: Int = 3;'
		];
		final found: Array<Violation> = narrowed(members, ['A: Int', 'Z: Int']);
		Assert.equals(2, found.length);
		Assert.isTrue(found[0].message.indexOf("type member 'A'") >= 0, found[0].message);
		Assert.isTrue(found[1].message.indexOf("type member 'Z'") >= 0, found[1].message);
	}

	/** A new field appended to a misplaced run of fields is misplaced too: the run does not stand right for being long. */
	@:pin('control')
	@:killer('M-MISPLACED-MEMBERS-COUNTED')
	public function testAFieldBehindALongMisplacedRunIsNamed(): Void {
		final found: Array<Violation> = narrowed([NEW, RUN].concat(FIELDS).concat(['private var n: Int = 4;']), ['n: Int']);
		Assert.equals(1, found.length);
		Assert.isTrue(found[0].message.indexOf("type member 'n'") >= 0, found[0].message);
	}

	/** Misplaced fields of several ranks are one block of fields, not one per rank. */
	@:pin('control')
	@:killer('M-MISPLACED-SECTIONS-UNWEIGHED')
	public function testAFieldBehindMisplacedFieldsOfMixedRanksIsNamed(): Void {
		final members: Array<String> = [
			NEW,
			RUN,
			'public var a: Int = 1;',
			'private final b: Int = 2;',
			'private var c: Int = 3;',
			'private var n: Int = 4;'
		];
		Assert.equals(1, narrowed(members, ['n: Int']).length);
	}

	/** Inside one section a long misplaced run of one rank does not stand right for its length either. */
	@:pin('control')
	@:killer('M-MISPLACED-RANKS-UNWEIGHED')
	public function testAConstantBehindMisplacedConstantsBelowAFieldIsNamed(): Void {
		final members: Array<String> = [
			'private var a: Int = 1;',
			OLD,
			'public static final B: Int = 2;',
			'public static final D: Int = 3;',
			'public static final N: Int = 4;'
		];
		final found: Array<Violation> = narrowed(members, ['N: Int']);
		Assert.equals(1, found.length);
		Assert.isTrue(found[0].message.indexOf("type member 'N'") >= 0, found[0].message);
	}

	/** A method standing among the methods is not at fault for the misplaced fields below, however many: nothing is reported or moved. */
	@:pin('control')
	@:killer('M-MISPLACED-MEMBERS-COUNTED')
	public function testAMethodAmongMethodsAboveMisplacedFieldsIsNotNamed(): Void {
		final members: Array<String> = [NEW, RUN, 'public function added(): Void {}', 'public function walk(): Void {}']
			.concat(FIELDS)
			.concat(['private var d: Int = 4;']);
		final found: Array<Violation> = narrowed(members, ['added()']);
		Assert.equals(0, found.length);
		Assert.equals(0, new MemberOrder().fix(typeOf(members), found, new HaxeQueryPlugin()).length);
		Assert.equals(0, narrowed([NEW, OLD, LATE, 'public static final B: Int = 2;'], ['late()']).length);
	}

	/** Inside one rank an old offender is told from the members that stand right, so it blames no new one. */
	@:pin('control')
	@:killer('M-MISPLACED-BLOCK-TRUSTED-WHOLE')
	public function testAnInlineConstantAmongInlineOnesIsNotNamedForAnOldPlainOne(): Void {
		final members: Array<String> = [
			'private static final B: Int = 1;',
			'private static inline final C: Int = 2;',
			'private static inline final D: Int = 3;',
			'private static inline final E: Int = 4;'
		];
		Assert.equals(0, narrowed(members, ['E: Int']).length);
	}

	private static function typeOf(members: Array<String>): String {
		return 'class C {\n\n\t${members.join('\n\n\t')}\n\n}\n';
	}

	/** The findings of a run over a type of `members`, narrowed to those whose text holds one of `asked`. */
	private static function narrowed(members: Array<String>, asked: Array<String>): Array<Violation> {
		return narrowedSource(typeOf(members), asked);
	}

	/** `narrowed` over a whole source text. */
	private static function narrowedSource(source: String, asked: Array<String>): Array<Violation> {
		return Linter.run([{ file: 'C.hx', source: source }], new HaxeQueryPlugin(), [new MemberOrder()], null, false, {
			window: (_, text) -> span -> asked.exists(part -> text.substring(span.from, span.to).indexOf(part) >= 0),
			keep: found -> found
		});
	}

}
