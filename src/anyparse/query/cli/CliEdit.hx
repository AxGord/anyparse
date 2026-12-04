package anyparse.query.cli;

import anyparse.check.scan.CheckScan;
import anyparse.query.CanonicalEdit.EditResult;
import anyparse.query.CommentMentions;
import anyparse.query.ElementSpan;
import anyparse.query.ExitCode.*;
import anyparse.query.GrammarPlugin;
import anyparse.query.LexicalRegions.LexRegion;
import anyparse.query.LexicalRegions.LexRegionKind;
import anyparse.query.LineDiff;
import anyparse.query.ReplaceNode;
import anyparse.query.cli.command.LintCommand;
import anyparse.query.cli.command.RegistryFollowCommand;
import anyparse.runtime.Span;
import anyparse.util.Compare;

/**
 * The edit pipeline every mutating `apq` command ends in: resolve the address
 * the user gave (`--select` / `--match` / `--at` / `--nth`) to a node or a
 * position, then turn the resulting `EditResult` into the one thing the user
 * sees — a written file, a preview on stdout, or a diagnostic and a non-zero
 * exit.
 *
 * Keeping it in one place is what makes `--write` mean the same thing in all
 * 35 mutating commands, and what lets a command that has moved onto the
 * `CliCommand` registry finish an edit without reaching back into `Cli`.
 */
@:nullSafety(Strict)
final class CliEdit {

	/** Past this many changed lines the diff stops looking for unchanged code between the edits. */
	private static inline final MAX_DIFF_EDITS: Int = 2000;

	/**
	 * The print-only tail every writer-emit op shares: the rewritten source goes to
	 * STDOUT, and — the half that was missing — a line on stderr saying the file was
	 * NOT touched.
	 *
	 * Without it the two outcomes a caller most needs to tell apart, "the edit
	 * landed" and "the edit was a preview", were distinguished only by output nobody
	 * is obliged to read: `--write` reports on stderr, a preview reported nothing
	 * there at all. A caller that keeps stderr and drops stdout — the documented way
	 * to run these ops without drowning in source — saw the same silence either way,
	 * and silence reads as success.
	 */
	public static function previewEdit(opName: String, filePath: String, text: String, detail: String = ''): Void {
		CliIo.sysPrint(text);
		CliIo.stderr('apq $opName: $filePath NOT written — this is a preview on stdout$detail; re-run with --write to apply\n');
	}

	/**
	 * Report a writer that needed more than one round trip to settle the content
	 * an op is about to write, in `apq fmt`'s exact words.
	 *
	 * Silent for the healthy counts and for a `null` — an `EditResult.Ok` from a
	 * producer that never ran the loop counted nothing, and inventing a "1" for it
	 * would claim a count nobody took.
	 *
	 * Called on the FINALISE, not on the write, so it fires in preview mode too:
	 * the finding is about the WRITER, and a preview is where a user is still
	 * deciding. It also has to be said here rather than left for the user's next
	 * `fmt --list`, which will say nothing — by then the file IS the fixed point.
	 *
	 * A caller that makes several passes over one file gates the call on its own
	 * "already told them about this file" set — `FormatFixedPoint.rewritesNote` is
	 * the same predicate, asked directly.
	 */
	public static function warnRewrites(opName: String, filePath: String, rewrites: Null<Int>): Void {
		final note: Null<String> = FormatFixedPoint.rewritesNote(rewrites);
		if (note != null) CliIo.stderr('apq $opName: $filePath: $note\n');
	}

