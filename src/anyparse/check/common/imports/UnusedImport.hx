package anyparse.check.common.imports;

import anyparse.check.Check.ReferenceVerdict;
import anyparse.check.Check.RiskyArm;
import anyparse.check.Check.RiskyCrossFileEdit;
import anyparse.check.Check.ScopeDependent;
import anyparse.check.scan.UsingSites;
import anyparse.query.LexicalRegions.LexRegion;
import anyparse.query.LexicalRegions.LexRegionKind;
import anyparse.query.ModuleScan;
import anyparse.query.OccurrenceScan;
import anyparse.query.RefactorSupport;
import anyparse.query.SourceComments;
import anyparse.query.SymbolIndex;

/**
 * One file's text plus the two masks every reference test takes. `excluded` is where an occurrence
 * does not count at all — the file's own import statements, plus its comment regions, since a
 * comment resolves no type. `commentRegions` is the same comment list under its OTHER job: a `.`
 * inside a comment qualifies nothing, so the dotted-tail test has to know where comments are
 * even for an occurrence outside them. Both hoisted once per file. `sites` is the file's door
 * to the typing service (`UsingSites`), which the `using` arm asks of each extension-shaped
 * occurrence; it parses and types the file only when first asked.
 */
private typedef FileScan = {
	file: String,
	source: String,
	excluded: Array<Span>,
	commentRegions: Array<Span>,
	matchMask: Array<Span>,
	sites: UsingSites
};

/**
 * What one run knows about the modules its import statements name, built once and asked per statement.
 * `resolveIndex` is the resolution index, or the report index when the plugin has no resolution scope;
 * the two `report*` maps stay report-scoped because the arms reading them DELETE on a complete symbol
 * set, which a partially indexed library cannot vouch for; `membersByModule` is report UNION the project's own
 * `resolutionRoots`, which are complete, and never a library.
 */
private typedef ImportEvidence = {
	final resolveIndex: SymbolIndex;
	final moduleTypes: Map<String, Array<String>>;
	final bindings: ImportBindings;
	final membersByPath: Map<String, Array<String>>;
	final reportMembersByPath: Map<String, Array<String>>;
	final membersByModule: Map<String, Array<String>>;
};

