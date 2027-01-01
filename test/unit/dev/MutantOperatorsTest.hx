package unit.dev;

import anyparse.grammar.haxe.query.HaxeQueryPlugin;
import anyparse.query.Engine;
import anyparse.query.IndexScope;
import anyparse.query.ParseGate;
import anyparse.query.QueryNode;
import anyparse.query.Selector;
import anyparse.query.SymbolIndex;
import anyparse.runtime.Span;
import anyparse.util.Compare;
import dev.LauncherEnv;
import dev.MutantOperators;
import dev.MutationArm;
import dev.MutationReach;
import devkit.AutoKiller;
import devkit.Cmd.cmd;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

using StringTools;
using Lambda;

/** `dev.MutantOperators`: the typed operators' mutants of a method's changed lines, each an arm cut addressed by its site. */
@:nullSafety(Strict) final class MutantOperatorsTest extends Test {

	private static final TYPE: String = 'pkg.A';

	/** A method every operator has a site in; line 7 holds `foo(a);`. */
	private static final METHOD: String = wrap([
		'	function f(a: Int, b: Bool): Bool {',
		'		if (a < 3 && b) return true;',
		'		while (a > 0) a--;',
		'		foo(a);',
		'		final x: Int = a;',
		'		return b;',
		'	}'
	]);

	/** The module of the range fixture before the range: a field and a method. */
	private static final RANGE_BASE: String = wrap([
		'	var v: Int = 0;',
		'',
		'	function f(a: Int): Void {',
		'		foo(a);',
		'		bar(a);',
		'	}'
	]);

	/** The module at the range's tip: the field's value and the method's last line changed. */
	private static final RANGE_TIP: String = wrap([
		'	var v: Int = 1;',
		'',
		'	function f(a: Int): Void {',
		'		foo(a);',
		'		if (a > 0) bar(a);',
		'	}'
	]);

	/** What `hxq changed` says about the range fixture. */
	private static final RANGE_REPORT: String = [
		'changed against HEAD~1..HEAD: 1 file(s) — declarations 1',
		'M src/pkg/A.hx  declarations  +2 -2',
		'    ~ VarMember:v  +1 -1',
		'    ~ FnMember:f  +1 -1',
		''
	].join('\n');

	/** The arms the range adds: one that keeps the new branch, one that forces a value. */
	private static final RANGE_ARMS: String = [
		'{',
		'	"arms": [',
		'		{"name": "M-KEEP", "type": "pkg.A", "method": "f", "find": "if (a > 0) bar(a);", "replace": "bar(a);", "note": "keeps"},',
		'		{"name": "M-FORCE", "type": "pkg.A", "method": "f", "force": "null", "note": "forces"}',
		'	]',
		'}',
		''
	].join('\n');

	/** The module `pkg.B` the typed fixtures call: a parameter and a return written nullable, beside their non-null twins. */
	private static final CALLEE: String = [
		'package pkg;',
		'',
		'class B {',
		'	public static function take(x: Null<Int>): Void {}',
		'	public static function keep(x: Int): Void {}',
		'	public static function maybe(): Null<Int> {',
		'		return null;',
		'	}',
		'	public static function sure(): Int {',
		'		return 0;',
		'	}',
		'}',
		''
	].join('\n');

	@:pin('control')
	@:killer('M-MUTANT-LOOP-ENDLESS')
	public function testEachOperatorMakesItsMutantAndALoopIsNeverMadeEndless(): Void {
		Assert.same(sorted([
			'IfStmt:0 condition-false',
			'IfStmt:0 condition-true',
			'IfStmt:0 delete-statement',
			'And:0 drop-left-operand',
			'And:0 drop-right-operand',
			'Lt:0 boundary-flip',
			'ReturnStmt:0 return-false',
			'ReturnStmt:0 delete-statement',
			'WhileStmt:0 condition-false',
			'WhileStmt:0 delete-statement',
			'Gt:0 boundary-flip',
			'ExprStmt:1 delete-statement',
			'ReturnStmt:1 return-false',
			'ReturnStmt:1 return-true'
		]), sites(made(METHOD, 'f', 1, 100)));
	}

	public function testEachMutantReplacesWhatItsOperatorSays(): Void {
		final cuts: Map<String, String> = [
			for (m in made(METHOD, 'f', 1, 100)) '${m.address.site} ${m.mutator}' => '${m.find} -> ${m.replace}'
		];
		Assert.equals('a < 3 && b -> true', cuts['IfStmt:0 condition-true']);
		Assert.equals('a < 3 && b -> b', cuts['And:0 drop-left-operand']);
		Assert.equals(' <  ->  <= ', cuts['Lt:0 boundary-flip']);
		Assert.equals('true -> false', cuts['ReturnStmt:0 return-false']);
		Assert.equals('return b; -> return true;', cuts['ReturnStmt:1 return-true']);
		Assert.equals('foo(a); -> ', cuts['ExprStmt:1 delete-statement']);
	}

	@:pin('control')
	@:killer('M-MUTANT-FIND-NOT-UNIQUE')
	public function testAFindIsWidenedOverTheNodesAroundItUntilItOccursInTheMethodOnce(): Void {
		final source: String = wrap(['	function g(a: Int): Void {', '		if (a < 3) x();', '		if (a < 3) y();', '	}']);
		final mutants: Array<Mutant> = made(source, 'g', 1, 100);
		final flip: Null<Mutant> = mutants.find(m -> m.address.site == 'Lt:1' && m.mutator == MutantOperators.BOUNDARY_FLIP);
		Assert.equals('if (a < 3) y(); -> if (a <= 3) y();', flip == null ? null : '${flip.find} -> ${flip.replace}');
		final span: Null<Span> = Engine.select(parse(source), Selector.parse('FnMember:g'))[0]?.span;
		final method: String = span == null ? '' : source.substring(span.from, span.to);
		for (m in mutants) Assert.equals(method.indexOf(m.find), method.lastIndexOf(m.find), m.find);
	}

	@:pin('control')
	@:killer('M-MUTANT-UNCHANGED-LINE-CUT')
	public function testOnlyTheCodeOnAChangedLineIsMutated(): Void {
		Assert.same(['ExprStmt:1 delete-statement'], sites(made(METHOD, 'f', 7, 7)));
	}

	@:pin('control')
	@:killer('M-MUTANT-UNWRITTEN-TYPE-DEFAULTED')
	public function testAReturnTakesTheDefaultOfTheReturnTypeTheMethodWrites(): Void {
		final source: String = wrap([
			'	function n(): Null<String> {',
			'		return s;',
			'	}',
			'	function arr(): Array<Int> {',
			'		return xs;',
			'	}',
			'	function zero(): Int {',
			'		return 0;',
			'	}',
			'	function str(): String {',
			'		return s;',
			'	}',
			'	function bare() {',
			'		return 1;',
			'	}'
		]);
		Assert.same(['null'], returns(source, 'n'));
		Assert.same(['[]'], returns(source, 'arr'));
		Assert.same(['-1'], returns(source, 'zero'));
		Assert.same([], returns(source, 'str'));
		Assert.same([], returns(source, 'bare'));
	}

	@:pin('control')
	@:killer('M-MUTANT-NESTED-RETURN-DEFAULTED')
	public function testAReturnInsideAFunctionValueIsNoReturnOfTheMethod(): Void {
		final source: String = wrap([
			'	function lam(): Int {',
			'		final h = () -> {',
			'			return 5;',
			'		};',
			'		return h();',
			'	}'
		]);
		Assert.same(['ReturnStmt:1 return-default'], sites(made(source, 'lam', 1, 100).filter(m -> m.mutator.indexOf('return-') == 0)));
	}

	@:pin('control')
	@:killer('M-MUTANT-DECLARATION-DELETED')
	public function testALocalDeclarationAndTheHeadOfASwitchArmAreNoStatementToDelete(): Void {
		final source: String = wrap([
			'	function s(x: Int): Void {',
			'		final y: Int = x;',
			'		var z = 1;',
			'		function loc() {}',
			'		switch x {',
			'			case 1 if (y > 0):',
			'				foo();',
			'				return;',
			'			case _:',
			'		}',
			'		return;',
			'	}'
		]);
		final deleted: Array<String> = [
			for (m in made(source, 's', 1, 100)) if (m.mutator == MutantOperators.DELETE_STATEMENT) m.address.site
		];
		Assert.same(sorted(['SwitchStmtBare:0', 'ExprStmt:0', 'VoidReturnStmt:0', 'VoidReturnStmt:1']), sorted(deleted));
	}

	public function testAMethodDeclaredInTwoTypesOfTheModuleGetsNoMutant(): Void {
		final source: String = 'package pkg;\n\nclass A {\n\tfunction f() {}\n}\n\nclass B {\n\tfunction f() {}\n}\n';
		Assert.isTrue(MutantOperators.ofMethod(TYPE, 'f', source, parse(source), [{ from: 1, to: 100 }]).match(Left(_)));
	}

	public function testAMutantIsTheFindReplaceCutOfAnArmRecord(): Void {
		final mutant: Mutant = made(METHOD, 'f', 7, 7)[0];
		Assert.isTrue(Type.enumEq(Find(TYPE, 'f', 'FnMember', 'foo(a);\n====\n\n'), MutantOperators.cutOf(mutant)));
		Assert.equals('pkg.A', mutant.address.type);
		Assert.equals('f', mutant.address.member);
	}

	@:pin('control')
	@:killer('M-MUTANT-SHAPE-UNFOLDED')
	public function testAHandArmThatKeepsOneBranchMakesTheMethodItsConditionMutantMakes(): Void {
		final source: String = wrap([
			'	function m(kind: String, name: String): Null<String> {',
			'		final member: Null<String> = KINDS.contains(kind) ? name : null;',
			'		if (member != null && ok(member)) return member;',
			'		return null;',
			'	}'
		]);
		final mutants: Array<Mutant> = made(source, 'm', 1, 100);
		Assert.equals('Ternary:0 condition-true', reproducing(source, mutants, ['KINDS.contains(kind) ? name : null', 'name']));
		Assert.equals('And:0 drop-right-operand', reproducing(source, mutants, ['&& ok(member)', '&& true']));
		Assert.isNull(MutantOperators.shapeAfter(source, TYPE, 'm', ['member', 'x']));
	}

	@:pin('control')
	@:killer('M-MUTANT-UNMAPPED-DROPPED')
	public function testARangeMutatesTheChangedLinesOfItsMethodsAndListsAMemberThatIsNoMethod(): Void {
		withRange((repo, hxq) -> switch MutantOperators.planOf(repo, hxq, 'HEAD~1', 'HEAD') {
			case Left(why): Assert.fail(why);
			case Right(plan):
				Assert.same(sorted([
					'IfStmt:0 condition-false',
					'IfStmt:0 condition-true',
					'IfStmt:0 delete-statement',
					'Gt:0 boundary-flip',
					'ExprStmt:1 delete-statement'
				]), sites(plan.mutants));
				Assert.same(['pkg.A.v\t${MutationReach.NOT_A_METHOD}'], plan.unmapped);
		});
	}

	@:pin('control')
	@:killer('M-MUTANT-ARM-NEVER-REPRODUCED')
	public function testAnArmTheRangeAddedIsReproducedByTheMutantThatMakesItsMethod(): Void {
		withRange((repo, hxq) -> switch MutantOperators.planOf(repo, hxq, 'HEAD~1', 'HEAD') {
			case Left(why): Assert.fail(why);
			case Right(plan): Assert.same([
				'arm  M-KEEP  reproduced  pkg.A#f@IfStmt:0  condition-true',
				'arm  M-FORCE  not reproduced  a force arm: no operator returns first thing'
			], MutantOperators.reproductions(repo, 'HEAD~1', 'HEAD', plan.mutants));
		});
	}

	public function testAnAutoListOfNoTwoCommitsIsRefused(): Void {
		withRange((repo, _) -> {
			Assert.equals(2, MutationArm.main(['--repo', repo, '--auto-list', 'HEAD~9..HEAD']));
			Assert.equals(2, MutantOperators.list(repo, 'HEAD'));
		});
	}

	@:pin('control')
	@:killer('M-MUTANT-BRANCH-KEPT')
	public function testAnUnbracedBranchOfAnIfIsEmptiedAndALoopBodyIsNot(): Void {
		final source: String = wrap([
			'	function b(a: Int): Void {',
			'		if (a > 0) foo(); else bar();',
			'		while (a > 0) a--;',
			'	}'
		]);
		Assert.same(sorted([
			'IfStmt:0 if (a > 0) foo(); else bar(); -> ',
			'ExprStmt:0 foo(); -> {}',
			'ExprStmt:1 bar(); -> {}',
			'WhileStmt:0 while (a > 0) a--; -> '
		]), sorted(deletions(source, 'b')));
	}

	@:pin('control')
	@:killer('M-MUTANT-LAMBDA-BODY-KEPT')
	public function testTheStatementsOfALambdaBlockAreDeletedAndItsExpressionBodyIsNot(): Void {
		final source: String = wrap([
			'	function l(): Void {',
			'		final h = d -> {',
			'			baz(d);',
			'			return d;',
			'		};',
			'		final k = e -> qux(e);',
			'	}'
		]);
		Assert.same(sorted(['ExprStmt:0 baz(d); -> ', 'ReturnStmt:0 return d; -> ']), sorted(deletions(source, 'l')));
	}

	@:pin('control')
	@:killer('M-MUTANT-LAMBDA-BLOCK-UNSPLICED')
	public function testAHandArmThatEmptiesAStatementOfALambdaBlockIsReproducedByItsDeletion(): Void {
		final source: String = wrap([
			'	function m(): Void {',
			'		final g = d -> {',
			'			if (d) return 1;',
			'			return 2;',
			'		};',
			'	}'
		]);
		Assert.notNull(reproducing(source, made(source, 'm', 1, 100), ['if (d) return 1;', '{}']));
	}

	@:pin('control')
	@:killer('M-MUTANT-TAIL-RETURN-DELETED')
	public function testAReturnOrAThrowThatEndsTheMethodBodyIsNoStatementToDelete(): Void {
		final source: String = wrap([
			'	function t(x: Int): Int {',
			'		if (x > 0) {',
			'			return 1;',
			'		}',
			'		foo();',
			'		return x;',
			'	}',
			'',
			'	function u(x: Int): Int {',
			'		foo();',
			'		throw "no";',
			'	}'
		]);
		final deleted: String -> Array<String> = method ->
			sorted([ for (m in made(source, method, 1, 100)) if (m.mutator == MutantOperators.DELETE_STATEMENT) m.address.site ]);
		Assert.same(sorted(['IfStmt:0', 'ReturnStmt:0', 'ExprStmt:0']), deleted('t'));
		Assert.same(['ExprStmt:0'], deleted('u'));
	}

	@:pin('control')
	@:killer('M-MUTANT-NULL-ANY-ARGUMENT')
	public function testAnArgumentTakesTheAbsentValueWhereACalleeInAnotherFileWritesItsParameterNullable(): Void {
		final source: String = wrap([
			'	function f(a: Int): Void {',
			'		B.take(a);',
			'		B.keep(a);',
			'		B.take(null);',
			'	}'
		]);
		Assert.same(['argument-null B.take(a) -> B.take(null)'], absences(source, 'f'));
	}

	@:pin('control')
	@:killer('M-MUTANT-NULL-NON-NULL-INITIALIZER')
	public function testALocalWrittenNullableTakesTheAbsentValueOnlyWhenItsOwnValueIsNullable(): Void {
		final source: String = wrap([
			'	function f(): Void {',
			'		final n: Null<Int> = B.maybe();',
			'		final m: Null<Int> = B.sure();',
			'		final u = B.maybe();',
			'		final k: Int = B.sure();',
			'	}'
		]);
		Assert.same(['initializer-null final n: Null<Int> = B.maybe(); -> final n: Null<Int> = null;'], absences(source, 'f'));
	}

	@:pin('control')
	@:killer('M-MUTANT-NULL-DISK-TEXT')
	public function testARangeTypesItsChangedFilesAsTheTipHasThemAndTheRestOfTheProjectAsTheTreeHoldsIt(): Void {
		final give: String -> String = param -> 'package pkg;\n\nclass C {\n\tpublic static function give(x: $param): Void {}\n}\n';
		final report: String = [
			'changed against HEAD~1..HEAD: 2 file(s) — declarations 2',
			'M src/pkg/A.hx  declarations  +2 -0',
			'    ~ FnMember:f  +2 -0',
			'M src/pkg/C.hx  declarations  +1 -1',
			'    ~ FnMember:give  +1 -1',
			''
		].join('\n');
		final project: Map<String, String> = [
			'apq.json' => '{"resolutionRoots": ["src"]}\n',
			'src/pkg/B.hx' => CALLEE,
			'src/pkg/C.hx' => give('Int'),
			'src/pkg/A.hx' => wrap(['	function f(a: Int): Void {', '		B.keep(a);', '	}'])
		];
		final tip: Map<String, String> = [
			'src/pkg/C.hx' => give('Null<Int>'),
			'src/pkg/A.hx' => wrap([
				'	function f(a: Int): Void {',
				'		B.keep(a);',
				'		B.take(a);',
				'		C.give(a);',
				'	}'
			])
		];
		withCommits(project, tip, report, (repo, hxq) -> {
			// the tree moved on past the tip: a changed file is still read as the tip has it
			File.saveContent(Path.join([repo, 'src/pkg/C.hx']), give('Int'));
			switch MutantOperators.planOf(repo, hxq, 'HEAD~1', 'HEAD') {
				case Left(why): Assert.fail(why);
				case Right(plan): Assert.same([
					'argument-null B.take(a) -> B.take(null)',
					'argument-null C.give(a) -> C.give(null)'
				], absent(plan.mutants));
			}
		});
	}

	@:pin('control')
	@:killer('M-AUTO-PIN-CHANGED-LINES-ONLY')
	public function testAnAutoPinPlansTheUnchangedLinesOfItsMemberAlongsideTheOrdinaryRange(): Void {
		final controls: Array<AutoKiller> = [
			for (name in [
				'auto:pkg.A.f',
				'auto:pkg.A.absent',
				'auto:pkg.Missing.f',
				'auto:pkg.Helper.f',
				'auto:pkg.Malformed.f'
			]) {
				AutoKillerReader.parse(name) ?? throw new haxe.Exception('the pin target did not parse');
			}
		];
		final tip: Map<String, String> = [
			'src/pkg/A.hx' => RANGE_TIP,
			'test/pkg/Helper.hx' => 'package pkg; class Helper { public static function f(): Int return 2; }',
			'src/pkg/Malformed.hx' => 'package pkg; class Malformed {'
		];
		withCommits(
			['src/pkg/A.hx' => RANGE_BASE],
			tip, RANGE_REPORT, (repo, hxq) -> switch MutantOperators.planOf(repo, hxq, 'HEAD~1', 'HEAD', controls) {
				case Left(why): Assert.fail(why);
				case Right(plan):
					Assert.isTrue(plan.mutants.length > 0);
					Assert.same(['ExprStmt:0 delete-statement'], sites(plan.controlMutants));
					Assert.equals('foo(a);', plan.controlMutants[0].find.trim());
					Assert.isTrue(plan.unmapped.exists(row -> row.startsWith('pkg.A.absent\tdeclared 0 times')));
					Assert.isTrue(plan.unmapped.contains('pkg.Missing.f\tno composable source at the commit'));
					Assert.isTrue(plan.unmapped.contains('pkg.Helper.f\tno composable source at the commit'));
					Assert.isTrue(plan.unmapped.contains('pkg.Malformed.f\tno composable source at the commit'));
			}
		);
	}

	/** A launcher whose `changed` report fails gives no plan: the refusal names the range and quotes what the launcher said. */
	public function testAFailedChangedReportIsRefusedNamingTheRange(): Void {
		withRange((repo, shim) -> {
			File.saveContent(Path.join([shim, LauncherEnv.LAUNCHER]), 'echo "no such revision" >&2\nexit 3\n');
			switch MutantOperators.planOf(repo, shim, 'HEAD~1', 'HEAD') {
				case Left(why):
					Assert.stringContains('changed HEAD~1..HEAD failed', why);
					Assert.stringContains('no such revision', why);
				case Right(_): Assert.fail('a failed report planned mutants');
			}
		});
	}

	/** `lines` as the body of the class `A` of the module `pkg.A`, which starts on line 4. */
	private static function wrap(lines: Array<String>): String {
		return ['package pkg;', '', 'class A {'].concat(lines).concat(['}', '']).join('\n');
	}

	private static function parse(source: String): QueryNode {
		final root: Null<QueryNode> = ParseGate.parseOrNull(new HaxeQueryPlugin(), source);
		if (root == null) throw 'the fixture does not parse';
		return root;
	}

	/** The mutants of `method` of the fixture `source` on the lines `from` to `to`. */
	private static function made(source: String, method: String, from: Int, to: Int): Array<Mutant> {
		return switch MutantOperators.ofMethod(TYPE, method, source, parse(source), [{ from: from, to: to }]) {
			case Left(why): throw why;
			case Right(found): found;
		}
	}

	/** What each return mutant of `method` puts in place of its find. */
	private static function returns(source: String, method: String): Array<String> {
		return [ for (m in made(source, method, 1, 100)) if (m.mutator.indexOf('return-') == 0) m.replace ];
	}

	private static function sites(mutants: Array<Mutant>): Array<String> {
		return sorted(mutants.map(m -> '${m.address.site} ${m.mutator}'));
	}

	private static function sorted(rows: Array<String>): Array<String> {
		final copy: Array<String> = rows.copy();
		copy.sort(Compare.compareString);
		return copy;
	}

	/** The site and operator of the first mutant whose method has the shape the hand cut `sections` gives `m`. */
	private static function reproducing(source: String, mutants: Array<Mutant>, sections: Array<String>): Null<String> {
		final shape: Null<String> = MutantOperators.shapeAfter(source, TYPE, 'm', sections);
		final found: Null<Mutant> = mutants.find(m -> MutantOperators.shapeAfter(source, TYPE, 'm', [m.find, m.replace]) == shape);
		return found == null ? null : '${found.address.site} ${found.mutator}';
	}

	/** A repository whose last commit is the range fixture, and a stand-in `hxq` that prints its report. */
	private static function withRange(body: (repo: String, hxq: String) -> Void): Void {
		withCommits(
			['src/pkg/A.hx' => RANGE_BASE], ['src/pkg/A.hx' => RANGE_TIP, 'test/testkit/arms/pkg.json' => RANGE_ARMS],
			RANGE_REPORT, body
		);
	}

	private static function git(repo: String, words: Array<String>): Void {
		cmd('git -c user.name=t -c user.email=t@t -c commit.gpgsign=false -C $repo $words').run().check();
	}

	/** Each statement deletion of `method`: its site, its find and what it leaves. */
	private static function deletions(source: String, method: String): Array<String> {
		return [
			for (m in made(source, method, 1, 100))
				if (m.mutator == MutantOperators.DELETE_STATEMENT) '${m.address.site} ${m.find} -> ${m.replace}'
		];
	}

	/**
	 * The absent-value mutants of `method` of `source`, typed over an index holding it as `src/pkg/A.hx` beside `CALLEE`: each
	 * as `<operator> <find> -> <replace>`.
	 */
	private static function absences(source: String, method: String): Array<String> {
		final file: String = 'src/pkg/A.hx';
		final index: SymbolIndex = IndexScope.over(
			[{ file: file, source: source }, { file: 'src/pkg/B.hx', source: CALLEE }], new HaxeQueryPlugin()
		);
		return switch MutantOperators.ofMethod(TYPE, method, source, parse(source), [{ from: 1, to: 100 }], { file: file, index: index }) {
			case Left(why): throw why;
			case Right(found): absent(found);
		}
	}

	/** The absent-value mutants of `mutants`, each as `<operator> <find> -> <replace>`. */
	private static function absent(mutants: Array<Mutant>): Array<String> {
		final operators: Array<String> = [MutantOperators.ARGUMENT_NULL, MutantOperators.INITIALIZER_NULL];
		return sorted([ for (m in mutants) if (operators.contains(m.mutator)) '${m.mutator} ${m.find} -> ${m.replace}' ]);
	}

	/** A repository of two commits, the files of `base` (path => text) and then those of `tip`, and a stand-in `hxq` printing `report`. */
	private static function withCommits(
		base: Map<String, String>, tip: Map<String, String>, report: String, body: (repo: String, hxq: String) -> Void
	): Void {
		TempDir.with(dir -> {
			final repo: String = dir.file('repo');
			FileSystem.createDirectory(repo);
			git(repo, ['init', '-q', '-b', 'main']);
			for (commit => files in [base, tip]) {
				for (path => text in files) {
					final full: String = Path.join([repo, path]);
					FileSystem.createDirectory(Path.directory(full));
					File.saveContent(full, text);
				}
				git(repo, ['add', '.']);
				git(repo, ['commit', '-q', '-m', 'commit $commit']);
			}
			final shim: String = dir.file('shim');
			FileSystem.createDirectory(Path.join([shim, 'bin']));
			File.saveContent(Path.join([shim, LauncherEnv.LAUNCHER]), 'cat <<\'REPORT\'\n${report}REPORT\n');
			body(repo, shim);
		});
	}

}