	/**
	 * Shared Ok/Err + write/preview tail for the single-result writer-emit ops.
	 *
	 * A successful WRITE carries the registry fragments of the members it rewrote
	 * (`RegistryFollowCommand.followWrite`), parsed by `plugin`, the op's own grammar. `fix` is the
	 * op's `--fix`: after the write, lint what was written and apply the safe fixes, scoped to the
	 * code lines this write actually changed, which `plugin`'s lexical regions tell from comments.
	 * `ledger` is the run's own: the `--fix` lint says through it.
	 */
	public static function finishEdit(
		opName: String, filePath: String, write: Bool, result: EditResult, ledger: RunLedger, plugin: GrammarPlugin, fix: Bool,
		?detail: String
	): Int {
		switch result {
			case Ok(text, rewrites):
				warnRewrites(opName, filePath, rewrites);
				// `detail` reaches the PREVIEW too: a preview leaves no file to inspect, so it is
				// the mode where "did all of them land?" has no other answer.
				final tail: String = detailTail(detail);
				if (write) {
					// Read BEFORE the write, because both the registry follow and the window `--fix` narrows to
					// are the difference between these two texts and there is no second chance to see the old one.
					final before: Null<String> = try CliIo.readFile(filePath) catch (exception: Exception) null;
					CliIo.writeFile(filePath, text);
					CliIo.stderr('apq $opName: wrote $filePath$tail\n');
					// An unreadable old text reads as unchanged: there is nothing to follow from.
					if (!RegistryFollowCommand.optedOut(ledger))
						RegistryFollowCommand.followWrite(opName, [{ path: filePath, before: before ?? text, after: text }], plugin);
					if (fix) postWriteFix(filePath, before, text, plugin, ledger);
				} else {
					previewEdit(opName, filePath, text, tail);
				}
				return EXIT_OK;
			case Err(message):
				CliIo.stderr('apq $opName: $message\n');
				return EXIT_RUNTIME;
		}
	}

	/**
	 * Resolve the shared addressing flags (`--select` / `--match` / `--at`, plus
	 * the `--kind` narrow / lift) to a `ReplaceTarget` — the common front half of
	 * `replace-node` and `patch`. Exactly one addressing mode must be given.
	 * Returns null after printing the reason to stderr.
	 */
	public static function resolveEditTarget(
		opName: String, source: String, filePath: String, plugin: GrammarPlugin, selectExpr: Null<String>, matchExpr: Null<String>,
		atSpec: Null<String>, nth: Null<Int>, kind: Null<String>
	): Null<ReplaceTarget> {
		final modes: Int = (selectExpr != null ? 1 : 0) + (matchExpr != null ? 1 : 0) + (atSpec != null ? 1 : 0);
		if (modes != 1) {
			CliIo.stderr('apq $opName: provide exactly one of --select \'<sel>\', --match \'<pattern>\', or --at <line>[:<col>]\n');
			return null;
		}
		// A `--kind` no rule of the grammar projects failed CLOSED here, but with a message that
		// blamed the tree: `--at` answered `position 1:1 is not on a "ClassDeclz" node` and the lift
		// answered `the resolved FnMember node has no enclosing "Fooo" node`, both of which read as
		// "your cursor is wrong" for what is a misspelling. One check ahead of both branches, so the
		// two spellings of `--kind` cannot drift apart. The ops mint no kind of their own.
		final liftKind: Null<String> = kind;
		if (liftKind != null && CliWalk.rejectUnknownKinds(opName, plugin, [liftKind], [])) return null;
		if (atSpec != null) {
			// `--kind` with `--at` narrows to the innermost node of that kind at the cursor.
			final pos: Null<Position> = resolveAddressPos(opName, source, plugin, atSpec, null, null, null, false, kind != null);
			return if (pos == null)
				null
			else if (kind != null)
				ByKindPosition(pos.line, pos.col, kind)
			else
				ByPosition(pos.line, pos.col);
		}
		// --select / --match resolve through the shared address layer (exactly-one
		// discipline, --nth pick, candidate-listing errors); the caching plugin
		// guarantees the resolved node belongs to the op's own parse. `--kind`
		// here LIFTS the resolved node to its innermost enclosing node of that
		// kind — a pattern matches the expression (`addCase(x)` = the Call),
		// while a statement edit wants the ExprStmt.
		final tree: Null<QueryNode> = ParseGate.parseOrNull(plugin, source);
		if (tree != null) return switch Address.resolve(tree, source, plugin, { select: selectExpr, match: matchExpr, nth: nth }) {
			case Ok(_, node):
				if (node == null) {
					null;
				} else if (kind != null) {
					final lifted: Null<QueryNode> = Address.liftToKind(tree, node, kind, plugin.selectKindEquivalence());
					if (lifted == null) {
						CliIo.stderr('apq $opName: the resolved ${node.kind} node has no enclosing "$kind" node\n');
						null;
					} else {
						ByNode(lifted);
					}
				} else {
					ByNode(node);
				}
			case Err(message):
				CliIo.stderr('apq $opName: $message\n');
				null;
		};
		CliIo.stderr('apq $opName: $filePath does not parse\n');
		return null;
	}

