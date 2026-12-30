package unit.check.common.members;

import anyparse.check.LintConfig;
import anyparse.check.common.members.MemberOrder;
import anyparse.query.CanonicalEdit;
import haxe.io.Path;

using Lambda;

/**
 * The `fixedOrderMeta` option of `member-order`: the members carrying a listed metadata keep their relative source order in the
 * report and in the fix, because a build macro turns that order into constructor parameters or into the creation order of
 * services, and every other member sorts around them.
 */
class MemberOrderFixedOrderMetaTest extends Test {

	private static inline final LISTED: String = '["@:arg", "@:own", "@:share", "@:use"]';

	/** The order every pair of the canonical ranks would change: initialized before init-less, public before private. */
	private static final ARGS: Array<String> = [
		'@:arg private var size: Int;',
		'@:arg private var vert: Bool = false;',
		'@:arg public var name: String;'
	];

	private final _trees: ConfigTrees = new ConfigTrees('apq-member-order-fixed-order-meta-test');

	/** A path under an empty format config: blank lines a project's own `hxformat.json` asks for are not this test's subject. */
	private var _file: String = '';

	public function setup(): Void {
		_file = Path.join([_trees.withFormatConfig('tree', '{}'), 'C.hx']);
	}

	public function teardown(): Void {
		_trees.removeAll();
	}

	@:killer('M-MO-FIXED-REPORT-UNREAD', 'M-MO-FIXED-GAP')
	@:pin('control')
	public function testListedFieldsAreNeitherReportedNorMoved(): Void {
		assertStays(ARGS);
	}

	/** The same type without the option sorts as it always did. */
	public function testAnEmptyListHoldsNothing(): Void {
		final fixed: String = fixedOf(typeOf(ARGS), '[]');
		Assert.isTrue(fixed.indexOf('name') < fixed.indexOf('size'), fixed);
	}

	@:killer('M-MO-FIXED-FIX-UNREAD')
	@:pin('control')
	public function testOtherFieldsSortAroundTheListedOnes(): Void {
		assertSorts([
			'@:arg private var a: Int;',
			'private var plain: Int;',
			'public var open: Int;',
			'@:arg public var c: Int;'
		], ['open', 'a', 'c', 'plain']);
	}

	/** `q` stands right below `c`, which it does not outrank: `c` is that low only because `a` holds it, so `a` is the rival. */
	@:killer('M-MO-FIXED-RIVAL-PREDECESSOR')
	@:pin('control')
	public function testTheFindingNamesAMemberTheFixCanPass(): Void {
		final members: Array<String> = ['@:arg private var a: Int;', '@:arg public var c: Int;', 'public var q: Int;'];
		final found: Array<Violation> = violationsOf(typeOf(members));
		Assert.equals(1, found.length);
		Assert.equals(
			"type member 'q' is out of canonical order: a public var field must precede the private var field 'a'", found[0]?.message
		);
		assertSorts(members, ['q', 'a', 'c']);
	}

	/** A narrowed run weighs members that are not neighbours: `c` outranks `p`, yet it can only follow `a`, which follows `p`. */
	@:killer('M-MO-FIXED-WINDOW-RANK-ALONE')
	@:pin('control')
	public function testANarrowedRunDoesNotAskAListedMemberToPassAnother(): Void {
		final broken: String = typeOf([
			'private var p: Int = 1;',
			'@:arg private var a: Int;',
			'@:arg public var c: Int;',
			'public function m(): Void {}',
			'private var z: Int;'
		]);
		Assert.same([], narrowed(broken, ['var c']).map(v -> v.message));
		final found: Array<Violation> = narrowed(broken, ['var c', 'var z']);
		Assert.equals(1, found.length);
		Assert.isTrue((found[0]?.message ?? '').indexOf("'z'") >= 0, found[0]?.message);
	}