/**
 * Flags `import` / `using` statements whose bound name is never referenced
 * elsewhere in the same file. Import extraction (kind / alias / span,
 * skip-parse handling) rides on the cross-file `SymbolIndex`; the "is it
 * referenced" test is a raw word-boundary scan of the source, OUTSIDE the
 * import statements themselves.
 *
 * ## Why a raw scan, not the AST
 *
 * An earlier version collected occurrences from the plugin's `parseFile` +
 * `parseFileTypeRefs` trees. That MISSED references the type projection does
 * not surface — a type nested in `Array<{ f: Array<Name> }>`, for one — and
 * `lint --fix` then deleted a needed import, breaking the build. A raw word-boundary
 * scan catches every reference the compiler can see, at the cost of also
 * counting the name inside STRING literals. That trade is the right one for an autofix: err
 * toward a false NEGATIVE (a missed unused import) over a false POSITIVE (deleting a needed
 * one), and a string is where the trade earns its keep — `Type.resolveClass('Foo')` and the
 * macro family reach a type through one, and nothing else in the check would see them.
 *
 * COMMENTS are masked out. A comment resolves nothing, so the false-positive risk the string
 * case carries does not exist there, and counting them hides dead imports that delete with the
 * build still green.
 *
 * ## Dotted tails do not count
 *
 * The one occurrence class the scan does NOT accept is a qualified tail:
 * `RefactorSupport.referencedUnqualifiedInRange` drops an occurrence whose
 * preceding non-whitespace char is a qualification `.`. An import binds a
 * SIMPLE name, while a dotted path resolves from its root — a file whose only
 * mentions of the bound name are `haxe.macro.Context.currentPos()` needs no
 * import, and counting those tails kept such an import alive forever. The
 * root of a path is not dot-preceded and still counts (`Mod.VALUE` is what
 * `import pkg.Mod;` provides), and a `...` dot is the range / rest operator,
 * never a qualifier — `for (i in 0...Limit.MAX)` is a bare reference.
 *
 * ## Conservative by design
 *
 * The bound name of an `import pkg.Mod;` / `import pkg.Mod.Sub;` is the leaf
 * segment (`Mod` / `Sub`); for `import pkg.Mod as Alias;` it is the alias. If
 * that name occurs as no word-boundary token anywhere outside the import
 * statements the import is unused → `Warning` — except a plain module import
 * whose module is IN the lint file set: it binds every top-level type of the
 * module, so a reference to any SECONDARY type keeps it (see
 * `secondaryTypeReferenced`), and so does a bare reference to any VALUE it
 * binds (`valuesKeepAlive`, reading `ImportBindings`): a constructor or enum-abstract value of any
 * non-private type of the module — a secondary enum's too, a typedef's target's too — and a
 * MODULE-LEVEL field (`modfn()` keeps `import v.Fns;`). A known module whose value names cannot be
 * listed stays an `Info`. Resolved only when the module is in the lint set or the resolution scope,
 * so run `--fix` project-wide. The remaining forms:
 *
 *  - `import pkg.Type.*;` (static wildcard) — when `Type` is in the lint set
 *    its static fields / enum(-abstract) values / constructors are known, so
 *    a bare reference to any keeps the import and none referenced is a
 *    deletable `Warning` (`addWildViolation`). A package `import pkg.*;` or a
 *    wildcard on an out-of-set type has an unknown symbol set and stays an
 *    unverifiable `Info`.
 *  - `using pkg.Mod;` — in use when its bound name is referenced (a static /
 *    type use such as `StringTools.fastCodeAt`) OR one of the extension
 *    methods it provides is called as `.method(` at an access the statement may
 *    bind — asked of the typing service through `UsingSites`, the door
 *    `move-member` asks too: an access binding a member of its receiver's type,
 *    another `using`'s extension, or one whose every candidate here rejects the
 *    receiver is no use, and an access it cannot type is one. Verified-unused when the
 *    module's methods are known (`knownExtensionMethods`, a `Warning` that
 *    `--fix` deletes); an unknown module stays an `Info`. See
 *    `addUsingViolation`.
 *
 * ## Report vs fix
 *
 * `fix` emits an empty-text edit over the statement span of every `Warning`,
 * so `lint --fix` deletes exactly the imports the scan PROVED unreferenced.
 * Everything the scan cannot prove is an `Info` and is report-only: a
 * wildcard or `using` whose symbol set is outside the lint scope, an import
 * whose declaring module is not in the scope, and any `#if`-guarded import
 * (the branch-blind scan cannot tell used-here from used-in-another-branch,
 * and a deletion inside a conditional region would be unsafe).
 */
@:nullSafety(Strict)
final class UnusedImport extends RuleBase implements ScopeDependent implements RiskyArm implements ReferenceVerdict {

	/**
	 * The half of a `not in lint scope` message that is the GUARD's sentence rather than the
	 * import's name — shared with `DECLINE_NOT_IN_SCOPE` below so the reported message and the
	 * `--fix` ledger's reason cannot drift apart. Same contract for the three constants after it.
	 */
	private static inline final MSG_NOT_IN_SCOPE: String =
		'declaration not in lint scope, cannot verify unused (lint with its source module included)';

	/** The wildcard arm's own words for "the symbol set behind this import is unknown". */
	private static inline final MSG_WILD_UNTRACKED: String = 'usage not tracked';

	/** The `using` arm's own words for the same unknown symbol set. */
	private static inline final MSG_USING_UNTRACKED: String = 'extension use not tracked';

	/** The suffix `make` appends when it caps a guarded `Warning` at `Info`. */
	private static inline final MSG_GUARDED: String = '`#if`-guarded, so advisory only: delete it by hand';

	/** The value arm's own words for "a name set behind this import cannot be listed". */
	private static inline final MSG_VALUES_UNLISTED: String =
		'its constructors or module-level fields cannot be listed, cannot verify unused';

	/**
	 * Why `fix` produced nothing for a finding, per arm — the sentence `apq lint --fix` prints after
	 * `fix DECLINED — `. Each one OPENS with the constant its own message is built from, so the two
	 * are one string by construction: a reader of the report and a reader of the ledger get the same
	 * verdict, and editing either edits both.
	 *
	 * `fix` deletes exactly the `Warning`s, so every `Info` this check emits IS a decline, and each
	 * of the four is a different question the run could not answer — which is why one reason per arm,
	 * written where the arm decides, and not one sentence for the rule.
	 */
	private static final DECLINE_NOT_IN_SCOPE: String = '$MSG_NOT_IN_SCOPE — the module is declared in no file this run read, so a '
		+ 'SECONDARY top-level type or a bare enum constructor of it could be the reference that keeps the import alive; deleting one '
		+ 'on the bound name alone broke real builds. Lint the project root, or add the module\'s root to `resolutionLibs`.';

