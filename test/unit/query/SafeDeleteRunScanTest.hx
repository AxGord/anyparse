package unit.query;

import anyparse.check.Check;
import anyparse.check.SourceEntry;
import anyparse.check.common.design.PreferPrivateSecondaryType;
import anyparse.check.common.unused.UnusedType;
import anyparse.grammar.haxe.query.HaxeStringFoldSupport;
import anyparse.query.CachingGrammarPlugin;
import anyparse.query.QueryNode;
import anyparse.query.SafeDeleteScope;
import anyparse.query.StringFold;
import unit.check.haxe.expressions.RefusingConstructsPlugin;

using StringTools;

/** The Haxe string support, counting how often a literal of content `_content` is read. */
@:nullSafety(Strict) private final class LiteralReadCounter implements StringFoldSupport {

	/** The reads of the counted literal so far. */
	public var reads(default, null): Int = 0;

	private final _inner: HaxeStringFoldSupport = new HaxeStringFoldSupport();
	private final _content: String;

	public function new(content: String) {
		_content = content;
	}

	public function concatKind(): String {
		return _inner.concatKind();
	}

	public function literalOf(node: QueryNode, source: String): Null<StringLiteral> {
		final literal: Null<StringLiteral> = _inner.literalOf(node, source);
		if (literal?.content == _content) reads++;
		return literal;
	}

	public function requoteVerbatim(literal: StringLiteral, quote: String): Null<String> {
		return _inner.requoteVerbatim(literal, quote);
	}

	public function valueOf(literal: StringLiteral): Null<String> {
		return _inner.valueOf(literal);
	}

	public function segmentsOf(node: QueryNode, source: String): Null<Array<ConcatSegment>> {
		return _inner.segmentsOf(node, source);
	}

	public function expressionSegment(node: QueryNode, source: String): Null<ConcatSegment> {
		return _inner.expressionSegment(node, source);
	}

	public function constantText(node: QueryNode, source: String): Null<String> {
		return _inner.constantText(node, source);
	}

	public function renderGroup(segments: Array<ConcatSegment>): Null<String> {
		return _inner.renderGroup(segments);
	}

	public function renderBare(segment: ConcatSegment): Null<String> {
		return _inner.renderBare(segment);
	}

	public function readsArgumentsAsSyntax(name: String): Bool {
		return _inner.readsArgumentsAsSyntax(name);
	}

}

/**
 * What a rule asks `SafeDeleteType` of each type it nominates reads the project once per run: a file no candidate
 * names is walked for reflection the same number of times whether the run proves one type or several.
 */
@:nullSafety(Strict) class SafeDeleteRunScanTest extends Test {

	/** The content of the one string literal of the file no candidate names. */
	private static inline final WITNESS: String = 'witness';

	@:pin('control')
	@:killer('M-SAFE-DELETE-SCOPE-KEEPS-NOTHING')
	public function testMoreSecondaryTypesReadNoFileMoreOften(): Void {
		Assert.equals(witnessReads(new PreferPrivateSecondaryType(), 1), witnessReads(new PreferPrivateSecondaryType(), 4));
	}

	@:pin('control')
	@:killer('M-SAFE-DELETE-SCOPE-KEEPS-NOTHING')
	public function testMoreUnusedTypesReadNoFileMoreOften(): Void {
		Assert.equals(witnessReads(new UnusedType(), 1), witnessReads(new UnusedType(), 4));
	}

	@:pin('control')
	@:killer('M-SAFE-DELETE-SCOPE-KEEPS-NOTHING')
	public function testTheScopeKeepsItsParse(): Void {
		final scope: SafeDeleteScope = new SafeDeleteScope(
			[{ file: 'src/pkg/Panel.hx', source: 'package pkg;\n\nclass Panel {}\n' }], new CachingGrammarPlugin(new HaxeQueryPlugin())
		);
		Assert.equals(1, scope.parse().parsed.length);
		Assert.isTrue(scope.parse() == scope.parse());
	}

	/** How many times `check` reads the witness literal over a module of `count` dead secondary types, each of them reported. */
	private function witnessReads(check: Check, count: Int): Int {
		final types: Array<String> = [ for (i in 0...count) 'interface Part$i {}\n\n' ];
		final files: Array<SourceEntry> = [
			{ file: 'src/pkg/Panel.hx', source: 'package pkg;\n\n${types.join('')}class Panel {}\n' },
			{ file: 'src/app/Witness.hx', source: 'package app;\n\nclass Witness {\n\tstatic final WORD:String = \'$WITNESS\';\n}\n' }
		];
		final fold: LiteralReadCounter = new LiteralReadCounter(WITNESS);
		final found: Array<Violation> = CheckFixture.violationsIn(check, files, new RefusingConstructsPlugin(real -> real, null, fold));
		Assert.equals(count, found.filter(v -> v.message.contains('Part')).length);
		Assert.isTrue(fold.reads > 0);
		return fold.reads;
	}

}
