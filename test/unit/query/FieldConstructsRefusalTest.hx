package unit.query;

import anyparse.query.CanonicalEdit.EditResult;
import anyparse.query.CtorFieldFold;
import anyparse.query.EncapsulateField;
import anyparse.query.GrammarPlugin;
import anyparse.query.MoveMember;
import anyparse.query.MoveSymbol.MoveResult;
import anyparse.query.QueryNode;
import anyparse.runtime.Span;
import unit.check.haxe.expressions.RefusingConstructsPlugin;

using StringTools;
using anyparse.util.Arrays;

/**
 * The ops that build a property with its accessors, a via field wired to a new instance, a scaffolded constructor or a null
 * fallback ask the grammar's `Constructs` for them; a grammar that builds none gets a refusal, or no fold, instead of text the op
 * spelled itself.
 */
@:nullSafety(Strict) class FieldConstructsRefusalTest extends Test {

	private static final MODEL: String = 'package pkg;\n\nclass Model {\n\tpublic var count:Int = 0;\n\n\tpublic function new() {}\n}\n';

	private static final SRC: String = 'package pkg;\n\nclass A {\n\tprivate final _k:Int;\n\n\tpublic function new(k:Int) {\n\t\t_k = k;\n'
		+ '\t}\n\n\tfunction run():Int\n\t\treturn m();\n\n\tfunction m():Int\n\t\treturn _k + 1;\n}\n';

	private static final DEST: String = 'package pkg;\n\nclass B {\n\tpublic function new() {}\n}\n';
	private static final FOLD: String = 'class C { private var _n:Int = 5; public function new(?n:Int) { if (n != null) _n = n; } }';

	/** `encapsulate-field` refuses where the grammar builds no property, rather than writing the field back as it was. */
	@:pin('control')
	@:killer('M-ENCAPSULATE-PROPERTY-REFUSAL')
	public function testAPropertyTheGrammarCannotBuildRefusesTheEncapsulation(): Void {
		Assert.isTrue(encapsulate(new HaxeQueryPlugin()).match(Ok(_)), 'the real grammar encapsulates it');
		for (plugin in [new RefusingConstructsPlugin(_ -> null), refusingFields()]) switch encapsulate(plugin) {
			case Ok(_):
				Assert.fail('expected a refusal');
			case Err(message):
				Assert.isTrue(message.contains('the grammar builds no property'), message);
		}
	}

	/** A `--scaffold` move refuses where the grammar builds no via field wired to a new destination. */
	@:pin('control')
	@:killer('M-SCAFFOLD-VIA-REFUSAL')
	public function testAViaFieldTheGrammarCannotBuildRefusesTheScaffold(): Void {
		Assert.isTrue(scaffold(new HaxeQueryPlugin()).match(Ok(_, _)), 'the real grammar scaffolds it');
		assertMoveRefused(scaffold(refusingFields()), 'the grammar builds no via field');
	}

	/** A `--scaffold` move refuses where the grammar builds no field or constructor for the destination. */
	@:pin('control')
	@:killer('M-SCAFFOLD-DEST-REFUSAL')
	public function testADestinationTheGrammarCannotScaffoldRefusesTheMove(): Void {
		assertMoveRefused(
			scaffold(new RefusingConstructsPlugin(c -> new RefusingConstructs(c, ['Int'], []))),
			'the grammar builds no fields and constructor to scaffold'
		);
	}

	/** The null-guarded constructor default folds only where the grammar builds the null fallback. */
	@:pin('control')
	@:killer('M-CTOR-FIELD-FOLD-COALESCE-REFUSAL')
	public function testANullFallbackTheGrammarCannotBuildFoldsNothing(): Void {
		final span: Span = varSpan(FOLD);
		Assert.notNull(CtorFieldFold.ctorConditionalDefaultFinalEdits(FOLD, span, new HaxeQueryPlugin()), 'the real grammar folds it');
		for (plugin in [new RefusingConstructsPlugin(_ -> null), refusingFields()])
			Assert.isNull(CtorFieldFold.ctorConditionalDefaultFinalEdits(FOLD, span, plugin));
	}

	private static function encapsulate(plugin: GrammarPlugin): EditResult {
		return EncapsulateField.encapsulate(MODEL, 'Model', 'count', true, plugin);
	}

	private static function scaffold(plugin: GrammarPlugin): MoveResult {
		return MoveMember.move(
			'pkg/A.hx', 'A', ['m'],
			'B', null, false, true, [{ file: 'pkg/A.hx', source: SRC }, { file: 'pkg/B.hx', source: DEST }], plugin, plugin.typeRefShape()
		);
	}

	private static function assertMoveRefused(result: MoveResult, reason: String): Void {
		switch result {
			case Ok(_, _):
				Assert.fail('expected a refusal');
			case Err(message):
				Assert.isTrue(message.contains(reason), message);
		}
	}

	private static function refusingFields(): GrammarPlugin {
		return new RefusingConstructsPlugin(c -> new RefusingConstructs(c, [], [], false, false, false, false, true));
	}

	private static function varSpan(source: String): Span {
		final span: Null<Span> = findKind(new HaxeQueryPlugin().parseFile(source), 'VarMember')?.span;
		if (span == null) throw 'no variable member in $source';
		return span;
	}

	private static function findKind(node: QueryNode, kind: String): Null<QueryNode> {
		return node.kind == kind ? node : node.children.findMap(child -> findKind(child, kind));
	}

}