	/** Why a wildcard import is never deleted: nobody can enumerate what it brings into scope. */
	private static final DECLINE_WILD_UNTRACKED: String = '$MSG_WILD_UNTRACKED — a package wildcard, or one on a type outside the '
		+ 'report set, has an unknown member set, so no reference test can prove that NONE of its members is used';

	/** Why an unrecognised `using` is never deleted: an extension call cannot be ruled out. */
	private static final DECLINE_USING_UNTRACKED: String = '$MSG_USING_UNTRACKED — the module\'s extension methods are known neither '
		+ 'to the std probe nor to the report and project index, so a `.method(` call on any receiver could be resolving through it';

	/** Why a guarded import stays advisory even when the scan PROVED it unused. */
	private static final DECLINE_GUARDED: String = '$MSG_GUARDED — the verdict holds in every branch (the scan reads the raw text of '
		+ 'all of them), but the canonicaliser normalises the module-level import block ONLY, so deleting a span inside a `#if` region '
		+ 'leaves the emptied line behind as a second blank';

	/** Why an import whose value names cannot be listed is never deleted. */
	private static final DECLINE_VALUES_UNLISTED: String = '$MSG_VALUES_UNLISTED — a module the index knows declares an enum or abstract '
		+ 'a build macro shapes, so a bare constructor of it could be the reference that keeps the import alive';

	/**
	 * The marker of the risky arm's findings: a module whose values were listed only by reading an unresolved typedef target as
	 * binding none. Haxe brings that target's constructors into bare scope, so only the compiler can prove the import dead.
	 */
	private static final MSG_ORACLE_ONLY: String =
		'(a typedef of its module aliases a type outside the scope, whose constructors may be in use: the fix needs the compiler oracle)';

	/** Why the safe arm leaves a risky-arm finding to the oracle. */
	private static final DECLINE_ORACLE_ONLY: String = 'a typedef of the module aliases a type the resolution scope does not hold, and '
		+ 'its bare constructors would be bound through this import, so only a compile can prove the deletion safe';

	public function new() {
		super('unused-import', 'import whose bound name is never referenced in the file', RuleCategory.Imports);
	}

	public function run(files: Array<{ file: String, source: String }>, plugin: GrammarPlugin): Array<Violation> {
		final sourceOf: Map<String, String> = [];
		for (entry in files) sourceOf[entry.file] = entry.source;

		// The report-scoped index drives the per-file violation loop and the
		// report-scoped member set (kept report-scoped so a wildcard / `using`
		// verdict never widens).
		final index: SymbolIndex = IndexScope.report(files, plugin);
		final evidence: ImportEvidence = evidenceOf(index, plugin);
		final violations: Array<Violation> = [];
		for (info in index.allFiles()) {
			final scans: Null<Array<FileScan>> = readerScans(info, plugin.ambientImportGovernance(info.file), sourceOf, plugin, index);
			if (scans == null) continue;
			final ignoreModules: Array<String> = plugin.checkOverrides(info.file)?.unusedImportIgnoreModules ?? [];
			for (imp in info.imports) if (!moduleIgnored(imp, ignoreModules))
				addViolation(violations, info.file, imp, readersOf(scans, imp, info.file, evidence.resolveIndex), plugin, evidence);
		}
		return violations;
	}

	/**
	 * Fix the unused-import `Warning`s by deleting the import statement (its
	 * span — which is the whole `import …;` line). The wildcard / `using`
	 * `Info` advisories are deliberately NOT fixed: they cannot be verified,
	 * so removing one could break the file. The caller batches these edits
	 * into one whole-file `canonicalize`, which drops the now-blank line.
	 *
	 * The gate here is one line — `severity == Warning` — but the DECISION it
	 * reads was taken in `run`, one arm per unverifiable form, so that is where
	 * each `Violation.declineReason` is written (see the `DECLINE_*` constants).
	 * Nearly every finding on a real tree takes this branch, and without the reason
	 * travelling with them the run reports the rule as having withheld an autofix
	 * "without saying why".
	 */
	public function fix(
		source: String, violations: Array<Violation>, plugin: GrammarPlugin, ?index: SymbolIndex
	): Array<{ span: Span, text: String }> {
		final edits: Array<{ span: Span, text: String }> = [];
		for (v in violations) if (v.severity == Severity.Warning) {
			if (oracleOnly(v)) {
				v.declineReason = DECLINE_ORACLE_ONLY;
				continue;
			}
			final span: Null<Span> = v.span;
			if (span != null) edits.push({ span: span, text: '' });
		}
		return edits;
	}