	/**
	 * Resolve the shared address flags (`<line>[:<col>]` / `--select` /
	 * `--match` [+ `--nth`]) to a 1-based position, printing the op-prefixed
	 * error on failure. The file is parsed here — pass a CACHING plugin so the
	 * op's own parse reuses the identical tree (node identity matters to
	 * `RefactorSupport.parentOf`-based span logic downstream, and the shared
	 * cache makes this parse free). `preferName` shifts a select/match-resolved
	 * NAMED node's position to its name token — the cursor-based fn-ops
	 * (rename / change-sig / …) resolve an identifier at the cursor, so the
	 * address must land on the name, not the `function` keyword; element ops
	 * keep the first-token position.
	 *
	 * A position / pattern resolution also echoes the target's CANONICAL
	 * selector (`Address.describe`) to stderr — the edit-stable address a
	 * follow-up op can use without re-locating after this edit shifts lines.
	 */
	public static function resolveAddressPos(
		op: String, source: String, plugin: GrammarPlugin, at: Null<String>, select: Null<String>, matchPat: Null<String>, nth: Null<Int>,
		preferName: Bool = false, widen: Bool = false
	): Null<Position> {
		final tree: QueryNode = try {
			plugin.parseFile(source);
		} catch (exception: Exception) {
			CliIo.stderr('apq $op: source does not parse: ${exception.message}\n');
			return null;
		};
		return switch Address.resolve(tree, source, plugin, {
			at: at,
			select: select,
			match: matchPat,
			nth: nth,
			widen: widen
		}) {
			case Ok(offset, node):
				if (node != null && select == null)
					CliIo.stderr('apq $op: target ${Address.describe(tree, source, node, plugin.selectKindEquivalence())}\n');
				final named: Null<Int> = preferName && at == null && node != null ? Address.nameTokenOffset(source, node) : null;
				new Span(named ?? offset, named ?? offset).lineCol(source);
			case Err(message):
				CliIo.stderr('apq $op: $message\n');
				null;
		};
	}

	/**
	 * The window each match's `--source` / `--doc` block is cut from — one per match, in `Patch`'s own
	 * order: `declGroupSpan` folds in the modifier / `@:meta` run the grammar projects as SIBLINGS of a
	 * declaration, then `trailingTrimmedSpan` drops the run a `@:trailOpt` decl written without its
	 * terminator swallows past its own closing brace.
	 *
	 * That is byte-for-byte the span `patch` searches and `replace-node` overwrites, and the same fold
	 * `resolveNodeLineBounds` applies before widening it to whole LINES for `apq source --select` — so
	 * the two reads agree about which declaration they mean, though `source --select` prints whole
	 * lines and this prints exact bytes. Cutting the BARE node span instead handed back a declaration
	 * without its `@:keep` / `public` / `#if … enum #end`, and feeding that straight to `replace-node`
	 * dropped them at rc 0 — the hazard the ops' documentation blames on the caller, produced by a read
	 * the documentation offers as the copy source. `--doc` and `--source` also stopped agreeing about
	 * the same declaration: the doc block is found by walking BACK over the annotation lines, so with
	 * both flags on the `@:keep` between them was printed by neither, and below a `#if … enum #end`
	 * prefix the walk hit the `#end` and reported no doc at all.
	 *
	 * `--spans` is untouched: it reports the node's own span, which is what an AST view owes. So does
	 * the JSON `span` key, which is emitted unconditionally — a JSON consumer that slices `span` out of
	 * the file and one that reads the `source` key get different bytes for the same match, by design:
	 * `span` describes the NODE, `source` describes the declaration it belongs to.
	 *
	 * The `refs` / `uses` `--source` opt-in still cuts the bare hit span. A hit is an OCCURRENCE in a
	 * multi-file listing rather than a node the caller addressed, its entry record carries no tree to
	 * fold against, and for every non-declaration hit the fold is a no-op; a caller that wants op-ready
	 * text should read it with `apq source --select` or `apq ast --select`.
	 *
	 * The spans are taken from the RAW matches, before `--depth` / `--children-limit` reshape them: a
	 * reshaped node is a COPY and has no parent in the tree. The caller computes them only when a flag
	 * asks, since `trailingTrimmedSpan` lexes the whole file per match.
	 */
	public static function sourceWindows(
		tree: QueryNode, nodes: Array<QueryNode>, source: String, regions: () -> Array<LexRegion>
	): Array<Null<Span>> {
		return [ for (n in nodes) {
			final raw: Null<Span> = n.span;
			raw == null ? null : ElementSpan.declEditSpan(source, tree, n, raw, regions);
		} ];
	}

