package anyparse.check.common.types;

import anyparse.check.Check.DefaultOff;
import anyparse.check.Check.VolatileMessage;
import anyparse.check.common.design.threads.CatchTypes;
import anyparse.ds.Set;
import anyparse.query.BoolExprShape;
import anyparse.query.IndexScope;
import anyparse.query.ParseGate;
import anyparse.query.ShownPath;
import anyparse.query.SourceText;
import anyparse.query.StdResolver;
import anyparse.query.SymbolIndex;
import anyparse.query.TokenSpans;
import anyparse.query.TypeInfoProvider;
import anyparse.query.TypeRefPrinter;
import anyparse.util.Compare;
import anyparse.util.NameList;

using anyparse.util.Groups;
using anyparse.util.Strings;

/** The resolved grammar seams of one `prefer-typed-throw` run — read once per `run` / `fix` rather than per node. */
private typedef Seams = {
	var throwKinds: Array<String>;
	var stringKinds: Array<String>;
	var parenKind: Null<String>;
	var condKind: Null<String>;
	var exceptionPath: String;
	var blockingCatchTypes: Array<String>;
}

/**
 * A `catch` clause that keeps the rewrite closed: its file as a message names it, its 1-based line, null for a file whose text
 * the index lost, and whether the file belongs to a third-party library rather than the project.
 */
private typedef BlockingClause = { final file: String; final line: Null<Int>; final library: Bool; }

/**
 * Flags `throw '<string>'` — a raw string thrown as an exception. The value carries no
 * type, no stack and no uniform API; the canonical form boxes it
 * (`throw new Exception('<string>')`, `RefShape.exceptionTypePath`), which every
 * `catch (e:Exception)` handler binds with the full wrapper API. `Info`.
 *
 * ## Default OFF — opt-in
 *
 * A `DefaultOff` marker: dropped from the default set and from a bare `lint … --all`
 * report unless a project opts in via `apq.json`
 * (`"rules": { "prefer-typed-throw": { "enabled": true } }`), or an explicit
 * `--rule prefer-typed-throw` selects it. Boxing a throw is a project-wide convention
 * decision, not a universal default.
 *
 * ## What is flagged
 *
 * A `throwKinds` node whose single operand — parentheses peeled — is a
 * `stringLiteralKinds` node: a plain literal (`throw 'boom'`) or an INTERPOLATED one
 * (`throw 'bad $id'`), both of which the rewrite carries through verbatim as the
 * constructor argument. `throw <expr>` of any other shape is out of scope: only a literal
 * is provably a raw String at the throw site, and only a literal can be moved into the
 * constructor with no evaluation-order question.
 *
 * ## The catch-clause gate — fail closed over the PROJECT scope
 *
 * Boxing changes what a handler sees. A `catch (e:String)` clause STOPS MATCHING a boxed
 * throw altogether; so does a `catch (e:ValueException)` (the runtime wraps a RAW throw in
 * that, never a boxed one); a `catch (e:Dynamic)` / `catch (e:Any)` still matches but now binds
 * the wrapper object instead of the raw string, so a body reading the raw value's API changes
 * behaviour. None is decidable per-file — the handler can live anywhere the thrower's call
 * reaches. So the gate scans the report files UNION the configured library roots (via
 * `IndexScope.resolutionIndexOf`): if ANY `catch` clause there is typed one of those
 * names, the rule DEGRADES WHOLESALE to report-only — every finding keeps its diagnostic, no
 * finding gets an edit. A source the index could not PARSE is scanned like any
 * other — the gate reads clause heads alone and the index retains its bytes — so a skipped project file
 * degrades only when its own text carries such a clause. The `Cli` fixed-point loop lists this
 * rule in
 * `fullScopeIds` so a later pass sees every file rather than the changed subset. With NO
 * resolution scope at all (a direct `check.run`) the gate can only answer for the files it is
 * handed — its proof is only as wide as the run.
 *
 * ## Why the auto-discovered std is excluded from that scan
 *
 * Every file the implicitly discovered std contributed is skipped, recognised by
 * `StdResolver.isStdFile` — the SAME memoised `stdDir` the scope itself was built from, never
 * a guess at a `/std/` path segment. The argument is reachability, not volume: a `String` /
 * `Dynamic` catch inside std guards std-internal throws within std's own call boundaries, and a
 * PROJECT throw converted to `haxe.Exception` cannot change which std-internal throws those
 * clauses see. Scanning them only imports a verdict about code the rewrite can never reach.
 *
 * Left in, that verdict was not fail-closed but permanently closed: the std itself
 * ships such clauses (`haxe.ds.BalancedTree` catches `String`; `haxe.io.Bytes`,
 * `haxe.io.BytesInput`, `haxe.Template`, `sys.Http` and friends catch `Dynamic`), so on any
 * Haxe-equipped machine the implicit std joined the scope and degraded EVERY run — the fix arm
 * opened only under `APQ_NO_STD` / `"resolutionStd": false`, which is to say never.
 *
 * The PROJECT half keeps the full fail-closed treatment, and that half is the point: a
 * project's own `catch (msg:String)` — a vendored crash reporter, say — does sit on a path a
 * project throw reaches, so ONE such clause anywhere in report or library scope still degrades
 * the whole rule. The edge the exclusion knowingly buys is a project callback handed INTO std
 * and invoked inside a std `try`; a rule that can never act is the worse trade.
 *
 * ## What a closed gate looks like from the outside
 *
 * On a real tree that catches raw Strings the run reports every finding as degraded and `--fix`
 * writes nothing: a couple of `catch (_: String)` clauses are enough to close the gate
 * permanently, and a caller who reads only `fixed 0 issue(s)` beside a nonzero count
 * concludes the rule has NO autofix. It has one; the DEGRADED message, and the reason `--fix` prints for its unfixed findings, name
 * the first blocking clauses as `file:line`, the project's own before those of its libraries. A tree that wants the rewrite has to
 * stop catching raw Strings first, which is the rule's own argument turned around.
 *
 * The scan reads the HEADS of the clauses, not the files: every `catch` token of code, its head
 * read by the grammar (`GrammarPlugin.caughtType`). It must visit every indexed project source, and a parse of each
 * would dominate the run and answer nothing for one that does not parse. A head the grammar does not read, and a type that is
 * not a plain name, do not degrade. It does NOT resolve names: a clause typed through a
 * `typedef Raw = String` alias reads as `Raw` and does not degrade — a KNOWN unsound miss,
 * since the project's own alias would still be catching a raw String.
 *
 * ## Autofix
 *
 * The literal's span is replaced with `new <Exception>(<literal verbatim>)`, and the
 * exception reference is spelled by `TypeRefPrinter`: the short name when the type is
 * already visible, the short name PLUS an inserted `import haxe.Exception;` when that name
 * is free in the file, else the fully-qualified `haxe.Exception` — so a file that already
 * binds `Exception` to something else is never silently retargeted. A throw inside a
 * conditional-compilation region (`conditionalMemberKind`) always emits the fully-qualified
 * path and adds no import: a top-level import would be unused in a build where that branch
 * is compiled out (the same convention `catch-dynamic` follows).
 */