	/** Services with no dependency on each other are created in the order they are written, whichever metadata declares them. */
	@:killer('M-FIXED-FIRST-NAME-ONLY')
	@:pin('control')
	public function testServicesKeepTheirCreationOrder(): Void {
		assertStays([
			'@:own private var first: Array<Int>;',
			'@:own private var second: Array<Int> = [];'
		]);
		assertStays(['@:own private var first: A = new A();', '@:own public var second: B = new B();']);
		assertStays([
			'@:use private var used: A;',
			'@:share private var shared: B = new B();',
			'@:own public var owned: C = new C();'
		]);
	}

	/** A builder that takes `@:arg` also takes `@arg`, and an annotation written under a condition still annotates the field. */
	@:killer('M-META-BARE-NAME-SIGNED', 'M-MO-META-CONDITIONAL-UNREAD')
	@:pin('control')
	public function testEverySpellingOfAListedMetadataIsRead(): Void {
		assertStays(['@arg private var a: Int;', '@:arg public var b: Int;']);
		assertStays(['@:arg("x") private var a: Int;', '#if js @:arg #end public var b: Int;']);
		Assert.equals(1, violationsOf(typeOf(['@:args private var a: Int;', '@:arg public var b: Int;'])).length);
	}

	/** The builder walks static and instance fields as one list. */
	@:killer('M-FIXED-STATIC-APART')
	@:pin('control')
	public function testAStaticFieldDoesNotPassAnInstanceOne(): Void {
		assertStays(['@:arg private var a: Int;', '@:arg public static var b: Int;']);
	}

	@:killer('M-FIXED-CONDITIONAL-APART')
	@:pin('control')
	public function testAListedFieldInsideAConditionStays(): Void {
		final guarded: String = '\n\t#if js\n\t@:arg public var b: Int;\n\t#end';
		assertStays(['@:arg private var a: Int;', guarded]);
		assertSorts(['@:arg private var a: Int;', guarded, '\n\tpublic var q: Int;'], ['q', 'a', 'b']);
	}

	/** `c` may not pass `b`, and passing `e` alone would split the block, so the type keeps the order it has. */
	@:killer('M-FIXED-SPLIT-BLOCK')
	@:pin('control')
	public function testABlockTheListedOrderWouldSplitKeepsTheTypeAsItIs(): Void {
		assertStays([
			'@:arg private var a: Int;',
			'\n\t#if js\n\t@:arg private var b: Int;\n\tprivate var e: Int;\n\t#end\n',
			'@:arg private var c: Int;'
		]);
	}

	/** Text between two slots sends the fix through plain slot swaps, which place the same order. */
	@:killer('M-MO-FIXED-FIX-UNREAD')
	@:pin('control')
	public function testTheSlotSwapKeepsTheListedOrder(): Void {
		assertSorts(['@:arg private var a: Int;;', '@:arg public var c: Int;', 'public var q: Int;'], ['q', 'a', 'c']);
	}

	/** The initializer guard still holds beside the listed order: `x` may not run before `side`. */
	@:killer('M-MO-FIXED-LOST-BESIDE-INIT')
	@:pin('control')
	public function testAnInitializerStillPinsAnUnlistedField(): Void {
		final src: String = typeOf([
			'@:arg private var a: Int;',
			'private var side: Int = make();',
			'public var x: Int = 1;',
			'@:arg public var c: Int;'
		]);
		final fixed: String = fixedOf(src);
		Assert.isTrue(fixed.indexOf('var side') < fixed.indexOf('var x'), fixed);
		Assert.isTrue(fixed.indexOf('var a') < fixed.indexOf('var c'), fixed);
		// `a` has to wait for `side`, and `c` waits with it
		final waiting: String = fixedOf(typeOf([
			'private var side: Int = make();',
			'@:arg public var a: Int = 1;',
			'@:arg public var c: Int;'
		]));
		Assert.isTrue(waiting.indexOf('var side') < waiting.indexOf('var a'), waiting);
		Assert.isTrue(waiting.indexOf('var a') < waiting.indexOf('var c'), waiting);
	}

