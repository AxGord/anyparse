package unit.cli;

import unit.cli.CliFixture.CliRun;
#if nodejs
import sys.io.File;
#end

/**
 * `member-order` under each narrowing of a lint run (`--range`, `--changed-since`, a write op's own `--fix`): it answers for the
 * members INSIDE the window of a type that was out of order before, and stays silent when only a member outside it stands wrong.
 */
@:nullSafety(Strict) class LintWindowMemberOrderCliTest extends Test {

	/** The constant every misplaced-member case appends below the methods. */
	private static final NEW_CONSTANT: String = '\tprivate static final B:Int = 2;\n';

	/** The reported constant of the standing type is not the one the op wrote, and the op's fix still ranks its own. */
	@:pin('control')
	@:killer('M-MO-WINDOW-FIX-FIRST-ONLY')
	public function testAddMemberFixPlacesTheNewMember(): Void {
		#if nodejs
		final root: String = CliFixture.writeTree('lint_window_order', [{ name: 'C.hx', source: standing('') }]);
		final run: CliRun = CliFixture.runIn(root, [
			'add-member',
			'C.hx',
			'--type',
			'C',
			'private static final B:Int = 2;',
			'--write',
			'--fix'
		]);
		final after: String = File.getContent('$root/C.hx');
		CliFixture.removeDir(root);
		Assert.equals(0, run.code, run.out);
		assertPlaced(after);
		#else
		Assert.pass('the fixture runs need the nodejs target');
		#end
	}

	@:pin('control')
	@:killer('M-LINT-WINDOW-NOT-HANDED')
	public function testRangeReportsAndPlacesTheMemberInsideIt(): Void {
		#if nodejs
		final root: String = CliFixture.writeTree('lint_window_order', [{ name: 'C.hx', source: standing(NEW_CONSTANT) }]);
		final range: Array<String> = ['--range', '15:15'];
		final report: CliRun = lint(root, range);
		final fix: CliRun = lint(root, ['--fix'].concat(range));
		final after: String = File.getContent('$root/C.hx');
		CliFixture.removeDir(root);
		Assert.equals(1, report.code, 'the misplaced member is reported');
		Assert.isTrue(report.out.indexOf("type member 'B'") >= 0, report.out);
		Assert.isTrue(report.out.indexOf("type member 'A'") < 0, 'the standing one outside the range is not');
		Assert.equals(0, fix.code, fix.out);
		assertPlaced(after);
		#else
		Assert.pass('the fixture runs need the nodejs target');
		#end
	}

	@:pin('control')
	@:killer('M-MO-WINDOW-UNREAD')
	public function testChangedSinceReportsAndPlacesTheNewMember(): Void {
		#if nodejs
		final root: String = repo(standing(NEW_CONSTANT));
		final report: CliRun = lint(root, ['--changed-since', 'HEAD']);
		final fix: CliRun = lint(root, ['--fix', '--changed-since', 'HEAD']);
		final after: String = File.getContent('$root/C.hx');
		CliFixture.removeDir(root);
		Assert.equals(1, report.code, 'the misplaced member is reported');
		Assert.isTrue(report.out.indexOf("type member 'B'") >= 0, report.out);
		Assert.equals(0, fix.code, fix.out);
		assertPlaced(after);
		#else
		Assert.pass('the fixture runs need the nodejs target');
		#end
	}

	/** The new method stands right among the methods, though the old constant below it does not: nothing is reported or moved. */
	@:pin('control')
	@:killer('M-MISPLACED-OLD-BLAMES')
	public function testAWellPlacedNewMemberLeavesTheOldOrderAlone(): Void {
		#if nodejs
		final old: String = '\tpublic static final A:Int';
		final edited: String = standing('').split(old).join('\tprivate function extra():Int\n\t\treturn 2;\n\n$old');
		final root: String = repo(edited);
		final report: CliRun = lint(root, ['--changed-since', 'HEAD']);
		final fix: CliRun = lint(root, ['--fix', '--changed-since', 'HEAD']);
		final after: String = File.getContent('$root/C.hx');
		CliFixture.removeDir(root);
		Assert.equals(0, report.code, report.out);
		Assert.equals(0, fix.code, fix.out);
		Assert.equals(edited, after);
		#else
		Assert.pass('the fixture runs need the nodejs target');
		#end
	}

	/** A run nothing narrows keeps one finding per type, on the first member out of order. */
	@:pin('control')
	@:killer('M-MO-WINDOW-WHOLE-LISTS')
	public function testAWholeFileRunKeepsOneFindingPerType(): Void {
		#if nodejs
		final root: String = CliFixture.writeTree('lint_window_order', [{ name: 'C.hx', source: standing(NEW_CONSTANT) }]);
		final report: CliRun = lint(root, []);
		CliFixture.removeDir(root);
		Assert.equals(1, report.code);
		Assert.equals(2, report.out.split('is out of canonical order').length, report.out);
		Assert.isTrue(report.out.indexOf("type member 'A'") >= 0, report.out);
		#else
		Assert.pass('the fixture runs need the nodejs target');
		#end
	}

	/**
	 * A canonical module (in the default layout of a directory with no `hxformat.json`) whose public constant `A` stands below a
	 * method, with `added` as the last member, from line 15 on.
	 */
	private static function standing(added: String): String {
		return 'package pkg;\n\nclass C {\n\n\tpublic function new() {}\n\n\tprivate function late():Int\n\t\treturn 1;\n\n'
			+ '\tpublic static final A:Int = 1;\n\n\tpublic function run():Int\n\t\treturn late() + A;\n\n'
			+ (added == '' ? '' : '$added\n')
			+ '}\n';
	}

	private static function assertPlaced(after: String): Void {
		final at: Int = after.indexOf(' B:Int = 2;');
		Assert.isTrue(at >= 0 && at < after.indexOf('function new'), after);
	}

	#if nodejs
	/** A repository holding the standing type, with `edited` then written over it in the working tree. */
	private static function repo(edited: String): String {
		final root: String = CliFixture.writeTree('lint_window_order', [{ name: 'C.hx', source: standing('') }]);
		CliFixture.git(root, ['init', '-q']);
		CliFixture.git(root, ['add', '-A']);
		CliFixture.git(root, ['-c', 'user.name=t', '-c', 'user.email=t@t', 'commit', '-qm', 'base']);
		File.saveContent('$root/C.hx', edited);
		return root;
	}

	private static function lint(root: String, narrowing: Array<String>): CliRun {
		return CliFixture.runIn(root, [
			'lint',
			'C.hx',
			'--no-oracle',
			'--all',
			'--rule',
			'member-order',
			'--fail-on',
			'info'
		].concat(narrowing));
	}
	#end

}