@:nullSafety(Strict) final class PreferTypedThrow extends RuleBase implements DefaultOff implements VolatileMessage {

	private static inline final RULE_ID: String = 'prefer-typed-throw';

	/** How many blocking clauses a degraded finding names before it counts the rest. */
	private static inline final NAMED_CLAUSES: Int = 3;

	/** The finding message when the catch-clause gate passed — the rewrite is available. */
	private static final MSG_FIXABLE: String = 'a raw string throw — prefer throwing a typed exception';

	/** The clause keyword the gate scans for. */
	private static final CATCH_KEYWORD: String = 'catch';

	/**
	 * Why the gate withheld the rewrite, up to the clauses that closed it; `messageIdentity` masks what follows, since a
	 * clause's line moves with edits that change no finding.
	 */
	private static final DECLINE_LEAD: String =
		'a String / Dynamic / Any catch clause in the resolution scope would stop matching, or rebind, a typed exception: ';

	public function new() {
		super(RULE_ID, 'a throw of a raw string literal, replaceable with a typed exception', RuleCategory.Types);
	}

	public function run(files: Array<{ file: String, source: String }>, plugin: GrammarPlugin): Array<Violation> {
		final seams: Null<Seams> = readSeams(plugin);
		if (seams == null) return [];
		final violations: Array<Violation> = [];
		for (entry in files) {
			final tree: Null<QueryNode> = ParseGate.parseOrNull(plugin, entry.source);
			if (tree == null) continue;
			walkThrows(tree, seams, false, (literal, _) -> {
				final span: Null<Span> = literal.span;
				if (span != null) violations.push({
					file: entry.file,
					span: span,
					rule: RULE_ID,
					severity: Severity.Info,
					message: MSG_FIXABLE
				});
			});
		}
		// The gate reads every source in the resolution scope, so it runs ONLY once a candidate
		// exists — a run that flags nothing must not pay for it.
		final blocking: Array<BlockingClause> = violations.length > 0 ? blockingClauses(files, plugin, seams) : [];
		if (blocking.length == 0) return violations;
		final reason: String = declineReasonOf(blocking);
		for (v in violations) {
			v.message = '$MSG_FIXABLE (report-only: $reason)';
			// The same verdict in the slot `--fix` reads. The message is where a REPORT-mode
			// reader learns why; a `--fix` run prints no findings at all, which is how a tree's
			// degraded findings come to read as "this rule has no autofix".
			v.declineReason = reason;
		}
		return violations;
	}

	/**
	 * Box each flagged literal into `new <Exception>(…)`, plus the import its short form
	 * needs. Only a finding the gate left FIXABLE yields an edit — a degraded run's findings
	 * all carry another message and are skipped, which is what makes the whole-scope verdict
	 * survive the per-file `fix` seam without re-scanning.
	 */
	public function fix(source: String, violations: Array<Violation>, plugin: GrammarPlugin, ?index: SymbolIndex): Array<FixEdit> {
		return RunScan.editsWith(plugin, source, readSeams(plugin), (tree, seams) -> {
			final wanted: Set<String> = new Set<String>();
			var anyFixable: Bool = false;
			for (v in violations) {
				final span: Null<Span> = v.span;
				if (span == null || v.message != MSG_FIXABLE) continue;
				wanted.add('${span.from}:${span.to}');
				anyFixable = true;
			}
			if (!anyFixable) return [];
			final provider: Null<TypeInfoProvider> = RunScan.typeInfoOf(plugin);
			final importMap: Map<String, String> = provider != null ? provider.importMap(source, violations[0].file) : [];
			final printer: TypeRefPrinter = TypeRefPrinter.forFile(
				violations[0].file, source, tree, importMap, plugin, index ?? IndexScope.resolutionIndexOf(plugin)
			);
			final edits: Array<{ span: Span, text: String }> = [];
			walkThrows(tree, seams, false, (literal, insideConditional) -> {
				final span: Null<Span> = literal.span;
				if (span == null || !wanted.has('${span.from}:${span.to}')) return;
				// A conditional region gets the qualified path and no import: a top-level import
				// would be unused in a build where the branch is compiled out.
				final typeText: String = insideConditional ? seams.exceptionPath : printer.print(seams.exceptionPath).text;
				edits.push({ span: span, text: 'new $typeText(${source.substring(span.from, span.to)})' });
			});
			if (edits.length > 0) for (importEdit in printer.pendingImportEdits()) edits.push(importEdit);
			return edits;
		});
	}

	/** The clauses a degraded finding names, and their lines, move with edits elsewhere; the finding stays the same one. */
	public function messageIdentity(message: String): String {
		return MessageMask.maskRestAfter(message, DECLINE_LEAD);
	}

	/**
	 * Visit every `throw <string literal>` in `node`'s subtree, handing the LITERAL node and
	 * whether it sits inside a conditional-compilation region to `found`. The throw's operand
	 * is paren-peeled first, so `throw ('boom')` is the same shape as `throw 'boom'`.
	 */
	private static function walkThrows(node: QueryNode, seams: Seams, insideConditional: Bool, found: (QueryNode, Bool) -> Void): Void {
		if (seams.throwKinds.contains(node.kind) && node.children.length == 1) {
			final operand: QueryNode = BoolExprShape.unwrapParens(node.children[0], seams.parenKind);
			if (seams.stringKinds.contains(operand.kind)) found(operand, insideConditional);
		}
		final childCond: Bool = insideConditional || (seams.condKind != null && node.kind == seams.condKind);
		for (c in node.children) walkThrows(c, seams, childCond, found);
	}

	/**
	 * Every `catch` clause typed `String` or a catch-all name in the PROJECT half of the resolution
	 * scope, the project's own before those of its third-party libraries, then by file and line, so a narrow run names
	 * the clauses the whole one does; one is enough to degrade the whole rule to report-only. The report
	 * `files` are read from memory; the resolution index — report files UNION the configured library
	 * roots — after them, skipping the sources already seen AND every file the auto-discovered std
	 * contributed (`StdResolver.isStdFile`; the class doc has the reachability argument).
	 *
	 * A SKIP-PARSED source is scanned like any other. The gate reads clause heads alone, so parse
	 * status withholds nothing from it — asked as `skippedFiles().length > 0` it degraded the rule
	 * run-wide for one unreadable file that may hold no `catch` at all.
	 */
	private static function blockingClauses(
		files: Array<{ file: String, source: String }>, plugin: GrammarPlugin, seams: Seams
	): Array<BlockingClause> {
		final blocking: Array<String> = seams.blockingCatchTypes;
		final clauses: Array<BlockingClause> = [
			for (entry in files) for (clause in clausesOf(entry.file, entry.source, false, blocking, plugin)) clause
		];
		final index: Null<SymbolIndex> = IndexScope.resolutionIndexOf(plugin);
		if (index != null) {
			final scanned: Map<String, Bool> = [ for (entry in files) entry.file => true ];
			// A source the index could not PARSE never enters `allFiles`, yet the builder RETAINS its text,
			// so the token scan asks it the clause question exactly as of every other file. A file with no
			// text blocks unread: the fail-closed arm of the builder's contract, not a live case.
			final held: Array<String> = index.skippedFiles().concat(index.allFiles().map(info -> info.file));
			for (file in held)
				if (!scanned.exists(file) && !StdResolver.isStdFile(file))
					for (clause in clausesOf(file, index.sourceOf(file), index.isThirdParty(file), blocking, plugin)) clauses.push(clause);
		}
		clauses.sort(Compare.asc(clause -> clause.library ? 1 : 0, clause -> clause.file, clause -> clause.line ?? 0));
		return clauses;
	}

	/**
	 * The 1-based line of every `catch` clause in `source` typed a `blocking` nominal. Each clause is read by its head alone, so a
	 * skipped source answers like any other (see the class doc).
	 */
	private static function blockingCatchLines(source: String, blocking: Array<String>, plugin: GrammarPlugin): Array<Int> {
		final shape: RefShape = plugin.refShape();
		return [
			for (at in TokenSpans.codeWordOffsets(source, 0, source.length, CATCH_KEYWORD, plugin))
				if (closesGate(plugin.caughtType(source, at), blocking, shape)) source.lineOf(at)
		];
	}

	/**
	 * The grammar seams this check needs, or null when any required one is unset — the check
	 * is then a no-op. `blockingCatchTypes` unions three sets: the grammar's catch-all names, its
	 * STRING literal type name (read off `literalTypeNames` through a `stringLiteralKinds` kind
	 * rather than hardcoded — the type a boxed throw stops matching), and the simple name of
	 * `rawThrowWrapperTypePath` (Haxe's `ValueException`: the runtime wraps a RAW throw in it, so
	 * a clause typed that way matches before the rewrite and not after).
	 */
	private static function readSeams(plugin: GrammarPlugin): Null<Seams> {
		final shape: RefShape = plugin.refShape();
		final throwKinds: Array<String> = shape.throwKinds ?? [];
		final stringKinds: Array<String> = shape.stringLiteralKinds ?? [];
		final exceptionPath: Null<String> = shape.exceptionTypePath;
		if (throwKinds.length == 0 || stringKinds.length == 0 || exceptionPath == null) return null;
		final blocking: Array<String> = (shape.catchAllTypeNames ?? []).copy();
		final literalTypes: Map<String, String> = shape.literalTypeNames ?? [];
		for (k in stringKinds) {
			final t: Null<String> = literalTypes[k];
			if (t != null && !blocking.contains(t)) blocking.push(t);
		}
		final wrapper: Null<String> = shape.rawThrowWrapperTypePath;
		if (wrapper != null) {
			final simple: String = SourceText.lastSegment(wrapper);
			blocking.pushUnique(simple);
		}
		return {
			throwKinds: throwKinds,
			stringKinds: stringKinds,
			parenKind: shape.parenKind,
			condKind: shape.conditionalMemberKind,
			exceptionPath: exceptionPath,
			blockingCatchTypes: blocking
		};
	}

	/**
	 * The text a degraded finding of the run carries, naming the first of the `blocking` clauses as `file:line`: ONE text, put
	 * into the message and `Violation.declineReason` alike, so the report and the `--fix` ledger never say different things.
	 */
	private static function declineReasonOf(blocking: Array<BlockingClause>): String {
		return DECLINE_LEAD
			+ NameList.firstFew(blocking.map(clause -> clause.line == null ? clause.file : '${clause.file}:${clause.line}'), NAMED_CLAUSES);
	}

	/** The blocking clauses of `file`; a `source` the index lost blocks as a whole, named without a line. */
	private static function clausesOf(
		file: String, source: Null<String>, library: Bool, blocking: Array<String>, plugin: GrammarPlugin
	): Array<BlockingClause> {
		final shown: String = ShownPath.of(file);
		return source == null
			? [{ file: shown, line: null, library: library }]
			: blockingCatchLines(source, blocking, plugin).map(line -> { file: shown, line: line, library: library });
	}

	/**
	 * Whether a clause that catches `type` keeps the gate closed: a plain named type whose simple name is a `blocking` one. A clause
	 * with no type to read (null) and a type of any other shape name nothing, so they never do.
	 */
	private static function closesGate(type: Null<QueryNode>, blocking: Array<String>, shape: RefShape): Bool {
		final name: Null<String> = type == null ? null : TypeResolver.simpleNominalName(CatchTypes.writtenType(type, shape));
		return name != null && blocking.contains(name);
	}

}