	/** `m` could pass `c`, but the member that holds `c` down is the one its initializer reads, so there is nothing to ask for. */
	@:killer('M-MO-FIXED-RIVAL-READ')
	@:pin('control')
	public function testAMemberReadingTheListedOneAboveItIsNotNamed(): Void {
		assertStays([
			'@:arg private static var a: Int = 1;',
			'@:arg public static var c: Int = 2;',
			'public static var m: Int = a;'
		]);
	}

	/** A type whose `#else` has no branch model is judged by rank alone, which must not set listed members against each other either. */
	@:killer('M-MO-FIXED-ELSE-RANK-ALONE')
	@:pin('control')
	public function testAnUnmodelledBranchDoesNotSetListedMembersAgainstEachOther(): Void {
		final construct: String =
			'#if js\n\tprivate var x: Int;\n\t#if debug\n\tprivate var y: Int;\n\t#end\n\t#else\n\tprivate var z: Int;\n\t#end\n';
		final src: String = typeOf([construct, '@:arg private var a: Int;', '@:arg public var c: Int;']);
		Assert.isFalse(violationsOf(src).exists(v -> v.message.indexOf('canonical order') >= 0), src);
	}

	/** Only a gap between two LISTED FIELDS has no opinion: beside an unlisted member, or a method, a rank boundary is still blank. */
	public function testAListedFieldIsStillSeparatedFromEveryOtherMember(): Void {
		final pairs: Array<Array<String>> = [
			['@:arg public var a: Int;', 'private var b: Int;'],
			['public var a: Int;', '@:arg private var b: Int;'],
			['@:arg public var a: Int;', '@:arg public function m(): Void {}'],
			['@:arg public function m(): Void {}', '@:arg public var a: Int;']
		];
		for (pair in pairs)
			Assert.same(['rank groups are not separated by a blank line'], violationsOf(typeOf(pair)).map(v -> v.message), pair.join(' '));
	}

	private function assertStays(members: Array<String>): Void {
		final src: String = typeOf(members);
		Assert.same([], violationsOf(src).map(v -> v.message), src);
		Assert.equals(src, fixedOf(src));
	}

	/** The fix of `members` places the fields as `names` lists them, and a second pass has nothing left to say. */
	private function assertSorts(members: Array<String>, names: Array<String>): Void {
		final src: String = typeOf(members);
		Assert.isTrue(violationsOf(src).length > 0, src);
		final fixed: String = fixedOf(src);
		final placed: Array<Int> = names.map(name -> fixed.indexOf('var $name:'));
		Assert.isTrue(placed[0] >= 0, fixed);
		for (i in 1...placed.length) Assert.isTrue(placed[i - 1] < placed[i], '${names[i]} follows ${names[i - 1]}: $fixed');
		Assert.same([], violationsOf(fixed).map(v -> v.message), fixed);
	}

	private function typeOf(members: Array<String>): String {
		return 'class C {\n\t' + members.join('\n\t') + '\n}\n';
	}

	private function violationsOf(src: String): Array<Violation> {
		return CheckFixture.violationsIn(checkOf(LISTED), [{ file: _file, source: src }]);
	}

	/** The findings of a run narrowed to the members holding one of `asked`: only the linter hands a check its window. */
	private function narrowed(src: String, asked: Array<String>): Array<Violation> {
		return CheckFixture.narrowed(new MemberOrder(), src, asked, configText(LISTED));
	}

	private function fixedOf(src: String, listed: String = LISTED): String {
		return CanonicalEdit.applyEdits(src, CheckFixture.fixRun(checkOf(listed), [{ file: _file, source: src }]).edits);
	}

	private function checkOf(listed: String): MemberOrder {
		final config: LintConfig = LintConfig.parse(configText(listed));
		final check: MemberOrder = new MemberOrder();
		check.setConfigResolver(_ -> config);
		return check;
	}

	private function configText(listed: String): String {
		return '{"rules": {"member-order": {"fixedOrderMeta": $listed}}}';
	}

}
