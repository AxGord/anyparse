package unit.grammar.haxe;

import anyparse.grammar.haxe.query.HaxeQueryPlugin;
import anyparse.grammar.haxe.stmt.HxCaseBranch;
import anyparse.grammar.haxe.stmt.HxCasePatternBody;
import anyparse.grammar.haxe.stmt.HxStatement;
import anyparse.query.CasePatterns;
import anyparse.query.GrammarPlugin;
import anyparse.query.ParseGate;
import anyparse.query.QueryNode;
import utest.Assert;

using anyparse.util.Arrays;

/**
 * The case-pattern wildcard: a lone `_` followed by `:`, `,` or the guard keyword `if` is the grammar's
 * own `HxCasePatternBody.Wildcard` node; a `_` anywhere else (an or-pattern side, an extractor, a
 * constructor argument, a longer name) stays an identifier inside a `Plain` pattern. The writer emits
 * the node as `_`, so a switch round-trips byte-identically.
 */
class HxCaseWildcardPatternSliceTest extends HxTestHelpers {

	@:pin('control')
	@:killer('M-WILDCARD-CTOR-LIT')
	public function testLoneWildcardBeforeColonIsTheNode(): Void {
		Assert.same(['Wildcard'], patternKinds('case _: 0;'));
	}

	@:pin('control')
	@:killer('M-WILDCARD-CTOR-NO-IF')
	public function testWildcardBeforeGuardIsTheNode(): Void {
		Assert.same(['Wildcard'], patternKinds('case _ if (g): 0;'));
	}

	@:pin('control')
	@:killer('M-WILDCARD-CTOR-NO-COMMA')
	public function testWildcardBeforeCommaIsTheNode(): Void {
		Assert.same(['Wildcard', 'Plain'], patternKinds('case _, 1: 0;'));
		Assert.same(['Plain', 'Wildcard'], patternKinds('case 1, _: 0;'));
	}

	@:pin('control')
	@:killer('M-WILDCARD-CTOR-ANY-FOLLOWER')
	public function testWildcardBeforeAnyOtherTokenStaysAPlainPattern(): Void {
		Assert.same(['Plain'], patternKinds('case _ | 1: 0;'));
		Assert.same(['Plain'], patternKinds('case _ => v: 0;'));
		Assert.same(['Plain'], patternKinds('case Some(_): 0;'));
	}

	@:pin('guard')
	public function testLongerNameStartingWithTheWildcardIsAName(): Void {
		Assert.same(['Plain'], patternKinds('case _if: 0;'));
		Assert.same(['Plain'], patternKinds('case _x: 0;'));
	}

	@:pin('control')
	@:killer('M-WILDCARD-CTOR-LIT')
	public function testFastParserBuildsTheWildcardCtor(): Void {
		final body: Array<HxStatement> =
			fnBodyStmts(parseSingleFnDecl('class C { function f(x:Int):Void { switch (x) { case _: y(); } } }'));
		final branch: HxCaseBranch = switch body[0] {
			case SwitchStmt(stmt):
				switch stmt.cases[0] {
					case CaseBranch(b): b;
					case null, _: throw 'expected a case branch';
				}
			case null, _: throw 'expected a switch statement';
		};
		Assert.isTrue(branch.patterns[0].expr.match(HxCasePatternBody.Wildcard));
	}

	@:pin('control')
	@:killer('M-WILDCARD-CTOR-ANY-FOLLOWER')
	public function testWildcardWritesItsSpellingBack(): Void {
		final source: String = 'class C {\n\tfunction f(x:Int) {\n\t\tswitch (x) {\n\t\t\tcase _ if (g): y();\n\t\t\tcase _ | 1: y();\n'
			+ '\t\t\tcase _ => v: y();\n\t\t\tcase Some(_), _: y();\n\t\t\tcase _ /* c */: y();\n\t\t\tcase _: // after\n\t\t\t\ty();\n'
			+ '\t\t\tdefault: f.bind(_, 1);\n\t\t}\n\t}\n}\n';
		Assert.equals(source, new HaxeQueryPlugin().writeRoundTrip(source));
	}

	private static function patternKinds(arm: String): Array<String> {
		final plugin: GrammarPlugin = new HaxeQueryPlugin();
		final tree: Null<QueryNode> = ParseGate.parseOrNull(
			plugin, 'class C {\n\tfunction f(x: Int) {\n\t\tswitch (x) {\n\t\t\t$arm\n\t\t}\n\t}\n}\n'
		);
		final shape: RefShape = plugin.refShape();
		final branch: Null<QueryNode> = tree == null ? null : firstOfKind(tree, shape.caseBranchKind);
		if (branch == null) throw 'no case branch in the probe source';
		return CasePatterns.patternRun(branch, shape).map(pattern -> pattern.kind);
	}

	private static function firstOfKind(node: QueryNode, kind: Null<String>): Null<QueryNode> {
		return node.kind == kind ? node : node.children.findMap(child -> firstOfKind(child, kind));
	}

}