	public function riskyArmFindings(violations: Array<Violation>): Array<Violation> {
		return violations.filter(v -> v.severity == Severity.Warning && oracleOnly(v));
	}

	/** The risky arm deletes the statement, exactly as the safe arm does; the verifier's compile is what earns it. */
	public function riskyFix(
		source: String, violations: Array<Violation>, plugin: GrammarPlugin, ?index: SymbolIndex
	): Array<{ span: Span, text: String }> {
		return [ for (v in violations) if (v.span != null) { span: v.span, text: '' } ];
	}

	public function riskyCrossFileFindings(violations: Array<Violation>): Array<Violation> {
		return [];
	}

	public function riskyCrossFileFix(
		files: Array<{ file: String, source: String }>, violations: Array<Violation>, plugin: GrammarPlugin, ?index: SymbolIndex
	): Array<RiskyCrossFileEdit> {
		return [];
	}

	/**
	 * For each statement of the ambient source `info`, aligned with `info.imports`, the governed modules that
	 * READ it; null when `info` is no ambient source or its governed set could not be established.
	 *
	 * A module reads a statement unless this rule's own test, asked of that module ALONE, proves the
	 * statement dead there. Every verdict the test cannot reach counts as a read, which is the direction a
	 * caller taking the statement away from the non-readers must err in. The declaring module of an
	 * imported type is no reader, exactly as in `run`; the declaring module of a `using` reads it through an
	 * extension-style call only, since every bare mention of the name there binds its own declaration.
	 */
	public static function ambientReaders(info: FileInfo, plugin: GrammarPlugin, index: SymbolIndex): Null<Array<Array<String>>> {
		final governance: Null<AmbientImportGovernance> = plugin.ambientImportGovernance(info.file);
		if (governance == null) return null;
		final scans: Null<Array<FileScan>> = readerScans(info, governance, [], plugin, index);
		if (scans == null) return null;
		final evidence: ImportEvidence = evidenceOf(index, plugin);
		return [
			for (imp in info.imports)
				[
					for (scan in readersOf(scans, imp, info.file, evidence.resolveIndex))
						if (!provenDeadIn(scan, info.file, imp, plugin, evidence)) scan.file
				]
		];
	}

	/** Whether `imp`'s full module path is in a checkstyle `ignoreModules` list. */
	private static inline function moduleIgnored(imp: ImportInfo, ignore: Array<String>): Bool {
		return ignore.contains(imp.raw);
	}

	/**
	 * Is `name` referenced as a SIMPLE name anywhere in the file, outside its own import
	 * statements and outside its comments? The one liveness test every arm of the check asks — see
	 * `RefactorSupport.referencedUnqualifiedInRange` for why a dotted tail is not
	 * a reference.
	 */
	private static inline function referenced(scans: Array<FileScan>, name: String): Bool {
		return scans.exists(scan ->
			OccurrenceScan.referencedUnqualifiedInRange(
				scan.source, name, 0, scan.source.length, scan.excluded, scan.commentRegions, scan.matchMask
			)
		);
	}

	private static inline function oracleOnly(v: Violation): Bool {
		return v.message.endsWith(MSG_ORACLE_ONLY);
	}

	/**
	 * The readers whose text decides `info`'s own import statements, or null when they could not be
	 * established and no verdict about the file is safe.
	 *
	 * An ordinary module is its own reader. An AMBIENT source is not: its statements are read by the
	 * modules under its directory and never by its own text, which is nothing but those statements —
	 * judged against itself every one reads as dead and `fix` deletes a load-bearing import.
	 */
	private static function readerScans(
		info: FileInfo, governance: Null<AmbientImportGovernance>, sourceOf: Map<String, String>, plugin: GrammarPlugin, index: SymbolIndex
	): Null<Array<FileScan>> {
		return if (governance == null)
			[scanOf(info.file, sourceOf[info.file] ?? '', plugin, info.imports, index)]
		else if (governance.bounded)
			governance.governs.map(governed -> scanOf(governed.file, governed.source, plugin, [], index))
		else
			null;
	}

