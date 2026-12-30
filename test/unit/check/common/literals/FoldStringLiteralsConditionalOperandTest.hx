package unit.check.common.literals;

import anyparse.check.Check;
import anyparse.query.CanonicalEdit;

using Lambda;

/** One source of a fixture tree. */
private typedef SourceFile = { var file: String; var source: String; };

/**
 * A chain with a CONDITIONAL operand (`c ? a : b`, `if (c) a else b`) in a project where some type overloads `+`. The operand
 * takes its type from its branches and from what its position expects of it, and a chain inside a branch is one of its own,
 * judged also where the chain around it is refused. `lib.Dir` overloads `+`: under it 4.3.7 `--interp` prints `b/x/y` for
 * `final d: Dir = (c ? 'b' : '') + 'x' + 'y'` and `bxy` for the same chain expected to be a `String`.
 */
class FoldStringLiteralsConditionalOperandTest extends Test {

	/** What a finding whose operand is not typed says. */
	private static final REFUSED: String = 'overloads the concatenation operator';

	/** An overloader of `+`, so that the operator gate asks at all. */
	private static final DIR: String = 'package lib;\n\nabstract Dir(String) from String to String {\n\n'
		+ '\t@:op(A + B) public inline function add(a: String): Dir return cast this + \'/\' + a;\n\n}\n';

	/** The base the fields are inherited from. */
	private static final FIELD: String = 'package u;\n\nclass Field {\n\n\tpublic var name: String;\n\n\tprivate var model: Model;\n\n}\n\n'
		+ 'class Model {\n\n\tpublic var name: String;\n\n\tpublic function put(s: String): String {\n\t\treturn s;\n\t}\n\n}\n';

	/** The reported shape: inherited `String` fields and two conditionals, one with a chain of its own in a branch. */
	@:pin('control')
	@:killer('M-OPSEL-CONDITIONAL-UNREAD', 'M-OPSEL-TERNARY-KIND-MISSING')
	public function testInheritedFieldsAndConditionalsMerge(): Void {
		final source: String = use(
			'String',
			'\'<input \' + (cl != null ? \'class="\' + cl + \'" \' : \'\') + \'name="\' + model.name + \'.\' + act + \'.\' + name'
			+ '\n\t\t\t+ \'" type="checkbox" value="on" \' + (value != \'on\' ? \'\' : \'checked\') + \'/>\''
		);
		// the outer chain first, then the one inside a branch
		final once: String = CanonicalEdit.applyEdits(
			source, CheckFixture.fixRun(new FoldStringLiterals(), files(source), 'u/Use.hx').edits
		);
		final after: String = CanonicalEdit.applyEdits(once, CheckFixture.fixRun(new FoldStringLiterals(), files(once), 'u/Use.hx').edits);
		Assert.equals(
			'\'<input \' + (cl != null ? \'class="$$cl" \' : \'\') + \'name="$${model.name}.$$act.$$name" type="checkbox" value="on" \''
			+ ' + (value != \'on\' ? \'\' : \'checked\') + \'/>\'',
			~/\s+/g.replace(after.substring(after.indexOf('return ') + 'return '.length, after.indexOf(';\n\t}')), ' ')
		);
	}

	/** A conditional is typed by what its branches are, through nested conditionals and chains. */
	@:pin('control')
	@:killer('M-OPSEL-CONDITIONAL-UNREAD', 'M-EXPECTED-OPERATOR-STOPS')
	public function testAConditionalTakesTheTypeOfItsBranches(): Void {
		assertVerdicts(['' => 1], 'String', '(c ? \'b\' : act) + \'x\' + \'y\'');
		assertVerdicts(['' => 1], 'String', '(if (c) \'b\' else act) + \'x\' + \'y\'');
		assertVerdicts(['' => 1], 'String', '\'a\' + (c ? \'b\' + (h ? act : \'q\') : name) + \'x\' + \'y\'');
		assertVerdicts(['' => 1], 'String', '(c ? (\'b\') : act) + \'x\' + \'y\'');
	}

	/** Only a conditional with both branches is typed by its parts: a call is not typed by its arguments, whatever their number. */
	@:pin('control')
	@:killer('M-OPSEL-ANY-OPERAND-CONDITIONAL')
	public function testOnlyATwoBranchConditionalIsTypedByItsParts(): Void {
		assertVerdicts([REFUSED => 1], 'String', 'mystery(\'k\', act) + \'x\' + \'y\'');
		assertVerdicts([REFUSED => 1], 'String', '(if (c) \'b\') + \'x\' + \'y\'');
	}

	/** A chain inside an operand of a chain that merges waits for the next pass; what follows a conditional region does not. */
	@:pin('control')
	@:killer('M-FOLD-PROVEN-OPERANDS-OPEN')
	public function testAProvenChainIsReportedOnce(): Void {
		assertVerdicts(['' => 1], 'String', '\'x\' + \'y\' + (c ? \'k=\' + act + \'!\' : \'\')');
		assertVerdicts(['' => 2], 'String', '\'h\' + #if flash \'b\' + act + \'z\' + #end model.put(\'k=\' + act + \'!\')');
	}

	/** A branch that is not typed, or one of the overloading type, leaves the operand unproven. */
	@:pin('control')
	@:killer('M-OPSEL-CONDITIONAL-ONE-BRANCH')
	public function testABranchThatIsNotProvenKeepsTheRefusal(): Void {
		assertVerdicts([REFUSED => 1], 'String', '(c ? \'b\' : mystery) + \'x\' + \'y\'');
		assertVerdicts([REFUSED => 1], 'String', '(c ? \'b\' : dir) + \'x\' + \'y\'');
		assertVerdicts([], 'String', '(c ? dir : dir) + \'x\' + \'y\'');
	}

