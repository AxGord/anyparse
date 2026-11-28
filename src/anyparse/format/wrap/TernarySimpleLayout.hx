package anyparse.format.wrap;

import anyparse.core.Doc;

/**
 * The one answer to "which fewer-lines shape does a broken ternary with plain operands take": the two layouts
 * `BinaryChainEmit` offers for a `TernarySimpleShape` verdict, built from the operand Docs and the shapes the chain engine
 * has already laid out. `items` is `[cond, then, else]` and `ops` is `['?', ':']`.
 */
final class TernarySimpleLayout {

	/** The flat width of a ternary's `? a : b` (`items` `[cond, then, else]`, `ops` `['?', ':']`), or -1 when a branch breaks. */
	public static function joinedWidth(items: Array<Doc>, ops: Array<String>): Int {
		final thenWidth: Int = WrapList.flatLength(items[1]);
		final elseWidth: Int = WrapList.flatLength(items[2]); // noqa: magic-number
		return thenWidth < 0 || elseWidth < 0 ? -1 : '${ops[0]} '.length + thenWidth + ' ${ops[1]} '.length + elseWidth;
	}

	/**
	 * `plain`, a broken ternary's shape, offered with `? a : b` on one continuation line (`joined`, the shape that glues the
	 * last gap) when the verdict is `OneLine`, both branches render flat, and the joined line fits with what follows it.
	 * Fitting is the reason to join, so the probe's flat slot holds the joined shape. Only a shape that leads its lines
	 * with `?` and `:` glues a gap; any other builds `joined` equal to `plain`, so it stays as it is.
	 */
	public static function joinedBranches(
		shape: TernarySimpleShape, items: Array<Doc>, ops: Array<String>, opt: WriteOptions, cols: Int, joined: () -> Doc, plain: Doc
	): Doc {
		if (shape != TernarySimpleShape.OneLine || items.length != 3) return plain; // noqa: magic-number
		final width: Int = joinedWidth(items, ops);
		return width < 0 ? plain : IfArrowContinuationFitsWithRest(cols, width, opt.lineWidth + 1, plain, joined());
	}

	/**
	 * The `Head` layout of a ternary whose condition and then branch render flat and whose else branch is multi-line on its
	 * own; null for any other. `glued`, `cond ? a : ` with the else branch's flat head up to its opener on one line, when
	 * that line fits (`return b == null ? [] : f(x, y -> {`); else `cond ? a` on the head line while it fits and `: else`
	 * on a continuation `cols` deeper; else `broken`.
	 */
	public static function head(items: Array<Doc>, ops: Array<String>, opt: WriteOptions, cols: Int, glued: Doc, broken: Doc): Null<Doc> {
		if (items.length != 3) return null; // noqa: magic-number
		final elseBranch: Doc = items[2]; // noqa: magic-number
		if (WrapList.flatLength(items[0]) < 0 || WrapList.flatLength(items[1]) < 0 || WrapList.flatLength(elseBranch) >= 0) return null;
		final split: Doc = Concat([
			items[0],
			Text(' ${ops[0]} '),
			items[1],
			Nest(cols, Concat([Line('\n'), Text('${ops[1]} '), elseBranch]))
		]);
		return IfFirstLineExceeds(opt.lineWidth, IfFirstLineExceeds(opt.lineWidth, broken, split), glued);
	}

}