	/**
	 * One reader's scan. `imports` is the statement list to EXCLUDE, since an occurrence inside a
	 * file's own import statement is not a use of the name it binds; the comment regions join it
	 * because a comment resolves no type. String literals are deliberately NOT masked — see the class
	 * doc — while a REGEX literal is, the one additional inert kind that is never a
	 * `Type.resolveClass('Foo')`-style reflection lookup and so cannot keep a deletable import alive.
	 *
	 * A module read from disk as the reader of an AMBIENT source arrives with no extracted import
	 * list, and passing none only makes the used-test more GENEROUS — the direction a verdict whose
	 * fix deletes the statement must err in.
	 */
	private static function scanOf(
		file: String, source: String, plugin: GrammarPlugin, imports: Array<ImportInfo>, index: SymbolIndex
	): FileScan {
		final regions: Array<LexRegion> = plugin.lexicalRegions(source);
		final comments: Array<Span> = SourceComments.collectCommentRegions(regions);
		return {
			file: file,
			source: source,
			excluded: imports.map(imp -> imp.span).concat(comments),
			commentRegions: comments,
			matchMask: [ for (r in regions) if (r.kind == LexRegionKind.RegexLit) new Span(r.from, r.to) ],
			sites: new UsingSites(source, plugin, file, index)
		};
	}

	/**
	 * `scans` without the reader that DECLARES what `imp` imports — a module's own declaration of a
	 * type is not a use of an import of it, and no module ever needs an import of itself.
	 *
	 * An `import` ONLY, and the asymmetry is the whole contract: a module's own declaration outranks an
	 * import of itself, so it never needs one and its `class T` is not a use of one — but a module does
	 * NOT `using` itself, so one that calls its own statics extension-style depends on a `using` of
	 * itself, and when that `using` is the ambient one the declaring file is a genuine READER. Dropping
	 * it there deletes a load-bearing statement.
	 *
	 * Only an AMBIENT source can reach this: its governed set is every module under its directory, the
	 * declaring module included, and the used-test is textual, so the declaring file's own `class T`
	 * kept every `import a.T;` of an ambient source above `a/` alive forever. A declaring file the run
	 * did not index is not dropped, which leaves the older, more generous answer.
	 *
	 * `own` is never dropped. A module that imports a SUB-MODULE type of itself needs no import for it,
	 * but that is `redundant-import`'s question — this rule's own test would call the name unreferenced
	 * and its fix would delete a statement on a verdict about visibility it never made.
	 */
	private static function readersOf(scans: Array<FileScan>, imp: ImportInfo, own: String, index: SymbolIndex): Array<FileScan> {
		if (imp.kind != ImportKind.Import) return scans;
		final declaring: Array<String> = [ for (r in index.refs.resolveQualifiedRefAll(imp.raw)) if (r.file.file != own) r.file.file ];
		return declaring.length == 0 ? scans : scans.filter(s -> !declaring.contains(s.file));
	}

	/** Whether this rule's own test, asked of the one reader `scan`, proves `imp` dead there — a deletable verdict, never an advisory. */
	private static function provenDeadIn(
		scan: FileScan, file: String, imp: ImportInfo, plugin: GrammarPlugin, evidence: ImportEvidence
	): Bool {
		final verdict: Array<Violation> = [];
		addViolation(verdict, file, imp, [scan], plugin, evidence);
		return verdict.exists(v -> v.severity == Severity.Warning);
	}

