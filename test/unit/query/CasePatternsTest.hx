package unit.query;

import anyparse.query.CasePatterns;
import anyparse.query.GrammarPlugin;
import anyparse.query.ParseGate;
import anyparse.query.QueryNode;

using anyparse.util.Arrays;

/**
 * `CasePatterns.isWildcard` is the one answer to "is this case pattern the whole-pattern `_`": the
 * grammar's wildcard node. `_` inside a constructor argument or an or-pattern side does not make
 * the whole pattern the wildcard, and a guard is a sibling the predicate never sees.
 * `CasePatterns.isElement` is the one answer to "is this node a case pattern element": the plain
 * wrapper or the wildcard node a `case A, B:` label counts and walks, never a `var x` capture.
 */
class CasePatternsTest extends Test {

	@:pin('control')
	@:killer('M-WILDCARD-NEVER')
	public function testBareWildcardIsTheWildcard(): Void {
		Assert.isTrue(wildcardAt('case _: 0;'));
	}

	@:pin('control')
	@:killer('M-WILDCARD-IGNORES-NAME')
	public function testCaptureIsNotTheWildcard(): Void {
		Assert.isFalse(wildcardAt('case x: 0;'));
	}

	@:pin('guard')
	public function testOrPatternIsNotTheWildcard(): Void {
		Assert.isFalse(wildcardAt('case _ | 1: 0;'));
	}

	@:pin('guard')
	public function testWildcardInsideConstructorIsNotTheWildcard(): Void {
		Assert.isFalse(wildcardAt('case Some(_): 0;'));
	}

	@:pin('guard')
	public function testGuardIsASiblingTheNodeNeverSees(): Void {
		Assert.isTrue(wildcardAt('case _ if (g): 0;'));
	}

	@:pin('control')
	@:killer('M-WILDCARD-EMPTY-PATTERN')
	public function testNodeWithoutAPatternChildIsNotTheWildcard(): Void {
		final shape: RefShape = new HaxeQueryPlugin().refShape();
		final branch: QueryNode = armOf('default:', shape.defaultBranchKind);
		Assert.equals(0, branch.children.length);
		Assert.isFalse(CasePatterns.isWildcard(branch, shape));
	}

	@:pin('control')
	@:killer('M-ELEMENT-NEVER')
	public function testPlainPatternIsAnElement(): Void {
		final shape: RefShape = new HaxeQueryPlugin().refShape();
		final run: Array<QueryNode> = CasePatterns.patternRun(armOf('case x: 0;', shape.caseBranchKind), shape);
		Assert.equals(1, run.length);
		Assert.isTrue(CasePatterns.isElement(run[0], shape));
	}

	@:pin('control')
	@:killer('M-ELEMENT-ANY')
	public function testNodeThatIsNoPatternIsNotAnElement(): Void {
		final shape: RefShape = new HaxeQueryPlugin().refShape();
		Assert.isFalse(CasePatterns.isElement(armOf('default:', shape.defaultBranchKind), shape));
		Assert.isFalse(CasePatterns.isElement(armOf('case x: 0;', shape.caseBranchKind), shape));
	}

	@:pin('control')
	@:killer('M-ELEMENT-BINDER')
	public function testVarCaptureIsInTheRunButNoElement(): Void {
		final shape: RefShape = new HaxeQueryPlugin().refShape();
		final run: Array<QueryNode> = CasePatterns.patternRun(armOf('case var y: 0;', shape.caseBranchKind), shape);
		Assert.equals(1, run.length);
		Assert.isFalse(CasePatterns.isElement(run[0], shape));
	}

	@:pin('control')
	@:killer('M-ELEMENT-NO-WILDCARD')
	public function testWildcardNodeIsAnElement(): Void {
		final shape: RefShape = new HaxeQueryPlugin().refShape();
		final arm: QueryNode = armOf('case _, 1: 0;', shape.caseBranchKind);
		final run: Array<QueryNode> = CasePatterns.patternRun(arm, shape);
		Assert.equals(2, run.length);
		Assert.equals(shape.wildcardPatternKind, run[0].kind);
		Assert.isTrue(CasePatterns.isElement(run[0], shape));
	}

	private static function wildcardAt(arm: String): Bool {
		final shape: RefShape = new HaxeQueryPlugin().refShape();
		final run: Array<QueryNode> = CasePatterns.patternRun(armOf(arm, shape.caseBranchKind), shape);
		Assert.equals(1, run.length);
		return CasePatterns.isWildcard(run[0], shape);
	}

	private static function armOf(arm: String, kind: Null<String>): QueryNode {
		final tree: Null<QueryNode> = ParseGate.parseOrNull(
			new HaxeQueryPlugin(), 'class C {\n\tfunction f(x: Int) {\n\t\tswitch (x) {\n\t\t\t$arm\n\t\t}\n\t}\n}\n'
		);
		final found: Null<QueryNode> = tree == null ? null : firstOfKind(tree, kind);
		if (found == null) throw 'no $kind in the probe source';
		return found;
	}

	private static function firstOfKind(node: QueryNode, kind: Null<String>): Null<QueryNode> {
		return node.kind == kind ? node : node.children.findMap(child -> firstOfKind(child, kind));
	}

}