	/**
	 * The bare modifier KEYWORD an EXPLICIT `--select` / `--match` address names, lower-cased, or
	 * null — for the one op whose meaning changes when the address is a modifier rather than a
	 * position that merely lands on one.
	 *
	 * `--select 'Private'` and `--at <line>:1` on `private typedef Helper` resolve to the SAME byte
	 * offset, and `resolveAddressPos` hands both on as a bare position — after which
	 * `ElementSpan.declGroupSpan` reads the modifier as the first token of the declaration it
	 * precedes and walks forward to it. That walk is correct for a position (the cursor convention
	 * says line:col points at an element's first token, and a declaration's first token IS its
	 * leading keyword) and wrong for a selector, which named the modifier node itself. Asked here,
	 * where the MODE is still known, rather than in the span layer, which by then cannot tell the
	 * two apart.
	 *
	 * A `@:meta` is deliberately NOT included: `declGroupSpan` treats an annotation as an element in
	 * its own right, so `--select 'Meta:@:keep'` already addresses the annotation and nothing
	 * else. A resolution failure answers null — the op re-resolves and reports the real error.
	 */
	public static function namedModifierKeyword(
		source: String, plugin: GrammarPlugin, select: Null<String>, matchPat: Null<String>, nth: Null<Int>
	): Null<String> {
		if (select == null && matchPat == null) return null;
		final tree: Null<QueryNode> = ParseGate.parseOrNull(plugin, source);
		if (tree == null) return null;
		return switch Address.resolve(tree, source, plugin, { select: select, match: matchPat, nth: nth }) {
			case Ok(_, node):
				node != null && CheckScan.modifierKinds(plugin.refShape()).contains(node.kind) ? node.kind.toLowerCase() : null;
			case Err(_): null;
		};
	}

	/**
	 * The 1-based line windows of `after` holding CODE this write changed: every changed line that is
	 * not trivia — blank, or comment from end to end — gathered into runs, plus, for code the write
	 * deleted, the line now standing where it was. A comment this write inserted directly above an inserted code line
	 * rides with it: a finding on the member starts at its doc comment, and the report keeps findings by start line.
	 *
	 * Trimmed by LINE, not by byte: the minimal byte EDIT of an insertion is not line-aligned, and its
	 * window spilled onto the line after the insertion. Several changed regions stay several windows,
	 * because their hull also holds the untouched code between them, which a multi-pair `patch` touching
	 * two ends of a file would then have rewritten. Null when the diff passes `maxEdits`: the caller
	 * then has no lines to narrow to, and must not fall back to the hull.
	 */
	public static function changedCodeWindows(
		before: String, after: String, plugin: GrammarPlugin, maxEdits: Int = MAX_DIFF_EDITS
	): Null<LintRange> {
		final old: Array<String> = before.split('\n');
		final now: Array<String> = after.split('\n');
		final edits: Null<LineEdits> = LineDiff.edits(old, now, maxEdits);
		if (edits == null) return null;
		final oldTrivia: Array<Bool> = triviaLines(before, old, plugin.lexicalRegions(before));
		final nowTrivia: Array<Bool> = triviaLines(after, now, plugin.lexicalRegions(after));
		final lines: Array<Int> = [ for (i in edits.inserted) if (!nowTrivia[i]) i ];
		final insertedTrivia: Array<Int> = [ for (i in edits.inserted) if (nowTrivia[i] && now[i].trim() != '') i ];
		for (i in insertedTrivia) {
			var below: Int = i + 1;
			while (insertedTrivia.contains(below)) below++;
			if (below < now.length && lines.contains(below)) lines.push(i);
		}
		for (gone in edits.deleted) if (!oldTrivia[gone.line]) lines.push(gone.before < now.length ? gone.before : now.length - 1);
		lines.sort(Compare.compareInt);
		final windows: LintRange = [];
		for (line in lines) {
			final last: Null<LineWindow> = windows.length == 0 ? null : windows[windows.length - 1];
			if (last != null && line <= last.to)
				windows[windows.length - 1] = { from: last.from, to: line + 1 > last.to ? line + 1 : last.to };
			else
				windows.push({ from: line + 1, to: line + 1 });
		}
		return windows;
	}

