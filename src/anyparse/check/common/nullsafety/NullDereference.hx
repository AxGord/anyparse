package anyparse.check.common.nullsafety;

import anyparse.check.Check.NoAutofix;
import anyparse.check.Check.RunMemoReader;
import anyparse.check.common.nullsafety.NullFlowScan.IdentOperand;
import anyparse.query.RunMemo;
import anyparse.query.SymbolIndex;

/**
 * Flags a dereference whose receiver is provably **null** by flow on every path
 * reaching it — a guaranteed null dereference that throws at runtime. The
 * headline bug-finder of the definite-null arc: the first check that reports an
 * actual defect rather than a redundancy.
 *
 * Four receiver forms are covered: a field / method access (`x.b` / `x.m()` —
 * one node kind, `fieldAccessKind`, covers both, since `x.m()` is a `Call`
 * whose callee is the same `FieldAccess`), a force-unwrap access (`x!.b`,
 * `forceFieldAccessKind` — forcing a known-null is exactly the crash the sigil
 * promises away), an index access (`x[i]`, `indexAccessKind`), and a bare call
 * (`x()`, `callKind` with a plain-identifier callee). The null-safe `x?.b` is a
 * distinct kind that short-circuits and is never flagged.
 *
 * Null-ness comes purely from `NullFlow`'s flow events — an earlier `x = null` /
 * `var x = null`, or the `== null` arm of a guard narrowing this path — and only
 * a function unit's own names (parameters / locals) are narrowed, so a static
 * access (`SomeClass.staticFn()`), `this`, or an enum is never reported.
 * Conservative throughout (see `NullFlow`): every uncertainty collapses to
 * `Unknown`, so only a genuine guaranteed dereference is reported.
 *
 * `Severity.Warning` — a real bug, not a style issue. Report-only: a null
 * dereference has no mechanical fix (the surrounding logic is wrong).
 */
@:nullSafety(Strict) final class NullDereference extends RuleBase implements NoAutofix implements RunMemoReader {

	public function new() {
		super(
			'null-dereference',
			'a dereference (field / index / force-unwrap access or call) '
			+ 'whose receiver is provably null on every path reaching it — a guaranteed null dereference',
			RuleCategory.NullSafety
		);
	}

	public function run(files: Array<{ file: String, source: String }>, plugin: GrammarPlugin): Array<Violation> {
		final shape: RefShape = plugin.refShape();
		// Field-shaped receivers must be the node's sole child; index/call receivers
		// are the first of several (index expression / call arguments follow).
		final soleChildKinds: Array<String> = [ for (k in [shape.fieldAccessKind, shape.forceFieldAccessKind]) if (k != null) k ];
		final firstChildKinds: Array<String> = [ for (k in [shape.indexAccessKind, shape.callKind]) if (k != null) k ];
		return soleChildKinds.length == 0 && firstChildKinds.length == 0
			? []
			: RunScan.collectWith(files, plugin, shape.identKind, (entry, tree, ident, violations) -> {
				NullFlow.analyze(tree, shape, entry.source, (node, facts) -> {
					final sole: Bool = soleChildKinds.contains(node.kind) && node.children.length == 1;
					final first: Bool = firstChildKinds.contains(node.kind) && node.children.length >= 1;
					if (!sole && !first) return;
					final receiver: Null<IdentOperand> = NullFlowScan.identOperand(node, node.children[0], ident);
					if (receiver == null) return;
					if (facts.isNull(receiver.name)) violations.push({
						file: entry.file,
						span: receiver.span,
						rule: 'null-dereference',
						severity: Severity.Warning,
						message: 'null dereference — receiver is null on every path reaching it; this access throws at runtime'
					});
				});
			});
	}

	public function fix(source: String, violations: Array<Violation>, plugin: GrammarPlugin, ?index: SymbolIndex): Array<FixEdit> {
		return [];
	}

	public function noAutofixReason(): String {
		return 'the access is not the defect — the surrounding logic that lets the receiver be null on every path is, and it is not'
			+ ' in the reported span';
	}

	public function readsRunMemos(): Array<RunMemo> {
		return [NullFlowVisits];
	}

}
