package unit.macro;

import anyparse.macro.AnnotationKeys;
import haxe.macro.Expr;

final class DeferredFixtureValidation {

	public static macro function diagnostics(): ExprOf<Array<String>> {
		function metadata(tag: Expr): MetadataEntry {
			return switch tag.expr {
				case EMeta(entry, _): entry;
				case _: throw new Error('expected fixture metadata', tag.pos);
			};
		}

		function rule(kind: anyparse.core.ShapeTree.ShapeKind, tags: Array<Expr>): anyparse.core.ShapeTree.ShapeNode {
			final node: anyparse.core.ShapeTree.ShapeNode = new anyparse.core.ShapeTree.ShapeNode(kind);
			node.annotations[AnnotationKeys.BASE_TYPE_PATH] = 'Fixture';
			node.annotations[AnnotationKeys.BASE_META] = tags.map(metadata);
			return node;
		}

		function validate(nodes: Array<anyparse.core.ShapeTree.ShapeNode>, binary: Bool): String {
			final registry: anyparse.macro.StrategyRegistry = new anyparse.macro.StrategyRegistry();
			registry.register(new anyparse.macro.strategy.Deferred());
			registry.prepare();
			final shape: anyparse.macro.ShapeBuilder.ShapeResult = { root: '0', rules: [ for (i => node in nodes) Std.string(i) => node ] };
			return try {
				registry.runAnnotate(shape, new anyparse.core.LoweringCtx());
				anyparse.macro.DeferredLowering.enabled(shape, binary) ? 'enabled' : 'disabled';
			} catch (exception: Error) {
				exception.message;
			};
		}

		final declaration: anyparse.core.ShapeTree.ShapeNode = rule(Seq, [macro @:defer('Fixture.project') null]);
		final drain: anyparse.core.ShapeTree.ShapeNode = rule(Terminal, [macro @:drainDeferred('trigger', 'record') null]);
		final ctor: anyparse.core.ShapeTree.ShapeNode = rule(Seq, [macro @:defer('Fixture.project') null]);
		ctor.annotations[AnnotationKeys.BASE_CTOR] = 'Branch';
		final field: anyparse.core.ShapeTree.ShapeNode = new anyparse.core.ShapeTree.ShapeNode(Ref);
		field.annotations[AnnotationKeys.BASE_META] = [metadata(macro @:drainDeferred('trigger', 'record') null)];
		field.annotations[AnnotationKeys.BASE_FIELD_NAME] = 'field';
		final parent: anyparse.core.ShapeTree.ShapeNode = rule(Alt, []);
		parent.children.push(ctor);
		final struct: anyparse.core.ShapeTree.ShapeNode = rule(Seq, []);
		struct.children.push(field);

		final results: Array<String> = [
			validate([], false),
			validate([declaration, drain], false),
			validate([rule(Seq, [macro @:defer('Fixture.project') null])], false),
			validate([rule(Terminal, [macro @:drainDeferred('trigger', 'record') null])], false),
			validate([declaration, drain], true),
			validate([parent], false),
			validate([struct], false),
			validate([rule(Seq, [macro @:defer('project') null])], false),
			validate([rule(Seq, [macro @:defer('Fixture.project', 'extra') null])], false),
			validate([rule(Seq, [macro @:defer(42) null])], false),
			validate([
				rule(Terminal, [
					macro @:defer('Fixture.project') null,
					macro @:drainDeferred('trigger', 'record') null
				])
			], false),
			validate([rule(Terminal, [macro @:drainDeferred('trigger') null])], false),
			validate([rule(Terminal, [macro @:drainDeferred('trigger', 42) null])], false),
			validate([rule(Seq, [macro @:drainDeferred('trigger', 'record') null])], false),
			validate([
				rule(Terminal, [macro @:drainDeferred('trigger', 'record') null, macro @:re('record') null])
			], false),
			validate([
				rule(Terminal, [macro @:drainDeferred('trigger', 'record') null, macro @:scan('scanner') null])
			], false)
		];
		return macro $v{results};
	}

}