	/**
	 * The note a name-bearing edit owes on the comments it left alone — `CommentMentions.leftBehind` over the text
	 * the edit produced — or null when it failed, has no name to look for, or no comment names it.
	 */
	public static function commentNote(file: String, result: EditResult, plugin: GrammarPlugin, name: Null<String>): Null<String> {
		return switch result {
			case Ok(text, _): CommentMentions.leftBehindIn(file, text, plugin, name);
			case Err(_): null;
		};
	}

	/** Two report details as one: either may be absent, both read in order. */
	public static function joinDetail(first: Null<String>, second: Null<String>): Null<String> {
		return if (first == null)
			second
		else if (second == null)
			first
		else
			'$first; $second';
	}

	/** A report detail as the parenthesised tail the write and preview lines carry; empty when there is none. */
	public static function detailTail(detail: Null<String>): String {
		return detail == null ? '' : ' ($detail)';
	}

	/**
	 * The op-level `--fix`: lint the file just written and apply the safe fixes, over the CODE
	 * lines this write changed and no others.
	 *
	 * `--no-oracle` is not a default to be talked out of. The oracle is a project-wide build
	 * — an order of magnitude over the lint itself — which no per-edit step can
	 * pay; and without it every RiskyFix and OracleAssisted rule stays report-only, so what
	 * lands automatically behind someone's edit is the SAFE half only. `runLint` prints that
	 * it had no net, so the run says so rather than implying a verification it did not do.
	 *
	 * `--keep-unreferenced` is why a private helper the op added ahead of its caller survives: a rule that deletes a
	 * declaration for want of a reference judges a program the op has not finished writing.
	 *
	 * A write that changed only comments and blank lines is not linted at all: the safe fixes
	 * are code rewrites, and every one of them would land on code the edit never touched.
	 *
	 * The lint's exit status is deliberately dropped: the write already happened and already
	 * reported, so a lint that finds nothing to do, or refuses, must not turn the op into a
	 * failure. What the fix pass did, it says itself.
	 */
	public static function postWriteFix(
		filePath: String, before: Null<String>, after: String, plugin: GrammarPlugin, ledger: RunLedger
	): Void {
		if (before == null) {
			CliIo.stderr('apq: --fix skipped — could not read $filePath as it was before this write\n');
			return;
		}
		if (before == after) return; // byte-identical write: nothing changed, nothing to lint
		final found: Null<LintRange> = changedCodeWindows(before, after, plugin);
		if (found == null) {
			// Fail closed: the hull of an edit this large is most of the file, and a fix over it is
			// exactly the rewrite of untouched code this scoping exists to prevent.
			CliIo.stderr(
				'apq: --fix skipped — this write changed more lines of $filePath than the line diff follows'
				+ ', and a fix over their hull would rewrite code it never touched; run lint on the file instead\n'
			);
			return;
		}
		final windows: LintRange = found;
		if (windows.length == 0) {
			CliIo.stderr(
				'apq: --fix skipped — this write changed only comments and blank lines of $filePath'
				+ ', and a safe fix behind them rewrites code it never touched\n'
			);
			return;
		}
		// The windows are PRINTED, not just used. A fix that rewrites code the author did not
		// think they touched is the one failure mode this whole scoping exists to prevent, and
		// the reader cannot check that against a number nobody showed them.
		CliIo.stderr('apq: --fix over lines ${[for (w in windows) '${w.from}-${w.to}'].join(', ')} of $filePath\n');
		LintCommand.runLint([
			filePath,
			'--fix',
			'--no-oracle',
			'--keep-unreferenced',
			'--range',
			[ for (w in windows) '${w.from}:${w.to}' ].join(',')
		], ledger);
	}

	/**
	 * Per line of `source` (already split as `lines`), whether it is trivia: nothing on it but
	 * whitespace and the inside of comments.
	 */
	private static function triviaLines(source: String, lines: Array<String>, regions: Array<LexRegion>): Array<Bool> {
		final comments: Array<LexRegion> = regions.filter(r -> r.kind == LexRegionKind.LineComment || r.kind == LexRegionKind.BlockComment);
		final trivia: Array<Bool> = [];
		var start: Int = 0;
		var next: Int = 0;
		for (line in lines) {
			var onlyTrivia: Bool = true;
			for (i in start ... start + line.length) if (!SourceText.isSpace(source.fastCodeAt(i))) {
				while (next < comments.length && comments[next].to <= i) next++;
				if (next >= comments.length || comments[next].from > i) {
					onlyTrivia = false;
					break;
				}
			}
			trivia.push(onlyTrivia);
			start += line.length + 1;
		}
		return trivia;
	}

}
