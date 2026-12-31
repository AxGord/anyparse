package anyparse.query;

import anyparse.query.Pattern.KindEquivalence;
import anyparse.query.selector.SelectorPart;
import haxe.Exception;

/**
 * One segment of a parsed `--select` path: the node `kind` to match, an optional `name` filter, and
 * `descendant` (`A > B` direct child vs `A >> B` any-depth). A selector is the ordered list of these segments.
 */
@:nullSafety(Strict) final class SelectorSegment {

	public final kind: String;
	public final name: Null<String>;

	/**
	 * Relation of this segment to the PREVIOUS match: `false` — a direct
	 * child (`A > B`), `true` — any-depth descendant (`A >> B`). Meaningless
	 * on the first segment (which matches at any depth from the root).
	 */
	public final descendant: Bool;

	public function new(kind: String, name: Null<String>, descendant: Bool = false) {
		this.kind = kind;
		this.name = name;
		this.descendant = descendant;
	}

	/**
	 * Does `node` match this segment? `equiv` (when non-null) widens the
	 * kind test through the grammar's kind-equivalence relation, so a
	 * `--select ClassDecl` matches the `final class` inner `ClassForm` and
	 * `--select FnMember` matches a `final function`'s `FinalModifiedMember`
	 * (see `GrammarPlugin.selectKindEquivalence`). A null `equiv` keeps the
	 * exact-kind behaviour, so the matcher stays usable without a plugin
	 * (synthetic-tree callers / tests).
	 */
	public function matches(node: QueryNode, ?equiv: KindEquivalence): Bool {
		final kindMatch: Bool = equiv == null ? node.kind == kind : equiv.equivalent(node.kind, kind);
		return kindMatch && (name == null || node.name == name);
	}

}

/**
 * A parsed `--select` path. Segments carry a kind and an optional literal name spelled with a colon,
 * whitespace, or a quoted value. The first segment matches at any depth. Subsequent segments use
 * `>` for a direct child or `>>` for a descendant.
 */
@:nullSafety(Strict) final class Selector {

	public static inline final QUOTED_NAME_HINT: String = 'use Kind="value" for a name containing >';

	public final segments: Array<SelectorSegment>;

	public function new(segments: Array<SelectorSegment>) {
		this.segments = segments;
	}

	/** Parse a selector path, preserving the CLI's diagnostics for malformed segments. */
	public static function parse(source: String): Selector {
		final syntax: SelectorSyntax = SelectorSyntaxParser.parse(source);
		final segments: Array<SelectorSegment> = [toSegment(syntax.first, false, source)];
		for (step in syntax.rest) segments.push( switch step {
			case Descendant(part): toSegment(part, true, source);
			case Child(part): toSegment(part, false, source);
		});
		return new Selector(segments);
	}

	private static function toSegment(part: SelectorPart, descendant: Bool, source: String): SelectorSegment {
		return switch part {
			case Quoted({ kind: kind, name: Closed({ name: name, suffix: Boundary(_) }) }):
				new SelectorSegment(kind, decodeName(name), descendant);
			case Quoted({ name: Closed({ suffix: Unexpected(_) }) }):
				throw new Exception('selector: expected a combinator after the quoted name in "$source"');
			case Quoted({ name: Unterminated(_) }): throw new Exception('selector: unterminated quoted name in "$source"');
			case Colon(value): new SelectorSegment(value.kind, value.name, descendant);
			case Named(value): new SelectorSegment(value.kind, value.name, descendant);
			case Bare(kind): new SelectorSegment(kind, null, descendant);
			case MissingKind(segment): throw new Exception('selector: missing kind in "$segment"');
			case MissingName(segment): throw new Exception('selector: missing name after colon in "$segment"; $QUOTED_NAME_HINT');
			case Empty(_): throw new Exception('selector: empty segment in "$source"; $QUOTED_NAME_HINT');
		};
	}

	/** Decode selector escapes in one pass so an escaped backslash protects the next character. */
	private static function decodeName(raw: String): String {
		return ~/\\(["\\nrt])/g.map(
			raw, escape -> switch escape.matched(1) {
				case 'n': '\n';
				case 'r': '\r';
				case 't': '\t';
				case literal: literal;
			}
		);
	}

}