	/** The type a position expects reaches a conditional through the chain, so an overloading one refuses `String` branches. */
	@:pin('control')
	@:killer('M-OPSEL-CONDITIONAL-EXPECTATION-UNREAD')
	public function testTheExpectedTypeReachesTheConditional(): Void {
		assertVerdicts([REFUSED => 1], 'lib.Dir', '(c ? \'b\' : \'\') + \'x\' + \'y\'');
		assertVerdicts([REFUSED => 1], 'Null<lib.Dir>', '\'x\' + \'y\' + (c ? \'b\' : \'\')');
		assertVerdicts([REFUSED => 1], 'lib.Dir', 'c ? (h ? \'b\' : \'\') + \'x\' + \'y\' : act');
		assertVerdicts([REFUSED => 1], 'String', 'mystery(\'x\' + \'y\' + (c ? \'b\' : \'\'))');
	}

	/** A local written with no type expects nothing of its initializer. */
	@:pin('control')
	@:killer('M-OPEXP-UNTYPED-LOCAL-UNKNOWN')
	public function testAnUntypedLocalExpectsNothing(): Void {
		final head: String = 'final s = \'x\' + \'y\' + (c ? \'b\' : \'\');\n\t\t';
		assertVerdicts(['' => 1], 'String', 's', head);
		assertVerdicts([REFUSED => 1], 'String', 's', head.split('final s').join('final s: lib.Dir'));
	}

	/** A chain in an operand of a refused chain is judged by its own operands, and the refused one is reported once. */
	@:pin('control')
	@:killer('M-FOLD-REFUSED-OPERANDS-HIDDEN')
	public function testAChainInsideARefusedOneIsJudgedAlone(): Void {
		assertVerdicts([REFUSED => 1, '' => 1], 'String', 'mystery + \'x\' + \'y\' + (c ? \'k=\' + act + \'!\' : \'\')');
		assertVerdicts([REFUSED => 1, '' => 1], 'String', 'mystery + \'x\' + \'y\' + model.put(\'k=\' + act + \'!\')');
		assertVerdicts([REFUSED => 2], 'String', 'mystery + \'x\' + \'y\' + (c ? \'k=\' + mystery + \'!\' : \'\')');
		// a run of operands inside a conditional-compilation branch is planned by its own decomposition
		assertVerdicts(
			[REFUSED => 1, '' => 1], 'String', '\'h\' + #if flash \'b\' + mystery + model.put(\'k=\' + act + \'!\') + \'z\' + #end \'t\''
		);
	}

	/** A fix that proves the outer chain after all edits it alone: its text holds the inner one as it was written. */
	@:pin('control')
	@:killer('M-FOLD-NESTED-EDITS-OVERLAP')
	public function testAnOuterChainTheFixProvesIsTheOnlyEdit(): Void {
		final source: String = use('String', 'mystery + \'x\' + \'y\' + (c ? \'k=\' + act + \'!\' : \'\')');
		final check: Check = new FoldStringLiterals();
		final found: Array<Violation> = CheckFixture.violationsIn(check, files(source)).filter(v -> v.file == 'u/Use.hx');
		Assert.equals(2, found.length);
		final known: Array<SourceFile> = files(source.split('far.Mystery').join('String'));
		// the finding's spans hold in a source whose one difference stands behind them
		Assert.equals(source.indexOf('return '), known[0].source.indexOf('return '));
		Assert.same(
			['\'$${mystery}xy\' + (c ? \'k=\' + act + \'!\' : \'\')'], CheckFixture.fixIn(check, known, found, 'u/Use.hx').map(e -> e.text)
		);
	}

	/** Asserts how many findings `expr`, returned as `result` after `head`, draws per message part (`''`: fixable), and no other. */
	private function assertVerdicts(expected: Map<String, Int>, result: String, expr: String, head: String = ''): Void {
		final run: FixRun = CheckFixture.fixRun(new FoldStringLiterals(), files(use(result, expr, head)), 'u/Use.hx');
		final refused: Int = run.violations.count(v -> v.message.indexOf(REFUSED) != -1);
		Assert.equals(expected[REFUSED] ?? 0, refused, 'refused findings of $expr');
		Assert.equals(expected[''] ?? 0, run.violations.length - refused, 'fixable findings of $expr');
		Assert.equals(expected[''] ?? 0, run.edits.length, 'edits of $expr');
	}

	/** `source` as the using file, beside the overloader and the base class. */
	private static function files(source: String): Array<SourceFile> {
		return [
			{ file: 'u/Use.hx', source: source },
			{ file: 'lib/Dir.hx', source: DIR },
			{ file: 'u/Field.hx', source: FIELD }
		];
	}

	/** A subclass of `Field` whose method returns `expr` as a `result`, `mystery` being of a type no index holds. */
	private static function use(result: String, expr: String, head: String = ''): String {
		return 'package u;\n\nclass Use extends Field {\n\n\tpublic function f(cl: String, act: String, value: String, c: Bool, h: Bool, '
			+ 'dir: lib.Dir): $result {\n\t\t${head}return $expr;\n\t}\n\n\tpublic var mystery: far.Mystery;\n\n}\n';
	}

}
