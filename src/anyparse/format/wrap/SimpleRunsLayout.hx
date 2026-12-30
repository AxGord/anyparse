package anyparse.format.wrap;

import anyparse.core.Doc;
import anyparse.core.DocMeasure;

using Lambda;

/**
 * The operand weights of a chain `WrapMode.FillSimpleRuns` breaks, parallel to its operands. `maxSum` is the heaviest continuation
 * line operands that are not all simple may share, `maxTail` the heaviest last line that rides the closing line of a multi-line
 * operand; `0` turns either off. `lineWidth` is the limit that closing line keeps.
 */
typedef ChainWeights = {
	final operands: Array<Int>;
	final maxSum: Int;
	final maxTail: Int;
	final lineWidth: Int;
};

/**
 * The broken layout of a chain under `WrapMode.FillSimpleRuns`, the one answer to "which operands of a chain that breaks share a
 * line": runs of simple operands, runs under a weight cap, and a light last line on the closing line of the operand before it.
 */
@:nullSafety(Strict) final class SimpleRunsLayout {

	/**
	 * True iff chain operand `d` is SIMPLE: one line of names, field reads and literals with the operators between them.
	 * Complex is a forced break, a comment, or a leaf opening a paren, a call's arguments, an index, a collection or a lambda
	 * body; a nested chain is parenthesised, or flattened into the chain's own operands. The one answer to "does this operand
	 * fill a line with its simple neighbours", read off the leaf tags the writer set (`WrapMode.FillSimpleRuns`).
	 */
	public static function operandIsSimple(d: Doc): Bool {
		if (breaks(d)) return false;
		var simple: Bool = true;
		DocMeasure.walkFlatLeaves(d, leaf -> {
			switch leaf {
				case Text(_, _, LineComment | BlockComment | Delimiter(Paren | CallArgs | Collection, _) | Delimiter(_, Opens | Arrow)):
					simple = false;
				case _:
			}
			return !simple;
		});
		return simple;
	}

	/**
	 * Each run of consecutive operands that join as one line, filled the way a fill chain packs its operands, every other operand on
	 * a line of its own; the first operand stays on the chain's line, the other lines nest at `nestCols`. Two simple operands
	 * (`operandIsSimple`) join, and so do the operands `weights` lets share a line (`weighedJoins`). A chain that mixes `&&` with
	 * `||` holds its `&&` operands as nested chains of the `||` one, so every `||` gap breaks. Null for a chain where every gap joins.
	 */
	public static function runLines(
		items: Array<Doc>, ops: Array<String>, nestCols: Int, location: WrappingLocation, weights: Null<ChainWeights>
	): Null<Doc> {
		final simple: Array<Bool> = items.map(operandIsSimple);
		final holdsAnd: Bool = ops.contains('&&');
		final plain: Array<Bool> = [ for (i => op in ops) simple[i] && simple[i + 1] && !(holdsAnd && op == '||') ];
		final joins: Array<Bool> = weights == null ? plain : weighedJoins(items, plain, weights);
		if (!joins.contains(false)) return null;
		final carried: Array<Doc> = carriedOperands(items, ops, location);
		final runs: Array<Array<Doc>> = [[carried[0]]];
		for (i => joined in joins) {
			final doc: Doc = carried[i + 1];
			if (joined)
				runs[runs.length - 1].push(doc)
			else
				runs.push([doc]);
		}
		final last: Int = runs.length - 1;
		// The chain's last operand leaves a column for the closer that follows the chain on its line.
		final lines: Array<Doc> = weights == null
			? [ for (r => run in runs) Fill(run, Line(' '), r == last ? 1 : 0) ]
			: weighedLines(items, runs, weights);
		final head: Doc = runs[0].length == 1 ? lines[0] : Nest(nestCols, lines[0]);
		function ending(seam: Doc): Doc {
			return last == 1 ? Concat([head, Nest(nestCols, Concat([seam, lines[last]]))]) : Concat([lines[last - 1], seam, lines[last]]);
		}
		// An operand that shares its line may still fit a line of its own, so no tail rides it.
		final ended: Doc = weights == null || runs[last - 1].length > 1
			? ending(Line('\n'))
			: lightTailRide(items, items.length - runs[last].length - 1, weights, ending);
		if (last == 1) return ended;
		final between: Array<Doc> = [ for (line in lines.slice(1, last - 1).concat([ended])) Concat([Line('\n'), line]) ];
		return Concat([head, Nest(nestCols, Concat(between))]);
	}

	/** Each operand with the operator that joins it, on the side `location` puts it. */
	private static function carriedOperands(items: Array<Doc>, ops: Array<String>, location: WrappingLocation): Array<Doc> {
		return [
			for (i => item in items)
				switch location {
					case BeforeLast: i == 0 ? item : Concat([Text('${ops[i - 1]} '), item]);
					case AfterLast: i < ops.length ? Concat([item, Text(' ${ops[i]}')]) : item;
				}
		];
	}

	/**
	 * `plain`, the gaps that join two simple operands, with every gap added where the operand after it brings its continuation line
	 * to no more than `weights.maxSum`. The chain's head line takes no operand by weight, and an operand that breaks keeps its line.
	 */
	private static function weighedJoins(items: Array<Doc>, plain: Array<Bool>, weights: ChainWeights): Array<Bool> {
		final flat: Array<Bool> = [ for (item in items) !breaks(item) ];
		var continued: Bool = false;
		var sum: Int = 0;
		return [ for (i => joined in plain) {
			final weight: Int = weights.operands[i + 1];
			final joins: Bool = joined || (continued && flat[i] && flat[i + 1] && sum + weight <= weights.maxSum);
			continued = continued || !joins;
			sum = joins ? sum + weight : weight;
			joins;
		} ];
	}

	/**
	 * The chain's last two lines as `ending` lays them out around the seam between them. The last line, every operand after the one at
	 * `hostAt`, rides the closing line of that operand (`}) ?? body`, `}, more) ?? body`) when it weighs no more than
	 * `weights.maxTail`, the operand breaks into lines that end in closers at its own indent, and the closing line fits with what
	 * follows; else the seam is a line break. An operand that can still be one line rides only where it does not fit the line it starts
	 * on, which only the render knows.
	 */
	private static function lightTailRide(items: Array<Doc>, hostAt: Int, weights: ChainWeights, ending: (seam: Doc) -> Doc): Doc {
		final broken: Doc = ending(Line('\n'));
		final host: Doc = items[hostAt];
		if (!isLightTail(weights, hostAt + 1) || items.slice(hostAt + 1).exists(breaks) || !closesLine(host)) return broken;
		final riding: Doc = ending(fittingSeam(weights));
		return breaks(host) ? riding : IfFirstLineExceeds(weights.lineWidth + 1, riding, broken);
	}

	/** Whether `d` renders on several lines whatever its width. */
	private static function breaks(d: Doc): Bool {
		return WrapList.flatLength(d) < 0;
	}

	/**
	 * The lines of a chain laid out under `weights`, one per run. An operand that breaks by its width ends its line, so the next one
	 * starts below its closing line. On the last line the operands after the last one that ends in closers still ride that closing
	 * line, when they weigh no more than `weights.maxTail`.
	 */
	private static function weighedLines(items: Array<Doc>, runs: Array<Array<Doc>>, weights: ChainWeights): Array<Doc> {
		final lines: Array<Doc> = [ for (run in runs) FillBreakAfterWrap(run, Line(' ')) ];
		final run: Array<Doc> = runs[runs.length - 1];
		final start: Int = items.length - run.length;
		final tailAt: Int = items.slice(start, items.length - 1).map(closesLine).lastIndexOf(true) + 1;
		if (tailAt == 0 || !isLightTail(weights, start + tailAt)) return lines;
		final host: Doc = FillBreakAfterWrap(run.slice(0, tailAt), Line(' '));
		final tail: Doc = FillBreakAfterWrap(run.slice(tailAt), Line(' '));
		return lines.slice(0, runs.length - 1).concat([Concat([host, fittingSeam(weights), tail])]);
	}

	/** Whether the operands of the chain from `from` on weigh no more than a line that rides a closing line may. */
	private static function isLightTail(weights: ChainWeights, from: Int): Bool {
		return weights.operands.slice(from).fold((weight, sum) -> sum + weight, 0) <= weights.maxTail;
	}

	/** Whether `d`, once broken, ends in a line of closers at the indent it started on. */
	private static function closesLine(d: Doc): Bool {
		return DocMeasure.breakingCloseLineRun(d) >= 0;
	}

	/** The gap before a tail that rides a closing line: a space where the line, with what follows it, fits, else a line break. */
	private static function fittingSeam(weights: ChainWeights): Doc {
		return IfLineExceeds(weights.lineWidth + 1, Line('\n'), Text(' '));
	}

}