	/**
	 * Everything a run knows about the modules its statements name, over `index` and the resolution scope the
	 * plugin carries: the type names each module declares, which a plain module import binds all of; the
	 * value names each statement binds; and the member sets the existence gate and the wildcard and `using`
	 * arms read.
	 */
	private static function evidenceOf(index: SymbolIndex, plugin: GrammarPlugin): ImportEvidence {
		// The resolution index — report files UNION configured library roots — when the plugin carries a
		// resolution scope, else the report index. Named-import liveness and existence resolve against it, so
		// an unused library import becomes a verifiable deletable Warning, while a library import kept live by
		// a secondary type / bare enum constructor stays live.
		final resolveIndex: SymbolIndex = IndexScope.resolutionIndexOf(plugin) ?? index;
		final moduleTypes: Map<String, Array<String>> = [];
		for (info in resolveIndex.allFiles()) moduleTypes[info.module] = [ for (t in info.types) t.name ];
		final membersByPath: Map<String, Array<String>> = membersByImportPath(resolveIndex);
		final projectFiles: Null<Array<{ file: String, source: String }>> = RefactorSupport.resolutionProjectSourcesOf(plugin);
		final projectIndex: Null<SymbolIndex> = projectFiles == null ? null : IndexScope.over(projectFiles, plugin);
		return {
			resolveIndex: resolveIndex,
			moduleTypes: moduleTypes,
			bindings: new ImportBindings(() -> resolveIndex, plugin),
			membersByPath: membersByPath,
			// A static wildcard and a `using` the std probe does not recognise must know their SYMBOL SET in
			// full before they may warn, so neither verdict widens to the library: report-scoped, reusing the
			// resolution map when there is no scope.
			reportMembersByPath: resolveIndex == index ? membersByPath : membersByImportPath(index),
			// Every top-level type of a module contributes static extensions, so the `using` arm reads a
			// per-MODULE set; a module of the project's own `resolutionRoots` is a known set even outside the report set,
			// so a narrow lint does not leave its `using` unverifiable. A library stays report-scoped: its extension
			// surface is not its modules' statics alone (`@:using`).
			membersByModule: UsingSites.membersByModule(projectIndex ?? index)
		};
	}

	/**
	 * Append the verdict for one import. A wildcard (`import pkg.*;`) is an
	 * unverifiable `Info`; a `using` is delegated to `addUsingViolation`; every
	 * other form is a `Warning` when its bound name is not referenced outside
	 * the import statements AND (for a plain resolvable module import — report
	 * set or resolution scope) no secondary top-level type of the module is
	 * referenced either.
	 *
	 * A `#if`-guarded import takes exactly the same arms. `referenced` scans the
	 * raw text of EVERY branch, so a bound name absent from the whole file is
	 * unused whichever branch compiles — guardedness is a property of the DELETE
	 * mechanics, not of the verdict, and `make` caps it there. Short-circuiting it
	 * into a blanket "cannot verify unused" `Info` discarded the secondary-type,
	 * enum-ctor, `using` and scope-existence evidence, and reported every guarded
	 * import of a macro-heavy tree as an unactionable advisory, the provably dead ones among
	 * the live.
	 */
	private static function addViolation(
		out: Array<Violation>, file: String, imp: ImportInfo, scans: Array<FileScan>, plugin: GrammarPlugin, evidence: ImportEvidence
	): Void {
		final moduleTypes: Map<String, Array<String>> = evidence.moduleTypes;
		final membersByPath: Map<String, Array<String>> = evidence.membersByPath;
		switch imp.kind {
			case ImportKind.Wild:
				addWildViolation(out, file, imp, scans, evidence.reportMembersByPath);
			case ImportKind.Using:
				addUsingViolation(out, file, imp, scans, plugin, evidence);
			case _:
				final bound: String = imp.alias ?? SourceText.lastSegment(imp.raw);
				if (referenced(scans, bound)) return;
				// A plain `import pkg.Mod;` binds every top-level type of the
				// module, not only the main one — a reference to a SECONDARY
				// typedef/enum keeps the import even though `Mod` itself is
				// never named (deleting it broke real builds). Resolvable when
				// the module is in the report set OR the resolution scope (a
				// library root); a module resolvable in neither (stdlib, an
				// unconfigured haxelib) falls back to the bound-name verdict. An
				// alias import binds just the alias — never widened.
				if (imp.kind == ImportKind.Import && secondaryTypeReferenced(imp.raw, bound, scans, moduleTypes)) return;
				// The VALUES a plain import binds keep it as surely as its types: a bare constructor
				// or enum-abstract value of any type it imports (`Assert.equals(Private, m)`, a
				// secondary enum's too) and a module-level field of the module (`modfn()` needs
				// `import v.Fns;` though `Fns` is never named) — deleting the only binder breaks the
				// build, deleting the LAST of two silently hands the name to the other.
				if (imp.kind == ImportKind.Import && valuesKeepAlive(out, file, imp, scans, evidence.bindings, membersByPath)) return;
				if (imp.kind == ImportKind.Import && !membersByPath.exists(imp.raw)) {
					out.push(make(file, imp, Severity.Info, 'import \'${imp.raw}\': $MSG_NOT_IN_SCOPE', DECLINE_NOT_IN_SCOPE));
					return;
				}
				// `raw` is the BOUND NAME — the right thing for this rule to judge, and for an alias
				// statement the wrong thing to LABEL a finding with: one file may bind one alias name
				// twice, `#if`-guarded or not (`import a.One as U; import a.Two as U;` compiles, and
				// the last one wins), and two findings both reading `unused import 'U'` name different
				// statements a reader cannot tell apart. The module each binds is what separates them,
				// and it is exactly the half `raw` cannot carry.
				final path: Null<String> = imp.kind == ImportKind.Alias ? SymbolIndex.pathImportedBy(imp) : null;
				out.push(make(file, imp, Severity.Warning, 'unused import \'${imp.raw}\'${path == null ? '' : ' (binds $path)'}'));
		}
	}

