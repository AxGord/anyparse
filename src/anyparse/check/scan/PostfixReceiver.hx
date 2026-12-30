package anyparse.check.scan;

import anyparse.query.MemberKinds;
import anyparse.query.ParenGuard.ParenDelimiters;
import anyparse.query.ShapeVocab;

/**
 * The one answer to "does an expression need parentheses as the receiver of a postfix `.`": a rule that writes
 * `recv.member` from an expression asks how `recv` is spelled there, and `redundant-parens` asks whether a pair already
 * there can go.
 *
 * An expression stands bare when nothing outranks its root (`MemberKinds.parenFreeRootKinds`) or it carries its own pair
 * (`(e : T)`, `cast(e, T)`), it is no numeric literal, whose bare form lexes the `.` into the number (`1.x`), and no
 * null-safe or force access sits on its own receiver spine: that access ends the whole chain when its receiver is null, so
 * `a?.b.c.d` is null where `(a?.b.c).d` reads `d` of null.
 */
@:nullSafety(Strict) final class PostfixReceiver {

	private final _bareKinds: Array<String>;
	private final _links: Array<String>;
	private final _shortCircuits: Array<String>;
	private final _delimiters: Null<ParenDelimiters>;

	public function new(shape: RefShape) {
		final numeric: Array<String> = shape.numericLiteralKinds ?? [];
		_bareKinds = MemberKinds.parenFreeRootKinds(shape).concat(shape.typedCastKinds ?? []).filter(kind -> !numeric.contains(kind));
		final accesses: Array<String> = ShapeVocab.memberAccessKinds(shape);
		_shortCircuits = accesses.filter(kind -> kind != shape.fieldAccessKind);
		_links = accesses.concat([ for (kind in [shape.callKind, shape.indexAccessKind]) if (kind != null) kind ]);
		_delimiters = shape.parenDelimiters;
	}

	/** Whether `node` is the receiver of a postfix `.` as written, with no pair around it. */
	public function standsBare(node: QueryNode): Bool {
		return _bareKinds.contains(node.kind) && !shortCircuits(node);
	}

	/** The pair `node` needs as the receiver of a postfix `.`: what to write before and after its text, empty when it stands bare. */
	public function pairFor(node: QueryNode): ParenDelimiters {
		return standsBare(node) ? { open: '', close: '' } : _delimiters ?? { open: '', close: '' };
	}

	/** Whether the receiver spine of `node` — child 0 through accesses, calls and indexes — passes a null-safe or force access. */
	private function shortCircuits(node: QueryNode): Bool {
		var at: QueryNode = node;
		while (!_shortCircuits.contains(at.kind)) {
			if (!_links.contains(at.kind)) return false;
			at = at.children[0];
		}
		return true;
	}

}
