package anyparse.check.scan;

import anyparse.check.scan.OperandBinder.Located;
import anyparse.query.LoopBinders;
import anyparse.query.NominalTypes;
import anyparse.query.StdResolver;
import anyparse.query.TypeNameBinding.Tier;

/**
 * What the binder of a loop binds to, for the operand binder (`OperandBinder`, its `loopElement` arc): the key or the
 * element of a container this file annotates, the integer of an interval. Which part of the container's type a binder is,
 * `LoopBinders` answers; here the container must also be PROVEN the std's, since a namesake iterates as it likes.
 */
@:nullSafety(Strict) @:access(anyparse.check.scan.OperandBinder) final class OperandLoops {

	/**
	 * The type of the loop binder at `from`. Over an interval of two built-in operands, which no overload can give another
	 * type, the integer type; over a binding this file annotates with a std container (`SymbolIndex.denotesStdType`), the
	 * key or the element the annotation writes, bound where it is written. Null for every other iterable, `Unknown` for a std
	 * container whose binder type is not known.
	 */
	public static function binderTier(from: Int, binder: OperandBinder): Null<Tier> {
		final binding: Null<LoopBinding> = LoopBinders.bindingAt(binder._tree, from, binder._shape);
		if (binding == null) return null;
		final iterable: QueryNode = binding.iterable;
		if (iterable.kind == binder._shape.intervalKind) return intervalTier(iterable, from, binder);
		final container: Null<Located> = binder.annotationOf(binder.hitOf(iterable)?.bindingSpan?.from);
		final path: Null<String> = container == null ? null : NominalTypes.outerPathOf(container.text, [], binder._index.typeSyntax);
		if (container == null || path == null) return null;
		if (!binder._index.denotesStdType(path, binder._file)) return null;
		final written: Null<String> = LoopBinders.typeSource(container.text, binding.isKey, binder._shape, binder._index.typeSyntax);
		return binder.writtenTier(written, container.at);
	}

	/** The integer type a loop over `interval` binds at `from`; null unless both its operands are built-in values. */
	private static function intervalTier(interval: QueryNode, from: Int, binder: OperandBinder): Null<Tier> {
		return interval.children.foreach(isBuiltinValue.bind(_, binder))
			? binder.writtenTier(binder._shape.coreValueTypes?.integer, from) : null;
	}

	/** Whether `node` is a literal, or an operand whose type is a built-in of the std, which overloads nothing. */
	private static function isBuiltinValue(node: QueryNode, binder: OperandBinder): Bool {
		return (binder._shape.literalTypeNames?.exists(node.kind) ?? false) || switch binder.tierOf(node) {
			case Free: true;
			case Bound(decls): decls.foreach(d -> binder._builtins.contains(d.type.name) && StdResolver.isStdFile(d.file.file));
			case Unknown: false;
		};
	}

}
