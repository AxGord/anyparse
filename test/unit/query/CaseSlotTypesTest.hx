package unit.query;

import anyparse.query.CaseSlotTypes;
import anyparse.query.QueryNode;
import anyparse.query.SymbolIndex;

/** A switch subject's type is read wherever the shared walk types it, a type the walk composes included. */
@:nullSafety(Strict) class CaseSlotTypesTest extends Test {

	private static final FILE: String = 'p/C.hx';

	@:pin('control')
	@:killer('M-CASESLOT-CONSTRUCTS-DROPPED')
	public function testAComposedSubjectHasTheTypeTheGrammarWrites(): Void {
		Assert.equals('Array<Int>', subjectSource('xs'), 'an array of its elements\' type');
		Assert.equals('Null<Int>', subjectSource('one'), 'a choice that may be null');
	}

	public function testANamedSubjectHasItsDeclaredType(): Void {
		Assert.equals('Null<Int>', subjectSource('m'));
	}

	/** The type source `CaseSlotTypes` gives the subject `written` of a switch. */
	private static function subjectSource(written: String): Null<String> {
		final plugin: HaxeQueryPlugin = new HaxeQueryPlugin();
		final text: String = 'package p;\n\nclass C {\n\n\tfunction f(q: Bool, n: Int, m: Null<Int>): Void {\n\t\tfinal xs = [n, 1];\n'
			+ '\t\tfinal one = q ? m : 1;\n\t\tswitch ($written) {\n\t\t\tcase _:\n\t\t}\n\t}\n\n}\n';
		final root: QueryNode = plugin.parseFile(text);
		final from: Int = text.indexOf('($written)');
		var subject: Null<QueryNode> = null;
		function walk(node: QueryNode): Void {
			if (node.span?.from == from || node.span?.from == from + 1) subject = subject ?? node;
			for (c in node.children) walk(c);
		}
		walk(root);
		final index: SymbolIndex = SymbolIndex.build([{ file: FILE, source: text }], plugin);
		final found: Null<QueryNode> = subject;
		return found == null ? null : new CaseSlotTypes(FILE, text, root, plugin, plugin, index).subjectType(found)?.source;
	}

}