	/** True when any OTHER top-level type of in-set module `raw` is referenced in the file outside the imports. */
	private static function secondaryTypeReferenced(
		raw: String, bound: String, scans: Array<FileScan>, moduleTypes: Map<String, Array<String>>
	): Bool {
		final types: Null<Array<String>> = moduleTypes[raw];
		return types != null && types.exists(name -> name != bound && referenced(scans, name));
	}

	/**
	 * Build one violation, capping a `#if`-guarded import's verdict at `Info`.
	 *
	 * Guardedness does not change what is TRUE — `referenced` reads the raw text of
	 * every branch, so a bound name absent from the whole file is unused in every
	 * configuration, and the arms above resolve a guarded import exactly like a
	 * top-level one. It changes what the FIX may do. Deleting a span inside a `#if`
	 * region is safe but not clean: the canonicaliser normalises the module-level
	 * import block only, so the emptied line survives as a second blank, and
	 * deleting the region's last member leaves an empty `#if`/`#end` pair welded to
	 * the next declaration. Until the writer normalises inside a conditional, a
	 * guarded verdict is reported with its real reason and left to a human.
	 */
	private static function make(file: String, imp: ImportInfo, severity: Severity, message: String, ?decline: String): Violation {
		final guarded: Bool = imp.guarded && severity == Severity.Warning;
		return {
			file: file,
			span: imp.span,
			rule: 'unused-import',
			severity: guarded ? Severity.Info : severity,
			message: guarded ? '$message — $MSG_GUARDED' : message,
			// The cap IS the decline, so the reason belongs where the cap happens — not at the four
			// call sites, which would each have to restate a rule they do not apply.
			declineReason: guarded ? DECLINE_GUARDED : decline
		};
	}

	/**
	 * Append the verdict for a `using` import. It is in use when its bound name is
	 * referenced outside the imports — a static / type reference such as
	 * `MetaInspect.foo()` or `StringTools.fastCodeAt()`, outside a module declaring
	 * what the statement names, where that is its own declaration — OR when one of
	 * its extension methods is invoked as a `.method` call it may bind
	 * (`UsingSites.calledThrough`). When neither holds:
	 *
	 *  - the module's extension methods are KNOWN — a stdlib `using` the std probe
	 *    reads, or a module the REPORT set declares, whose members the index
	 *    carries in full — → a verified `unused using` `Warning`, deletable like
	 *    any other unused import;
	 *  - the module is declared NOWHERE the run can read → it stays an `Info`
	 *    advisory, since an extension call cannot be ruled out.
	 *
	 * The module-set fallback reads the report set UNION the project's `resolutionRoots`, so a
	 * project module outside the report set (a narrow lint of one file) is as known as one
	 * inside it; a library module is not, its extension surface reaching past its own statics
	 * (`@:using`). Without it every project-local `using`
	 * — the whole `using pkg.MetaInspect` family of a macro-heavy tree — was unverifiable.
	 */
	private static function addUsingViolation(
		out: Array<Violation>, file: String, imp: ImportInfo, scans: Array<FileScan>, plugin: GrammarPlugin, evidence: ImportEvidence
	): Void {
		// A bare mention in the module declaring what the statement names is that module's own declaration, never a use.
		final declaring: Array<String> = evidence.resolveIndex.refs.resolveQualifiedRefAll(imp.raw).map(r -> r.file.file);
		if (referenced(scans.filter(s -> !declaring.contains(s.file)), SourceText.lastSegment(imp.raw))) return;
		final methods: Null<Array<String>> = plugin.knownExtensionMethods(imp.raw) ?? evidence.membersByModule[imp.raw];
		if (methods == null) {
			out.push(make(file, imp, Severity.Info, 'using import \'${imp.raw}\': $MSG_USING_UNTRACKED', DECLINE_USING_UNTRACKED));
			return;
		}
		if (scans.exists(scan -> scan.sites.calledThrough(imp.raw, methods))) return;
		out.push(make(file, imp, Severity.Warning, 'unused using \'${imp.raw}\''));
	}

