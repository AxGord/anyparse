package unit.query;

import anyparse.query.Cases;
import anyparse.query.GrammarPlugin;
import anyparse.query.ParseGate;
import anyparse.query.QueryNode;

/**
 * `Cases.find` answers `apq cases <name>`: a `case` arm whose pattern names the target. The whole-pattern
 * wildcard is the grammar's own node, and it answers to the wildcard's spelling as the bare `_` once did.
 */
class CasesTest extends Test {

	@:pin('control')
	@:killer('M-CASES-WILDCARD-NODE')
	public function testTheWildcardNodeAnswersToTheWildcardSpelling(): Void {
		final plugin: GrammarPlugin = new HaxeQueryPlugin();
		final shape: RefShape = plugin.refShape();
		final tree: Null<QueryNode> = ParseGate.parseOrNull(
			plugin,
			'class C {\n\tfunction f(x: Int) {\n\t\tswitch (x) {\n\t\t\tcase 1: 0;\n\t\t\tcase _ if (g): 1;\n\t\t\tcase _ | 2: 2;\n'
			+ '\t\t\tcase _: 3;\n\t\t}\n\t}\n}\n'
		);
		if (tree == null) throw 'the probe source does not parse';
		final hits: Array<CasesHit> = Cases.find(shape.wildcardPatternName ?? '', tree, shape);
		Assert.same([shape.wildcardPatternKind, shape.plainCasePatternKind, shape.wildcardPatternKind], hits.map(hit -> hit.patternKind));
		Assert.equals(0, Cases.find('g', tree, shape).length);
	}

}
