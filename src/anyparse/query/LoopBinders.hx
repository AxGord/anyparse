package anyparse.query;

import anyparse.query.GrammarPlugin.RefShape;
import anyparse.query.TypeSyntax.TypeSyntaxReader;
import anyparse.runtime.Span;

using anyparse.util.Arrays;

/**
 * What the binder of an iteration is bound by: the expression iterated, and whether the binder is the KEY of a key-value
 * iteration rather than the element it yields.
 */
typedef LoopBinding = { final iterable: QueryNode; final isKey: Bool; };

/**
 * The one answer to "what binds this loop binder, and which part of the container's written type is it": the iteration a
 * binding offset belongs to (`bindingAt`), and the type a written container gives its element or key binder (`typeSource`).
 * Shared by the index typing (`NominalTypes`) and the operand binder (`OperandBinder`), which differ only in how they type
 * the container.
 */
@:nullSafety(Strict) final class LoopBinders {

	/** Whether `loop` carries a key-value VALUE binder — i.e. it binds a key AND a value. */
	public static inline function hasIterationValueBinder(loop: QueryNode, valueBinderKinds: Array<String>): Bool {
		return NominalTypes.iterationValueBinder(loop, valueBinderKinds) != null;
	}

	/**
	 * The iteration whose binder starts at `from`: the loop node itself (its own key-or-element binder, which shares the
	 * loop's start offset) or the value binder it carries as a child of its own in a key-value iteration. Null when `from`
	 * binds no loop.
	 *
	 * A spanned subtree that does not contain `from` is pruned rather than descended: this is asked for every unannotated
	 * root binding, not only a loop's, and would otherwise walk the whole tree each time. A node with NO span states nothing
	 * about containment and is descended into normally.
	 */
	public static function bindingAt(root: QueryNode, from: Int, shape: RefShape): Null<LoopBinding> {
		final kinds: Array<String> = shape.iterationBindingKinds ?? [];
		final valueBinderKinds: Array<String> = shape.iterationValueBinderKinds ?? [];
		function at(node: QueryNode): Null<LoopBinding> {
			final span: Null<Span> = node.span;
			if (span != null && (from < span.from || from >= span.to)) return null;
			if (kinds.contains(node.kind)) {
				final valueBinder: Null<QueryNode> = NominalTypes.iterationValueBinder(node, valueBinderKinds);
				final own: Bool = span?.from == from;
				if (own || valueBinder?.span?.from == from) {
					final iterable: Null<QueryNode> = NominalTypes.iterationIterable(node, valueBinderKinds);
					return iterable == null ? null : { iterable: iterable, isKey: own && valueBinder != null };
				}
			}
			return node.children.findMap(at);
		}
		return at(root);
	}

	/**
	 * The type a container written `container` gives a binder of an iteration over it, as written: its KEY
	 * (`RefShape.iterationKeyTypes`) or the element it yields (`RefShape.iterationElementTypeParams`). Null for a container
	 * the grammar does not list. Which container it IS — the std's or a namesake — is the caller's question.
	 */
	public static function typeSource(container: String, isKey: Bool, shape: RefShape, typeSyntax: TypeSyntaxReader): Null<String> {
		if (!isKey) return NominalTypes.elementTypeSourceOf(container, shape.iterationElementTypeParams ?? [], [], typeSyntax);
		final nominal: Null<String> = NominalTypes.outerNominalOf(container, typeSyntax);
		if (nominal == null) return null;
		return switch shape.iterationKeyTypes?.get(nominal) {
			case null: null;
			case Position: shape.coreValueTypes?.integer;
			case Argument(at): NominalTypes.elementTypeSourceOf(container, [nominal => at], [], typeSyntax);
		};
	}

}