	/**
	 * Whether the VALUE names the plain import `imp` binds settle its verdict: true when one of them is
	 * referenced bare in the file, and true — after recording an `Info` — when the module is known
	 * but a value set of it cannot be listed because a build macro shapes an enum or abstract of it (`ImportBindings.valuesSeen`).
	 * A typedef whose target does not resolve still binds that target's constructors, so an import unlisted only by one is
	 * reported for the risky arm: the safe fix declines it and only the oracle's compile deletes it. An import the index never
	 * saw is left to the scope arm.
	 */
	private static function valuesKeepAlive(
		out: Array<Violation>, file: String, imp: ImportInfo, scans: Array<FileScan>, bindings: ImportBindings,
		membersByPath: Map<String, Array<String>>
	): Bool {
		final binding: Null<ImportBinding> = bindings.ofImport(imp.raw);
		final listed: Null<Array<String>> = binding?.typeValues;
		final typeValues: Null<Array<String>> = listed ?? bindings.valuesSeen(imp.raw);
		final fieldValues: Null<Array<String>> = binding?.fieldValues;
		for (names in [typeValues, fieldValues]) if (names != null && names.exists(name -> referenced(scans, name))) return true;
		if (!membersByPath.exists(imp.raw)) return false;
		if (typeValues != null && fieldValues != null) {
			if (listed != null) return false;
			out.push(make(file, imp, Severity.Warning, 'unused import \'${imp.raw}\' $MSG_ORACLE_ONLY'));
			return true;
		}
		out.push(make(file, imp, Severity.Info, 'import \'${imp.raw}\': $MSG_VALUES_UNLISTED', DECLINE_VALUES_UNLISTED));
		return true;
	}

	/**
	 * Verdict for a wildcard import. A STATIC wildcard `import pkg.Type.*;` whose
	 * `Type` is in the lint set (`membersByPath` has its path) brings that type's
	 * static fields / enum(-abstract) values / enum constructors into unqualified
	 * scope: it is in use when any of those member names is referenced outside the
	 * imports, and a verified-unused `Warning` (deletable) when none is. A package
	 * wildcard `import pkg.*;` or a wildcard on an out-of-set type has an unknown
	 * symbol set, so it stays an unverifiable `Info`.
	 */
	private static function addWildViolation(
		out: Array<Violation>, file: String, imp: ImportInfo, scans: Array<FileScan>, membersByPath: Map<String, Array<String>>
	): Void {
		final members: Null<Array<String>> = membersByPath[stripWildStar(imp.raw)];
		if (members == null) {
			out.push(make(file, imp, Severity.Info, 'wildcard import \'${imp.raw}\': $MSG_WILD_UNTRACKED', DECLINE_WILD_UNTRACKED));
			return;
		}
		if (members.exists(name -> referenced(scans, name))) return;
		out.push(make(file, imp, Severity.Warning, 'unused wildcard import \'${imp.raw}\': no member referenced'));
	}

	/** `pkg.Type.*` -> `pkg.Type` (the path whose members the static wildcard imports); unchanged when it has no trailing `.*`. */
	private static function stripWildStar(raw: String): String {
		return raw.endsWith('.*') ? raw.substr(0, raw.length - 2) : raw;
	}

	/** Member names keyed by importable path (`module` for a main type, `module.Type` for a sub-module type). */
	private static function membersByImportPath(index: SymbolIndex): Map<String, Array<String>> {
		final map: Map<String, Array<String>> = [];
		for (info in index.allFiles()) for (t in info.types) map[ModuleScan.pathOfDecl(info, t)] = [ for (m in t.members) m.name ];
		return map;
	}

}
