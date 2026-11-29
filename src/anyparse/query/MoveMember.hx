package anyparse.query;

import anyparse.check.Check.FixEdit;
import anyparse.query.Constructs;
import anyparse.query.GrammarPlugin.RefShape;
import anyparse.query.GrammarPlugin.TypeRefShape;
import anyparse.query.LexicalRegions.LexRegion;
import anyparse.query.MoveMemberFields.*;
import anyparse.query.MoveMemberReceivers.ReceiverHit;
import anyparse.query.MoveSymbol.CarriedEdits;
import anyparse.query.MoveSymbol.MoveChange;
import anyparse.query.MoveSymbol.MoveResult;
import anyparse.query.RefactorSupport.ModulePath;
import anyparse.query.RefactorSupport.TypeDeclMatch;
import anyparse.query.Refs.RefHit;
import anyparse.query.Refs.RefKind;
import anyparse.query.SymbolIndex.FileInfo;
import anyparse.query.SymbolIndex.ResolvedType;
import anyparse.query.SymbolIndex.TypeDeclInfo;
import anyparse.runtime.Span;
import anyparse.util.Compare;
import haxe.ds.Either;

using anyparse.util.Groups;
using anyparse.util.Arrays;
using anyparse.util.Strings;
using Lambda;

/**
 * One resolved member of a type declaration: the member node, the
 * modifier / meta sibling run that precedes it, and the enclosing decl.
 */
typedef MemberGroup = { var member: QueryNode; var modifiers: Array<QueryNode>; var groupSpan: Span; }

/**
 * One member being moved: its resolved group, member-node span, cut
 * span, and staticness (instance members obey the sibling-fields
 * contract — see the class doc).
 */
typedef MovedMember = {
	var name: String;
	var group: MemberGroup;
	var span: Span;
	var cut: Span;
	var isStatic: Bool;
}

/**
 * One bare (unqualified) reference to a moved member that stays behind in the source
 * file. `offset` is where the reference starts; `interp` is its whole `$name` span when
 * it is a braceless string interpolation, null for an ordinary identifier — the two take
 * different edits (see `qualifyEdit`).
 */
private typedef BareHit = { var m: MovedMember; var offset: Int; var interp: Null<Span>; }

/**
 * One TYPE-QUALIFIED reference to a moved member — the receiver span to overwrite and the
 * destination spelling to put there. A DOTTED receiver is replaced whole by the destination's
 * root-anchored path, which is legal from every file and therefore needs no import; a BARE one
 * keeps its short form and leans on an import, so only that flavour reports `needsImport`.
 */
private typedef QualifiedHit = { var span: Span; var text: String; var needsImport: Bool; }

/**
 * A destination field to mirror under `--scaffold`: its name and the
 * verbatim source of its declared type on the source type.
 */
typedef ScaffoldField = { var name: String; var type: String; }

/**
 * Accumulator for `scanSibling`: satisfied final-field deps, moved
 * members needing `@:access`, and the three violation buckets that are
 * reported TOGETHER so one run surfaces the whole dependency closure.
 */
private typedef SiblingScanState = {
	final fieldDeps: Array<String>;
	final accessMembers: Array<String>;
	final staysBehind: Array<String>;
	final mutableDeps: Array<String>;
	final missingDestFields: Array<String>;
}

/**
 * Everything `move` needs after resolution: endpoints, parsed trees,
 * the resolved moved-member set (source order), and the indexed file
 * infos.
 */
typedef MovePrep = {

	var srcFile: String;

	/**
	 * The source file's module path (`pkg.Mod`) — which DOTTED spellings may legally name
	 * `srcTypeName` from a given caller's package, so a same-named module in another package
	 * is not repointed. Derived exactly as `CrossRenameMember` derives its own.
	 */
	var srcModule: ModulePath;
	var srcTypeName: String;
	var destTypeName: String;

	/**
	 * The destination file's module path — the source of the destination type's ROOT-ANCHORED
	 * spelling. A qualified caller is repointed at that whole path, because the source
	 * receiver's own prefix reaches the destination only when the two types happen to be
	 * sub-modules of one module.
	 */
	var destModule: ModulePath;
	var index: SymbolIndex;
	var sourceOf: Map<String, String>;
	var trees: Map<String, QueryNode>;
	var srcTree: QueryNode;
	var srcSource: String;
	var srcDecl: TypeDeclMatch;
	var moved: Array<MovedMember>;
	var closureAdded: Array<String>;

	/** The instance fields the move set took along because only its members read or write them (`ownedFieldClosure`). */
	var fieldsAdded: Array<String>;
	var destFile: String;
	var destDecl: TypeDeclMatch;
	var destSource: String;
	var srcInfo: FileInfo;
	var destInfo: FileInfo;

	/** The grammar's ref shape — every member scan here is branch-aware and needs it. */
	var shape: RefShape;

}

/** `MoveMember.destinationOf`'s answer: the destination type's file, declaration, text and tree. */
private typedef ResolvedDest = {
	var file: String;
	var decl: TypeDeclMatch;
	var source: String;
	var tree: QueryNode;
}

/**
 * `resolveMove`'s answer: the resolved move, or the refusal.
 */
enum PrepResult {
	POk(prep: MovePrep);
	PErr(message: String);
}

/**
 * Internal result of `resolveViaField`: an existing routing field, a
 * name to scaffold (`--scaffold`), or a refusal.
 */
enum ViaResult {
	VOk(name: String);
	VScaffold(name: String);
	VErr(message: String);
}

/**
 * Internal result of the scope-wide destination-type search: `FErr`
 * aborts the move with a message; `FOk(null)` means "not found" (the
 * caller words that error).
 */
enum FindTypeResult {
	FOk(hit: Null<{ file: String, decl: TypeDeclMatch }>);
	FErr(message: String);
}

/**
 * Scope-correct, format-preserving move of one or more members (method,
 * `var` or `final` field) from one type to another — within one package,
 * or across packages when every moved member is static — the Apply verb
 * of the god-type decomposition loop: `clusters` proposes a cut,
 * `move-member` executes it. Reuses `MoveSymbol`'s result shape and
 * import machinery.
 *
 * ## What is rewritten
 *
 *  - Each member's decl (with its doc comment and modifier / `@:meta`
 *    run) is cut from the source type and appended to the destination
 *    type's body, in source order.
 *  - STATIC members: every qualified access `Src.member` across the
 *    scope becomes `Dest.member` (receiver idents shadowed by a local
 *    value binding are left alone, mirroring `CrossRename`); bare
 *    accesses inside the source file become `Dest.member`.
 *  - INSTANCE members (sibling-fields contract): remaining bare callers
 *    in the source type are rewired through a source-type field of type
 *    `Dest` (`--via`, auto-detected when the type has exactly one);
 *    moved bodies may keep reading FINAL fields that the destination
 *    declares under the same names — the caller must construct the
 *    destination with the same values (advisory). So is every
 *    RECEIVER-qualified caller whose receiver is provably a `Src`
 *    (`g.member()` becomes `g.via.member()`, `MoveMemberReceivers`); an
 *    unprovable receiver refuses the move. The fields only the moved
 *    members read or write move along with them (`MoveMemberFields`).
 *  - References between moved members stay bare — they resolve at the
 *    destination. Bare self-references inside a moved body stay bare.
 *  - Bare accesses INSIDE a moved body to STATIC members staying on the
 *    source type are qualified as `Src.other`. When any such member is
 *    private, the moved decl gains an `@:access(<pkg>.<Src>)` line — on
 *    the destination TYPE, once, when two or more moved members need it —
 *    and the advisory says so. Under `keepBare` the bare callers in the
 *    source of the moved STATIC members stay bare, through one
 *    `import <destModule>.*;` the op proves rebinds nothing else
 *    (`keepBareRefusal`).
 *  - A private (or default-visibility) member that still has callers
 *    after the move is promoted to `public` at the destination, noted
 *    in the advisory. With no remaining callers the visibility is kept.
 *  - The destination file gains the type-position imports the moved
 *    bodies depend on (best-effort, `MoveSymbol.dependencyImportsToCarry`).
 *    Every OTHER import here is owed by exactly one test,
 *    `RefactorSupport.bareNameResolves`: a rewritten caller, the source
 *    file and the destination file each gain an import of the type they
 *    now name bare unless that bare name already resolves. Sharing a
 *    package is not that proof — a SUB-MODULE type is invisible bare
 *    even to a sibling file in its own package.
 *
 * ## Refusals (correctness boundary)
 *
 * A moved body that references `this`, calls an instance member staying on the source type, or reads a MUTABLE instance
 * field some staying member also reaches is refused — the sibling-fields contract covers final fields only. A cross-package
 * destination is refused for an INSTANCE move (the via field's type
 * would have to be imported into the source, which is deferred); an
 * all-static move across packages is wired, dotted callers included —
 * they are repointed at the destination's root-anchored path. A `using`
 * of the source type anywhere in scope is refused (extension-call sites
 * are not findable syntactically), as is a static import
 * (`import pkg.Mod.Src.member`). A destination that already declares a
 * member of the same name is refused.
 *
 * A member that is static WITHOUT carrying `static` — an `enum
 * abstract` value, an abstract's modifier-less `var` — is refused too:
 * there its HOST KIND decides, and no destination preserves what such a
 * member means (`resolveMovedMembers` states the two mechanisms).
 *
 * ## Atomicity and purity
 *
 * Mirrors `MoveSymbol`: the op never touches the filesystem, every
 * rewritten file is re-parsed before any is returned, and a re-parse
 * failure turns the whole move into an `Err` — all files or none.
 */
@:nullSafety(Strict)
final class MoveMember {

	private static final ADVISORY: String = 'import-carrying is best-effort — it shares MoveSymbol\'s carry, so a type '
		+ 'position, an UPPER-initial static receiver (T.go()) and a bare name the source binds through a module-static '
		+ 'wildcard (import pkg.Mod.*) are priced, and every unguarded `using` of the source file '
		+ 'the destination lacks is carried when the moved body may call one of its extensions (one whose extension methods are '
		+ 'known, none of them called, stays behind). A dependency reached through a '
		+ 'VALUE position (Type.createInstance(Dep, [])), a constructor pattern (case Red:) or a LOWERCASE receiver is not, '
		+ 'a carried `using` is declared FIRST in the destination\'s own `using` run so it ranks last, and a destination '
		+ 'whose run offers no seat above it (a `#if`-guarded one below the anchor, or one sharing its line) is refused, '
		+ 'and a missed import is NOT always loud: measured on 4.3.7, a body reaching r.Helper through the source file\'s '
		+ 'import and moved into a destination whose own package declares p.Helper came back bound to p.Helper at rc 0. '
		+ 'References through strings, Reflect, or macro-built identifiers are not rewritten.';
	private static final FINAL_FIELD_KINDS: Array<String> = ['FinalMember', 'FinalField'];

	/**
	 * Move `memberNames` from `srcTypeName` (declared in `srcFile`) to
	 * `destTypeName` (declared anywhere under scope — the same package, or
	 * any package when every moved member is static).
	 * `viaField` names the source-type field of type `destTypeName` that
	 * remaining bare instance callers are rewired through (auto-detected
	 * when the source type has exactly one such field). When `closure` is
	 * set, the move set is first grown to the transitive closure of the
	 * instance methods the seed members call. When `scaffold` is set, a
	 * missing destination final field / constructor and a missing via field
	 * are GENERATED (into an empty destination and the source constructor)
	 * instead of refused.
	 * Returns `Ok` with the per-file rewrites (source, destination and
	 * every rewritten caller file) plus a non-null advisory, or `Err`.
	 */
	public static function move(
		srcFile: String, srcTypeName: String, memberNames: Array<String>, destTypeName: String, viaField: Null<String>, closure: Bool,
		scaffold: Bool, scopeFiles: Array<{ file: String, source: String }>, plugin: GrammarPlugin, typeRefShape: TypeRefShape,
		keepBare: Bool = false
	): MoveResult {
		if (srcTypeName == destTypeName) return Err('source and destination type are the same — nothing to move');
		if (memberNames.length == 0) return Err('no members named — nothing to move');
		final prep: MovePrep = switch resolveMove(srcFile, srcTypeName, memberNames, destTypeName, closure, scopeFiles, plugin) {
			case PErr(message): return Err(message);
			case POk(p): p;
		};
		final captures: Array<String> = BinderScan.casePatternCaptures(prep.srcTree, plugin.refShape());
		final guard: Null<String> = moveGuardError(prep, captures);
		if (guard != null) return Err(guard);
		final editsByFile: Map<String, Array<{ span: Span, text: String }>> = [];
		final movedTextEdits: Array<{ span: Span, text: String }> = [];
		final callerFilesNeedingImport: Array<String> = [];
		final advisoryExtras: Array<String> = carriedAdvisories(prep);
		final outsideCallersOf: Map<String, Int> = [ for (m in prep.moved) m.name => 0 ];
		for (m in prep.moved) if (m.isStatic)
			outsideCallersOf[m.name] = collectQualifiedEdits(prep, m, editsByFile, movedTextEdits, callerFilesNeedingImport);
		final wildcardError: Null<String> = collectWildcardBareEdits(prep, editsByFile, callerFilesNeedingImport, outsideCallersOf, plugin);
		if (wildcardError != null) return Err(wildcardError);
		for (m in prep.moved) collectDocMentionEdits(prep, m.name, plugin, editsByFile, movedTextEdits);

		// Sibling scan first — its missing-dest-final-fields drive both the
		// `new Dest(...)` wiring args and the destination scaffold.
		final sibling: {
			error: Null<String>,
			fieldDeps: Array<String>,
			accessMembers: Array<String>,
			missingDestFields: Array<String>
		} = collectSiblingEdits(prep, captures, scaffold, plugin, movedTextEdits);
		if (sibling.error != null) return Err(sibling.error);
		final scaffoldFields: Array<ScaffoldField> = if (sibling.missingDestFields.length > 0) {
			switch MoveScaffold.resolveScaffoldFields(prep, sibling.missingDestFields, plugin) {
				case { error: e } if (e != null): return Err(e);
				case { fields: f }: f;
			}
		} else {
			[];
		};
		final grantError: Null<String> = applySiblingOutcome(
			prep, sibling.accessMembers, sibling.fieldDeps, movedTextEdits, editsByFile, advisoryExtras, plugin
		);
		if (grantError != null) return Err(grantError);

		final rewireError: Null<String> = collectCallerRewires(
			prep, viaField, scaffold, keepBare, scaffoldFields, plugin, editsByFile, movedTextEdits, outsideCallersOf, advisoryExtras
		);
		if (rewireError != null) return Err(rewireError);
		for (m in prep.moved) {
			final promotionError: Null<String> = promotionEdit(
				prep, m, outsideCallersOf[m.name] ?? 0, movedTextEdits, advisoryExtras, plugin
			);
			if (promotionError != null) return Err(promotionError);
		}

		// Destination scaffold (fields + constructor) — either prepended to
		// the moved-member insert (no dest ctor) or replacing a trivial one.
		final destError: Null<String> = assembleDestination(prep, scaffoldFields, movedTextEdits, editsByFile, advisoryExtras, plugin);
		if (destError != null) return Err(destError);
		final carryError: Null<String> = pushImportEdits(prep, typeRefShape, callerFilesNeedingImport, plugin, editsByFile);
		if (carryError != null) return Err(carryError);
		pushEndpointImports(prep, editsByFile, movedTextEdits, plugin);
		return applyAndValidate(editsByFile, prep.sourceOf, plugin, memberNames.join(', '), advisoryExtras);
	}

	private static inline function insideAnyCut(prep: MovePrep, offset: Int): Bool {
		return prep.moved.exists(m -> offset >= m.cut.from && offset < m.cut.to);
	}

	private static inline function quoted(names: Array<String>): String {
		return names.map(n -> '"$n"').join(', ');
	}

	private static inline function constructorGroupOf(
		decl: TypeDeclMatch, source: String, shape: RefShape, lexicalRegions: (String) -> Array<LexRegion>
	): Null<MemberGroup> {
		return memberGroupOf(decl, 'new', source, shape, lexicalRegions);
	}

	/**
	 * The edit qualifying one bare reference with `qualifier` (`Dest.` for a static, `via.`
	 * for an instance member).
	 *
	 * An ordinary read takes a zero-width PREFIX insertion. A braceless `$name`
	 * interpolation read cannot: `$` binds to a bare identifier, so a prefix there emits the
	 * literal text `Dest.` followed by an interpolation of a name the source type no longer
	 * declares. Its whole `$name` span is replaced with the BRACED form, which is an ordinary
	 * expression position — sound here because the substituted text is always a dotted
	 * identifier chain, never an arbitrary expression.
	 */
	private static inline function qualifyEdit(
		hit: BareHit, owner: Null<Built>, build: Null<Constructs>
	): Null<{ span: Span, text: String }> {
		return nameQualifyEdit(hit.offset, hit.interp, hit.m.name, owner, build);
	}

	/** The advisories a move owes before any rewrite: the members the closure pulled in and the fields that moved along. */
	private static function carriedAdvisories(prep: MovePrep): Array<String> {
		final advisories: Array<String> = [];
		if (prep.closureAdded.length > 0)
			advisories.push('--closure pulled in ${prep.closureAdded.length} instance member(s): ${quoted(prep.closureAdded)}');
		if (prep.fieldsAdded.length > 0)
			advisories.push('moved along field(s) ${quoted(prep.fieldsAdded)}, which only the moved members read or write');
		return advisories;
	}

	/**
	 * All direct members of a type decl with their modifier / meta runs.
	 */
	private static function membersOf(
		decl: TypeDeclMatch, source: String, shape: RefShape, lexicalRegions: (String) -> Array<LexRegion>
	): Array<MemberGroup> {
		final out: Array<MemberGroup> = [];
		// Branch-aware: a member a `#if` region declares is not a direct child of the type, and the scan
		// that missed it made every consumer here — the move set, the sibling-field scan, the closure
		// walk, the scaffold — behave as though it did not exist.
		MemberBranchScan.eachTypeMember(
			decl, shape, source, n -> MemberKinds.isFieldMemberKind(n.kind) || MemberKinds.FN_DECL_KINDS.contains(n.kind),
			(node: QueryNode, run: Array<QueryNode>) -> {
				final span: Null<Span> = node.span;
				if (span == null) return;
				final groupSpan: Span = MemberBranchScan.groupSpanOf(run, span);
				final modifiers: Array<QueryNode> = run.filter(m -> {
					final s: Null<Span> = m.span;
					return s != null && s.from >= groupSpan.from && s.to <= span.from;
				});
				out.push({ member: node, modifiers: modifiers, groupSpan: groupSpan });
			},
			lexicalRegions.bind(source)
		);
		return out;
	}

	/**
	 * The member group named `memberName` on `decl`, or null.
	 */
	private static function memberGroupOf(
		decl: TypeDeclMatch, memberName: String, source: String, shape: RefShape, lexicalRegions: (String) -> Array<LexRegion>
	): Null<MemberGroup> {
		return membersOf(decl, source, shape, lexicalRegions).find(g -> g.member.name == memberName);
	}

	/**
	 * The receiver EDIT for every `Src.member` field access in one file — the span to overwrite and
	 * the destination spelling that belongs in it. Two receiver shapes, the same two `CrossRename` /
	 * `CrossRenameMember` own, through the SHARED predicate rather than a third copy of it:
	 *
	 *  - A bare `IdentExpr Src`, unless the resolver bound it to a value (a local named like the
	 *    type shadows the namespace). It becomes the bare `Dest` name and reports `needsImport` —
	 *    only an import makes that short spelling resolve.
	 *  - A DOTTED chain, matched WHOLE against the paths that legally name this module from
	 *    `tree`'s package (`RefactorSupport.qualifiedPaths`). Matching its LAST SEGMENT instead
	 *    accepted a foreign same-named module: `move-member tag --to Dest` on `pkg.Boxes` rewrote
	 *    `other.Boxes.tag()` into `other.Dest.tag()`, and the op WRITES — `Type not found :
	 *    other.Dest` where the program printed 12 before, reported as `wrote 3 file(s)`.
	 *
	 * The DOTTED arm replaces the WHOLE path, never just its last segment. Repointing that segment
	 * alone assumes the destination is reachable under the RECEIVER's prefix, which holds only when
	 * source and destination are sub-modules of one module; otherwise it invents a type. On the
	 * sub-module source `pkg.Mod.Helper`, moving to a `Dest` that is its own `pkg.Dest` produced
	 * `pkg.Mod.Dest.tag()` — `Class<pkg.Mod> has no field Dest` where the program printed 5 before,
	 * again reported as a successful write. The replacement is `RefactorSupport.rootQualifiedPath`,
	 * legal from every file, so a dotted caller owes no import.
	 */
	private static function qualifiedReceiverEdits(
		source: String, tree: QueryNode, prep: MovePrep, memberName: String
	): Array<QualifiedHit> {
		final valueResolved: Array<Int> = RefactorSupport.valueBoundOffsets(prep.srcTypeName, tree, prep.shape);
		final qualified: Array<String> = RefactorSupport.qualifiedPaths(prep.srcTypeName, prep.srcModule, ModuleScan.packageOf(tree));
		final destPath: String = RefactorSupport.rootQualifiedPath(prep.destTypeName, prep.destModule);
		final out: Array<QualifiedHit> = [];
		function walk(node: QueryNode): Void {
			final children: Array<QueryNode> = node.children;
			if (node.kind == MemberKinds.FIELD_ACCESS_KIND && node.name == memberName && children.length > 0) {
				final recv: QueryNode = children[0];
				final recvSpan: Null<Span> = recv.span;
				if (recvSpan != null && RefactorSupport.receiverIsTypeNamespace(recv, prep.srcTypeName, qualified, valueResolved)) {
					final dotted: Bool = recv.kind == MemberKinds.FIELD_ACCESS_KIND;
					final path: String = dotted ? RefactorSupport.flattenPath(recv) : prep.srcTypeName;
					final offset: Int = dotted
						? RefactorSupport.pathOffset(source, recvSpan, path)
						: SourceText.identTokenOffset(source, recvSpan, prep.srcTypeName);
					if (offset >= 0 && !out.exists(h -> h.span.from == offset))
						out.push({
							span: new Span(offset, offset + path.length),
							text: dotted ? destPath : prep.destTypeName,
							needsImport: !dotted
						});
				}
			}
			for (c in children) walk(c);
		}
		walk(tree);
		return out;
	}

	/**
	 * Search every scope file for the unique decl of `typeName`.
	 */
	private static function findTypeAcrossScope(
		scopeFiles: Array<{ file: String, source: String }>, trees: Map<String, QueryNode>, typeName: String
	): FindTypeResult {
		var found: Null<{ file: String, decl: TypeDeclMatch }> = null;
		for (entry in scopeFiles) {
			final tree: Null<QueryNode> = trees[entry.file];
			if (tree == null) continue;
			final matches: Array<TypeDeclMatch> = RefactorSupport.typeDeclsNamed(tree, typeName);
			if (matches.length > 1) return FErr('type "$typeName" is declared ${matches.length} times in ${entry.file}');
			if (matches.length != 1) continue;
			if (found != null) return FErr('type "$typeName" is declared in both ${found.file} and ${entry.file} — ambiguous');
			found = { file: entry.file, decl: matches[0] };
		}
		return FOk(found);
	}

	/** The destination of a move: the one declaration of `destTypeName` under scope, with its file's text and tree. */
	private static function destinationOf(
		scopeFiles: Array<{ file: String, source: String }>, trees: Map<String, QueryNode>, sourceOf: Map<String, String>,
		destTypeName: String
	): Either<String, ResolvedDest> {
		final destHit: Null<{ file: String, decl: TypeDeclMatch }> = switch findTypeAcrossScope(scopeFiles, trees, destTypeName) {
			case FErr(message): return Left(message);
			case FOk(hit): hit;
		};
		if (destHit == null) return Left('no type "$destTypeName" declared under scope');
		final destSource: Null<String> = sourceOf[destHit.file];
		if (destSource == null) return Left('destination file ${destHit.file} is not in the scope file set');
		final destTree: Null<QueryNode> = trees[destHit.file];
		if (destTree == null) return Left('destination file ${destHit.file} is not indexed');
		// Re-bound: Strict does not carry a narrowed local into an anonymous struct literal.
		final source: String = destSource;
		final tree: QueryNode = destTree;
		return Right({
			file: destHit.file,
			decl: destHit.decl,
			source: source,
			tree: tree
		});
	}

	/**
	 * Resolve endpoints and run every guard: source type + member (must be
	 * static), unique same-package destination without a name collision,
	 * parseable scope, no `using` / static import of the source type.
	 *
	 * `helper` is `move-to-helper`'s resolution (`MoveToHelper`): the destination holds STATIC members only, so no instance
	 * field travels with the moved methods (they read the source through their new first parameter) and an instance move may
	 * cross packages (nothing routes through a via field).
	 */
	private static function resolveMove(
		srcFile: String, srcTypeName: String, memberNames: Array<String>, destTypeName: String, closure: Bool,
		scopeFiles: Array<{ file: String, source: String }>, plugin: GrammarPlugin, helper: Bool = false
	): PrepResult {
		final index: SymbolIndex = IndexScope.over(scopeFiles, plugin);
		// Whole-scope on purpose, and NOT the per-name question the check layer asks. What makes it
		// right here is the loop below: it re-parses EVERY scope file and returns `PErr` on the same
		// thrown exception the index skipped on, so a skipped file refuses a few lines later whether
		// or not this gate exists. This one only gets there first and names them all at once — so it
		// is the OPTIONAL of the two move gates (`MoveSymbol`'s has no such backstop). The narrowing
		// question does not arise: the op REWRITES call sites, so an unreadable importer is a file it
		// cannot edit rather than one it cannot prove things about.
		final skipped: Null<String> = ScopeFiles.unparsedRefusal('move', index.skippedFiles());
		if (skipped != null) return PErr(skipped);
		final sourceOf: Map<String, String> = [ for (entry in scopeFiles) entry.file => entry.source ];
		final srcSource: Null<String> = sourceOf[srcFile];
		if (srcSource == null) return PErr('source file $srcFile is not in the scope file set');
		final trees: Map<String, QueryNode> = [];
		for (entry in scopeFiles) trees[entry.file] = switch ParseGate.parse(plugin, entry.source, entry.file) {
			case Unparsed(message): return PErr(message);
			case Parsed(tree): tree;
		};
		final srcTree: Null<QueryNode> = trees[srcFile];
		if (srcTree == null) return PErr('source file $srcFile is not indexed');
		final srcDecl: Null<TypeDeclMatch> = RefactorSupport.uniqueTypeDeclNamed(srcTree, srcTypeName);
		if (srcDecl == null) return PErr('no unique type "$srcTypeName" in $srcFile');
		final destHit: ResolvedDest = switch destinationOf(scopeFiles, trees, sourceOf, destTypeName) {
			case Left(message): return PErr(message);
			case Right(dest): dest;
		};
		final destSource: String = destHit.source;
		final destTree: QueryNode = destHit.tree;
		final called: Array<String> = closure ? expandInstanceCallClosure(srcDecl, srcTree, srcSource, memberNames, plugin) : memberNames;
		final fieldsAdded: Array<String> = helper
			? []
			: ownedFieldClosure(srcDecl, srcTree, srcSource, called, destHit.decl, destSource, trees, plugin);
		final effectiveNames: Array<String> = called.concat(fieldsAdded);
		final closureAdded: Array<String> = [ for (name in called) if (!memberNames.contains(name)) name ];
		final moved: Array<MovedMember> = [];
		final memberError: Null<String> = resolveMovedMembers(
			srcDecl, destHit.decl, srcSource, srcTypeName, destTypeName, effectiveNames, moved, destSource, plugin.refShape(),
			plugin.lexicalRegions
		);
		if (memberError != null) return PErr(memberError);
		final srcInfo: Null<FileInfo> = index.fileInfo(srcFile);
		final destInfo: Null<FileInfo> = index.fileInfo(destHit.file);
		if (srcInfo == null || destInfo == null) return PErr('scope files are not indexed');
		final pkgErr: Null<String> = helper ? null : crossPackageStaticGuard(srcInfo, destInfo, moved);
		if (pkgErr != null) return PErr(pkgErr);
		final guard: Null<String> = scopeGuardError(scopeFiles, index, srcTypeName, memberNames, destTypeName);
		if (guard != null) return PErr(guard);
		// Re-bind the null-checked locals: Strict does not propagate
		// narrowing into anonymous struct fields.
		final srcSourceNN: String = srcSource;
		final srcTreeNN: QueryNode = srcTree;
		final srcDeclNN: TypeDeclMatch = srcDecl;
		final srcInfoNN: FileInfo = srcInfo;
		final destInfoNN: FileInfo = destInfo;
		return POk({
			srcFile: srcFile,
			srcModule: ModuleScan.moduleOf(srcTreeNN, srcFile),
			srcTypeName: srcTypeName,
			destTypeName: destTypeName,
			destModule: ModuleScan.moduleOf(destTree, destHit.file),
			index: index,
			sourceOf: sourceOf,
			trees: trees,
			srcTree: srcTreeNN,
			srcSource: srcSourceNN,
			srcDecl: srcDeclNN,
			moved: moved,
			closureAdded: closureAdded,
			fieldsAdded: fieldsAdded,
			destFile: destHit.file,
			destDecl: destHit.decl,
			destSource: destSource,
			srcInfo: srcInfoNN,
			destInfo: destInfoNN,
			shape: plugin.refShape()
		});
	}

	/**
	 * The scope-wide refusals: a `using` of the source type (extension-call
	 * sites are not findable) or a static import of the member.
	 */
	private static function scopeGuardError(
		scopeFiles: Array<{ file: String, source: String }>, index: SymbolIndex, srcTypeName: String, memberNames: Array<String>,
		destTypeName: String
	): Null<String> {
		for (entry in scopeFiles) {
			final info: Null<FileInfo> = index.fileInfo(entry.file);
			if (info == null) continue;
			for (path in TypeRefIndex.usings(info)) {
				if (SourceText.lastSegment(path) == srcTypeName)
					return '${entry.file} has "using $path" — extension-call sites are not findable, refusing';
				if (SourceText.lastSegment(path) == destTypeName)
					return '${entry.file} has "using $path" — moving a member into a type under `using` could '
						+ 'hijack extension calls, refusing';
			}
			final imported: Null<String> = TypeRefIndex.memberImportOf(info, srcTypeName, memberNames);
			if (imported != null) return '${entry.file} has a static import "$imported" — refusing';
		}
		return null;
	}

	/**
	 * Qualified `Src.member` receivers across the scope: outside the cut they are rewritten in
	 * place (counted as remaining callers, and — for the BARE spelling only — the caller file is
	 * remembered for the import pass); inside the cut they are rewritten within the moved text.
	 *
	 * Only a bare spelling is remembered: a dotted one is repointed at the destination's
	 * root-anchored path, which carries itself. Whether the remembered file actually owes an
	 * import is `RefactorSupport.bareNameResolves`' call, in `pushImportEdits`.
	 */
	private static function collectQualifiedEdits(
		prep: MovePrep, m: MovedMember, editsByFile: Map<String, Array<{ span: Span, text: String }>>,
		movedTextEdits: Array<{ span: Span, text: String }>, callerFilesNeedingImport: Array<String>
	): Int {
		var outsideCallers: Int = 0;
		for (file => tree in prep.trees) {
			final source: Null<String> = prep.sourceOf[file];
			if (source == null) continue;
			for (hit in qualifiedReceiverEdits(source, tree, prep, m.name)) {
				final at: Span = hit.span;
				final inCut: Bool = file == prep.srcFile && insideAnyCut(prep, at.from);
				final inDest: Bool = file == prep.destFile && at.from >= prep.destDecl.fullSpan.from && at.to <= prep.destDecl.fullSpan.to;
				final edit: { span: Span, text: String } = (inCut || inDest) && landsBare(prep, source, tree, at, m.name)
					? { span: new Span(at.from, at.to + 1), text: '' }
					: { span: at, text: hit.text };
				if (inCut) {
					movedTextEdits.push(edit);
				} else {
					ScopeFiles.editsFor(editsByFile, file).push(edit);
					// A caller inside the destination file needs no promotion —
					// after the move it is a same-type qualified access.
					if (file != prep.destFile) outsideCallers++;
					if (hit.needsImport && file != prep.destFile && file != prep.srcFile && !callerFilesNeedingImport.contains(file))
						callerFilesNeedingImport.push(file);
				}
			}
		}
		return outsideCallers;
	}

	/**
	 * The prose counterpart of `collectQualifiedEdits`: a backticked `Src.member` in a comment of a file
	 * that reads `Src` as the source type (`TypingService.bareBinding`) is repointed at the destination,
	 * so a doc comment never names a member where it no longer lives. A mention inside a cut travels
	 * with the moved text. No import follows: a comment binds nothing.
	 */
	private static function collectDocMentionEdits(
		prep: MovePrep, memberName: String, plugin: GrammarPlugin, editsByFile: Map<String, Array<{ span: Span, text: String }>>,
		movedTextEdits: Array<{ span: Span, text: String }>
	): Void {
		final canonical: String = RefactorSupport.rootQualifiedPath(prep.srcTypeName, prep.srcModule);
		for (file => source in prep.sourceOf) if (source.indexOf('`${prep.srcTypeName}.$memberName') >= 0) {
			final info: Null<FileInfo> = prep.index.fileInfo(file);
			if (info == null || prep.index.typing.bareBinding(info, prep.srcTypeName, canonical) != Same) continue;
			final comments: Array<Span> = SourceComments.collectCommentRegions(plugin.lexicalRegions(source));
			for (at in DocMemberRefs.typeSpans(source, comments, prep.srcTypeName, memberName)) {
				final edit: { span: Span, text: String } = { span: at, text: prep.destTypeName };
				if (file == prep.srcFile && insideAnyCut(prep, at.from))
					movedTextEdits.push(edit);
				else
					ScopeFiles.editsFor(editsByFile, file).push(edit);
			}
		}
	}

	/**
	 * Whether a qualified reference to the moved static `name` that lands INSIDE the destination type
	 * drops its qualifier: there the member is the type's own, and `B.util()` inside `B` is noise. Kept when
	 * the receiver is not followed by the `.` it ends with, when it sits in a reification — which binds
	 * where the macro is CALLED, not where it is written — and whenever a binder anywhere in the
	 * destination type or in a moved member spells `name`, since bare the name would read that binder.
	 */
	private static function landsBare(prep: MovePrep, source: String, tree: QueryNode, receiver: Span, name: String): Bool {
		if (receiver.to >= source.length || source.fastCodeAt(receiver.to) != '.'.code) return false;
		if (insideReification(tree, receiver.from, prep.shape.opaqueKinds ?? [])) return false;
		final roots: Array<QueryNode> = [prep.destDecl.declNode].concat(prep.moved.map(m -> m.group.member));
		for (root in roots) {
			if (BinderScan.boundNames(root, prep.shape).contains(name)) return false;
			final invisible: Null<Array<String>> = BinderScan.resolverInvisibleBinderNames(root, prep.shape);
			if (invisible == null || invisible.contains(name)) return false;
		}
		return true;
	}

	/** Whether `offset` lies inside a reification (`RefShape.opaqueKinds`) anywhere in `tree`. */
	private static function insideReification(tree: QueryNode, offset: Int, opaqueKinds: Array<String>): Bool {
		final span: Null<Span> = tree.span;
		if (span != null && (offset < span.from || offset >= span.to)) return false;
		return (span != null && opaqueKinds.contains(tree.kind)) || tree.children.exists(c -> insideReification(c, offset, opaqueKinds));
	}

	/**
	 * Bare accesses to the member in the source file, scope-resolved to
	 * THIS binding: qualified to the destination. Bare self-references
	 * inside the cut move along and stay bare.
	 */
	private static function collectBareCallerHits(prep: MovePrep, plugin: GrammarPlugin): Array<BareHit> {
		final hitsByName: Map<String, Array<RefHit>> = Refs.findMulti(prep.moved.map(m -> m.name), prep.srcTree, plugin.refShape());
		return [
			for (m in prep.moved) for (hit in hitsByName[m.name] ?? []) if (hit.kind != RefKind.Decl) {
				final binding: Null<Span> = hit.bindingSpan;
				if (binding != null && binding.from == m.span.from && !insideAnyCut(prep, hit.span.from))
					{ m: m, offset: hit.span.from, interp: hit.interpolated ? hit.span : null };
			}
		];
	}

	/**
	 * Repoints every caller that reached a moved STATIC member as a BARE name through the source module's
	 * own `import <srcModule>.*;` — the mirror, on the REPOINT side, of the carry `DependencyCarry`
	 * performs.
	 *
	 * `qualifiedReceiverEdits` sees a receiver, `collectBareCallerHits` sees a binding inside the
	 * source file; a bare name in ANOTHER file has neither, so the whole class was invisible and the
	 * op reported success over a tree that no longer compiles (`Unknown identifier : helper`). Not an
	 * edge: module-static wildcard statements reach members bare all over this project's own `src/`.
	 *
	 * Qualified at the destination rather than repaired by carrying `import <destModule>.*;` into the
	 * caller. A carried wildcard would bring EVERY static of the destination into a file the move was
	 * never asked about, and Haxe decides two wildcards binding one name by statement order
	 * alone — so the repair would rebind names the move never touched. Qualifying edits exactly
	 * the occurrences that broke, and reuses the import debt (`callerFilesNeedingImport`) and the
	 * visibility promotion (`outsideCallersOf`) the receiver-qualified path already owes.
	 *
	 * The DESTINATION file is asked too, but only outside the destination type: a bare occurrence
	 * INSIDE it resolves to the type's own member once the move lands (a type's own member wins
	 * over any imported static), while a sibling type in the same module never saw it that way
	 * and still needs the qualifier.
	 */
	private static function collectWildcardBareEdits(
		prep: MovePrep, editsByFile: Map<String, Array<{ span: Span, text: String }>>, callerFilesNeedingImport: Array<String>,
		outsideCallersOf: Map<String, Int>, plugin: GrammarPlugin
	): Null<String> {
		final statics: Array<String> = [ for (m in prep.moved) if (m.isStatic) m.name ];
		if (statics.length == 0) return null;
		final files: Array<FileInfo> = prep.index.allFiles();
		final build: Null<Constructs> = plugin.constructs();
		final owner: Null<Built> = build?.typeRef(prep.destTypeName);
		for (file => tree in prep.trees) if (file != prep.srcFile) {
			final info: Null<FileInfo> = prep.index.fileInfo(file);
			if (info == null) continue;
			final isDest: Bool = file == prep.destFile;
			for (ref in DependencyCarry.wildcardBareReferences(info, tree, statics, prep.srcModule.path, files, prep.shape)) {
				if (isDest && ref.span.from >= prep.destDecl.fullSpan.from && ref.span.to <= prep.destDecl.fullSpan.to) continue;
				final m: Null<MovedMember> = prep.moved.find(mm -> mm.name == ref.name);
				if (m == null) continue;
				// Re-bound: Strict does not carry a narrowed local into an anonymous struct literal.
				final mNN: MovedMember = m;
				final hit: BareHit = { m: mNN, offset: ref.span.from, interp: ref.interpolated ? ref.span : null };
				final edit: Null<{ span: Span, text: String }> = qualifyEdit(hit, owner, build);
				if (edit == null) return 'the grammar builds no reference to "${ref.name}" through "${prep.destTypeName}"';
				ScopeFiles.editsFor(editsByFile, file).push(edit);
				// A caller inside the destination FILE is repointed but owes nothing else: no import (it
				// is the same file) and no promotion (the member is landing there).
				if (isDest) continue;
				outsideCallersOf[ref.name] = (outsideCallersOf[ref.name] ?? 0) + 1;
				callerFilesNeedingImport.pushUnique(file);
			}
		}
		return null;
	}

	/**
	 * `qualifyEdit` for any bare reference of `name` at `offset` — `interp` its whole `$name` span when it is a braceless
	 * interpolation, null otherwise — qualified with `owner` by the grammar's `build`; null when the grammar builds neither.
	 * `move-to-helper` qualifies a member that is not moving (`<param>.x`, `Src.x`) with it.
	 */
	private static function nameQualifyEdit(
		offset: Int, interp: Null<Span>, name: String, owner: Null<Built>, build: Null<Constructs>
	): Null<{ span: Span, text: String }> {
		if (build == null || owner == null) return null;
		if (interp == null) return build.qualifying(owner, name, offset);
		final reference: Null<Built> = build.qualified(owner, name);
		final spliced: Null<Built> = reference == null ? null : build.interpolated(reference);
		return spliced == null ? null : { span: interp, text: spliced.text };
	}

	/**
	 * Classifies references from the moved bodies to siblings staying on the
	 * source type (via `scanSibling`): static siblings are qualified `Src.x`
	 * in place; instance-method or mutable-field or missing-final-field
	 * dependencies are collected into `error` (all reported together);
	 * final-field reads the destination mirrors go to `fieldDeps`; moved
	 * members touching a private static sibling go to `accessMembers` (the
	 * caller then adds `@:access`). Refuses up front when a case pattern
	 * captures a sibling name (the resolver cannot tell capture from member).
	 */
	private static function collectSiblingEdits(
		prep: MovePrep, captures: Array<String>, scaffold: Bool, plugin: GrammarPlugin, movedTextEdits: Array<{ span: Span, text: String }>
	): {
		error: Null<String>,
		fieldDeps: Array<String>,
		accessMembers: Array<String>,
		missingDestFields: Array<String>
	} {
		final movedNames: Array<String> = prep.moved.map(m -> m.name);
		final slices: String = prep.moved.map(m -> prep.srcSource.substring(m.cut.from, m.cut.to)).join('\n');
		final candidates: Array<MemberGroup> = [
			for (sibling in membersOf(prep.srcDecl, prep.srcSource, prep.shape, plugin.lexicalRegions)) {
				final siblingName: Null<String> = sibling.member.name;
				if (
					siblingName != null && sibling.member.span != null
					&& !movedNames.contains(siblingName)
					&& slices.indexOf(siblingName) != -1
				)
					sibling;
			}
		];
		if (candidates.length == 0) return {
			error: null,
			fieldDeps: [],
			accessMembers: [],
			missingDestFields: []
		};
		// Conservative: a captured sibling name refuses even before hit
		// filtering — Refs cannot tell the capture from the member.
		for (sibling in candidates) {
			final siblingName: String = sibling.member.name ?? '';
			if (captures.contains(siblingName)) return {
				error: 'a switch case pattern in ${prep.srcFile} binds "$siblingName" — cannot safely qualify the '
					+ 'moved body\'s reference to it; rename the capture first',
				fieldDeps: [],
				accessMembers: [],
				missingDestFields: []
			};
		}
		final hitsByName: Map<String, Array<RefHit>> = Refs.findMulti(
			candidates.map(s -> s.member.name ?? ''), prep.srcTree, plugin.refShape()
		);
		final state: SiblingScanState = {
			fieldDeps: [],
			accessMembers: [],
			staysBehind: [],
			mutableDeps: [],
			missingDestFields: []
		};
		for (sibling in candidates) {
			final unbuilt: Null<String> = scanSibling(
				prep, sibling, hitsByName[sibling.member.name ?? ''] ?? [], movedTextEdits, state, plugin
			);
			if (unbuilt != null) return {
				error: unbuilt,
				fieldDeps: [],
				accessMembers: [],
				missingDestFields: []
			};
		}
		final problems: Array<String> = siblingProblems(prep, state, scaffold, plugin);
		return problems.length > 0 ? {
			error: problems.join('; '),
			fieldDeps: [],
			accessMembers: [],
			missingDestFields: []
		} : {
			error: null,
			fieldDeps: state.fieldDeps,
			accessMembers: state.accessMembers,
			missingDestFields: state.missingDestFields
		};
	}

	/**
	 * A non-public member with remaining callers must be public at the
	 * destination: flip an explicit `private`, or prepend `public` to a
	 * default-visibility decl.
	 */
	private static function promotionEdit(
		prep: MovePrep, m: MovedMember, outsideCallers: Int, movedTextEdits: Array<{ span: Span, text: String }>,
		advisoryExtras: Array<String>, plugin: GrammarPlugin
	): Null<String> {
		if (m.group.modifiers.exists(mod -> mod.kind == 'Public') || outsideCallers == 0) return null;
		final edit: Null<FixEdit> = plugin.constructs()?.withModifier({ modifiers: m.group.modifiers, start: m.span.from }, Public);
		if (edit == null) return 'the grammar builds no public modifier for "${m.name}", which has callers outside "${prep.destTypeName}"';
		movedTextEdits.push(edit);
		advisoryExtras.push(
			'visibility of "${m.name}" promoted to public ($outsideCallers caller site(s) remain outside "${prep.destTypeName}")'
		);
		return null;
	}

	/**
	 * An `@:access(<pkg>.<Src>)` line above the moved decl (after its doc
	 * comment) — the moved body references private members of the source.
	 */
	private static function accessEdit(
		prep: MovePrep, m: MovedMember, grant: Built, movedTextEdits: Array<{ span: Span, text: String }>, advisoryExtras: Array<String>
	): Void {
		final lineStart: Int = prep.srcSource.lineStart(m.group.groupSpan.from);
		final indent: String = prep.srcSource.substring(lineStart, m.group.groupSpan.from);
		// A decl sharing its line with other code (one-line class) gets the
		// meta inline — the "indent" would otherwise capture that code.
		if (isAllWhitespace(indent))
			movedTextEdits.push({ span: new Span(lineStart, lineStart), text: '$indent${grant.text}\n' });
		else
			movedTextEdits.push({ span: new Span(m.group.groupSpan.from, m.group.groupSpan.from), text: '${grant.text} ' });
		advisoryExtras.push('moved body of "${m.name}" references private member(s) of "${prep.srcTypeName}" — added ${grant.text}');
	}

	/**
	 * ONE `@:access(<pkg>.<Src>)` on the destination TYPE for the `granted` moved members, which all reference private
	 * members of the source: the grant covers every member the type holds, so a copy on each was the same line repeated.
	 * Placed as `add-meta` places an entry (`AddMeta.entryEdit`): below the type's doc, above its modifiers.
	 */
	private static function typeAccessEdit(
		prep: MovePrep, granted: Array<MovedMember>, grant: Built, editsByFile: Map<String, Array<{ span: Span, text: String }>>,
		advisoryExtras: Array<String>
	): Void {
		final destTree: Null<QueryNode> = prep.trees[prep.destFile];
		if (destTree == null) return;
		final edit: Null<{ span: Span, text: String }> = AddMeta.entryEdit(prep.destSource, destTree, prep.destDecl.declNode, grant.text);
		if (edit == null) return;
		ScopeFiles.editsFor(editsByFile, prep.destFile).push(edit);
		advisoryExtras.push(
			'moved bodies of ${quoted(granted.map(m -> m.name))} reference private member(s) of "${prep.srcTypeName}" — added '
			+ '${grant.text} to "${prep.destTypeName}"'
		);
	}

	/**
	 * The `<pkg>.<Src>` path a moved body's `@:access` grant names, or null when the destination TYPE already carries it.
	 * A grant the type carries covers every member it will hold, the moved ones included, so another copy is dead text —
	 * and a destination whose own grant is the reason the move was legal in the first place is exactly where such a copy
	 * lands. Only the fully-qualified spelling counts as a match: a short `@:access(Src)` resolves through the destination's
	 * own imports, and reading one as this path would DROP a grant the moved body needs.
	 */
	private static function missingAccessGrant(prep: MovePrep): Null<String> {
		final accessPath: String = prep.srcInfo.pkg == '' ? prep.srcTypeName : '${prep.srcInfo.pkg}.${prep.srcTypeName}';
		return RefactorSupport.accessGrantsOn(prep.trees[prep.destFile], prep.destDecl.declNode, '@:access').contains(accessPath)
			? null : accessPath;
	}

	/**
	 * Imports: carry the moved body's dependencies to the destination file —
	 * type positions, upper-initial member-access receivers, and the source
	 * file's unguarded `using` statements, all through `MoveSymbol`'s own
	 * carry; give a rewritten caller file in another package an import of
	 * the destination type.
	 *
	 * `extraDecls` are further declarations of the source file landing in the destination with the members (the private
	 * types `move-to-helper` carries), whose dependencies are carried the same way; `travelling` names the types making that
	 * trip, which the destination then declares itself and so are no dependency to import.
	 */
	private static function pushImportEdits(
		prep: MovePrep, typeRefShape: TypeRefShape, callerFilesNeedingImport: Array<String>, plugin: GrammarPlugin,
		editsByFile: Map<String, Array<{ span: Span, text: String }>>, ?extraDecls: Array<{ span: Span, name: String }>,
		?travelling: Array<String>
	): Null<String> {
		// Ready TEXT, not `ImportInfo`: this used to spell the statement itself, and `raw` is the
		// ALIAS for an alias one — the moment an alias dependency became carriable it would have
		// emitted `import D;` here while `MoveSymbol` emitted the same wrong line separately.
		final carried: Array<String> = [];
		final decls: Array<{ span: Span, name: String }> = prep.moved.map(m -> { span: m.group.groupSpan, name: prep.srcTypeName })
			.concat(extraDecls ?? []);
		for (d in decls) switch DependencyCarry.dependencyImportLinesToCarry(
			prep.srcSource, d.span, prep.srcInfo, prep.destInfo, prep.destSource, prep.index, plugin, typeRefShape, d.name,
			prep.destTypeName, travelling
		) {
			case CarryErr(message):
				return message;
			case CarryOk(lines):
				carried.pushAllUnique(lines);
		}
		// Each member's list holds the source's `using` lines in declaration order, the union across members need not
		// (`[using A]` then `[using B, using A]` reads B after A) — and their order decides which extension wins a name.
		final usings: Array<String> = MoveSymbol.carriedUsingLines(carried);
		usings.sort((a, b) -> Compare.compareInt(prep.srcSource.indexOf(a), prep.srcSource.indexOf(b)));
		final ordered: Array<String> = MoveSymbol.carriedImportLines(carried).concat(usings);
		// One seat decides where a carried `using` goes — see `MoveSymbol.carriedDestEdits`. A
		// destination whose own `using` run cannot be ranked above is a REFUSAL here too, for the same
		// reason: the only remaining order gives the destination's own calls the carried module.
		final destEdits: CarriedEdits = MoveSymbol.carriedDestEdits(prep.destSource, prep.destInfo, ordered, plugin);
		if (destEdits.unseated.length > 0) return MoveSymbol.unseatedUsingRefusal(prep.destFile, destEdits.unseated);
		// Captured into locals: a narrowed FIELD does not stay narrowed across the call that reads it.
		final usingEdit: Null<{ span: Span, text: String }> = destEdits.usingEdit;
		if (usingEdit != null) ScopeFiles.editsFor(editsByFile, prep.destFile).push(usingEdit);
		// A carried `#if` region merged into one the destination already has — see
		// `MoveSymbol.carriedDestEdits`; a region with no such seat is part of `importEdit` instead.
		for (edit in destEdits.guardedEdits) ScopeFiles.editsFor(editsByFile, prep.destFile).push(edit);
		final carriedEdit: Null<{ span: Span, text: String }> = destEdits.importEdit;
		if (carriedEdit != null) ScopeFiles.editsFor(editsByFile, prep.destFile).push(carriedEdit);
		final destImportPath: String = RefactorSupport.rootQualifiedPath(prep.destTypeName, prep.destModule);
		for (file in callerFilesNeedingImport) {
			final info: Null<FileInfo> = prep.index.fileInfo(file);
			final callerSource: Null<String> = prep.sourceOf[file];
			if (info == null || callerSource == null) continue;
			// Sharing the destination's package is not proof the bare name resolves: a
			// sub-module destination is invisible bare even to a sibling file in that package.
			if (RefactorSupport.bareNameResolves(prep.destTypeName, prep.destModule, info.pkg)) continue;
			final edit: Null<{ span: Span, text: String }> = MoveSymbol.addImportEdit(callerSource, info, plugin, destImportPath);
			if (edit != null) ScopeFiles.editsFor(editsByFile, file).push(edit);
		}
		return null;
	}

	/**
	 * Apply the per-file edits and re-parse every rewrite — all or none.
	 */
	private static function applyAndValidate(
		editsByFile: Map<String, Array<{ span: Span, text: String }>>, sourceOf: Map<String, String>, plugin: GrammarPlugin,
		memberName: String, advisoryExtras: Array<String>
	): MoveResult {
		final changes: Array<MoveChange> = switch ScopeFiles.applyAll(editsByFile, sourceOf, plugin) {
			case Left(message): return Err(message);
			case Right(applied): applied;
		};
		if (changes.length == 0) return Err('move of "$memberName" changed nothing');
		final advisory: String = advisoryExtras.length == 0 ? ADVISORY : '${advisoryExtras.join('; ')}. $ADVISORY';
		return Ok(changes, advisory);
	}

	private static function isAllWhitespace(text: String): Bool {
		for (i in 0...text.length) if (!SourceText.isSpace(text.fastCodeAt(i))) return false;
		return true;
	}

	/**
	 * Classifies each in-cut reference to one sibling into `state`: a static
	 * sibling is qualified `Src.<sibling>` in place (and its host recorded in
	 * `accessMembers` when the sibling is private); a final-field read goes to
	 * `fieldDeps` if the destination mirrors it, else `missingDestFields`; a
	 * mutable field goes to `mutableDeps`; an instance method goes to
	 * `staysBehind`. Mutates `state` and `movedTextEdits`; returns nothing.
	 */
	private static function scanSibling(
		prep: MovePrep, sibling: MemberGroup, hits: Array<RefHit>, movedTextEdits: Array<{ span: Span, text: String }>,
		state: SiblingScanState, plugin: GrammarPlugin
	): Null<String> {
		final siblingSpan: Null<Span> = sibling.member.span;
		if (siblingSpan == null) return null;
		final build: Null<Constructs> = plugin.constructs();
		final srcOwner: Null<Built> = build?.typeRef(prep.srcTypeName);
		final siblingName: String = sibling.member.name ?? '';
		final siblingStatic: Bool = sibling.modifiers.exists(m -> m.kind == 'Static');
		final siblingPublic: Bool = sibling.modifiers.exists(m -> m.kind == 'Public');
		for (hit in hits) if (hit.kind != RefKind.Decl) {
			final binding: Null<Span> = hit.bindingSpan;
			if (binding == null || binding.from != siblingSpan.from) continue;
			final host: Null<MovedMember> = prep.moved.find(m -> hit.span.from >= m.cut.from && hit.span.from < m.cut.to);
			if (host == null) continue;
			if (siblingStatic) {
				final edit: Null<{ span: Span, text: String }> = nameQualifyEdit(
					hit.span.from, hit.interpolated ? hit.span : null, siblingName, srcOwner, build
				);
				if (edit == null) return 'the grammar builds no reference to "$siblingName" through "${prep.srcTypeName}"';
				movedTextEdits.push(edit);
				if (!siblingPublic && !state.accessMembers.contains(host.name)) state.accessMembers.push(host.name);
			} else if (MemberKinds.isDataFieldKind(sibling.member.kind)) {
				// Sibling-fields contract: a moved body may keep reading a
				// FINAL field IF the destination declares a same-named final
				// field wired with the same value at construction.
				if (FINAL_FIELD_KINDS.contains(sibling.member.kind)) {
					final destField: Null<MemberGroup> = memberGroupOf(
						prep.destDecl, siblingName, prep.destSource, prep.shape, plugin.lexicalRegions
					);
					if (destField == null || !FINAL_FIELD_KINDS.contains(destField.member.kind))
						state.missingDestFields.pushUnique(siblingName);
					else
						state.fieldDeps.pushUnique(siblingName);
				} else {
					state.mutableDeps.pushUnique(siblingName);
				}
			} else {
				state.staysBehind.pushUnique(siblingName);
			}
		}
		return null;
	}

	/**
	 * Whether any moved body references `this` (an `IdentExpr` named `this`
	 * inside a cut span) — such a reference cannot survive a move.
	 */
	private static function thisInsideCuts(prep: MovePrep): Bool {
		var found: Bool = false;
		function walk(node: QueryNode): Void {
			if (found) return;
			final span: Null<Span> = node.span;
			if (node.kind == 'IdentExpr' && node.name == 'this' && span != null && insideAnyCut(prep, span.from)) {
				found = true;
				return;
			}
			for (c in node.children) walk(c);
		}
		walk(prep.srcTree);
		return found;
	}

	/**
	 * Up-front refusals independent of the edit collection: a moved member
	 * whose name a case pattern captures, or (for an instance move) a moved
	 * body referencing `this` — which would silently re-bind to the
	 * destination. Returns the message, or null when clear.
	 */
	private static function moveGuardError(prep: MovePrep, captures: Array<String>): Null<String> {
		final unresolved: Null<String> = resolutionGuardError(prep, captures);
		return if (unresolved != null)
			unresolved
		else if (prep.moved.exists(m -> !m.isStatic) && thisInsideCuts(prep))
			'a moved body references "this", which would re-bind to "${prep.destTypeName}" — rewrite to bare member access first'
		else
			null;
	}

	/**
	 * The half of `moveGuardError` every member move owes whatever it does with `this`: a moved name a
	 * conditional-compilation region hides or a case pattern captures, and a member of the source's inheritance family
	 * (`inheritanceRefusal`). `move-to-helper` asks this alone — its moved bodies keep `this` as their first parameter.
	 */
	private static function resolutionGuardError(prep: MovePrep, captures: Array<String>): Null<String> {
		// Every caller rewrite here rests on `Refs` seeing the whole occurrence set, and an
		// unparsed conditional-compilation region projects no nodes — a call written inside one
		// keeps naming the source type after the member has left it.
		final scope: Array<{ final file: String; final source: String; final tree: QueryNode; }> = [
			for (file => tree in prep.trees) { file: file, source: prep.sourceOf[file] ?? '', tree: tree }
		];
		for (m in prep.moved) {
			final opaque: Null<String> = CondRegionScan.opaqueCondRegionInAny(scope, m.name, prep.shape, 'move of "${m.name}"');
			if (opaque != null) return opaque;
		}
		for (m in prep.moved) if (captures.contains(m.name))
			return 'a switch case pattern in ${prep.srcFile} binds "${m.name}" — reference resolution cannot tell the '
				+ 'capture from the member; rename the capture first';
		return inheritanceRefusal(prep);
	}

	/**
	 * Rewrites the callers of every moved member: a bare static one qualifies as `Dest.m` (or stays bare under
	 * `keepBare`), a bare instance one and a receiver-qualified one (`g.m()`, `collectReceiverHits`) route through the via
	 * field on the source type — `via.m()`, `g.via.m()`. Returns an error message, or null.
	 */
	private static function collectCallerRewires(
		prep: MovePrep, viaField: Null<String>, scaffold: Bool, keepBare: Bool, scaffoldFields: Array<ScaffoldField>, plugin: GrammarPlugin,
		editsByFile: Map<String, Array<{ span: Span, text: String }>>, movedTextEdits: Array<{ span: Span, text: String }>,
		outsideCallersOf: Map<String, Int>, advisoryExtras: Array<String>
	): Null<String> {
		final bareHits: Array<BareHit> = collectBareCallerHits(prep, plugin);
		final staticError: Null<String> = rewireStaticCallers(
			prep, bareHits.filter(h -> h.m.isStatic), keepBare, plugin, editsByFile, outsideCallersOf, advisoryExtras
		);
		if (staticError != null) return staticError;
		final instanceHits: Array<BareHit> = bareHits.filter(h -> !h.m.isStatic);
		final receivers: { error: Null<String>, hits: Array<ReceiverHit> } = MoveMemberReceivers.collectReceiverHits(prep, plugin);
		if (receivers.error != null) return receivers.error;
		if (instanceHits.length == 0 && receivers.hits.length == 0) return null;
		final via: { name: String, scaffold: Bool } = switch MoveScaffold.resolveViaField(prep, viaField, scaffold, plugin) {
			case VErr(message): return message;
			case VOk(name): { name: name, scaffold: false };
			case VScaffold(name): { name: name, scaffold: true };
		};
		final viaError: Null<String> = viaReachError(prep, via, instanceHits, receivers.hits, plugin);
		if (viaError != null) return viaError;
		final build: Null<Constructs> = plugin.constructs();
		final owner: Null<Built> = build == null ? null : MoveScaffold.nameOf(build, via.name);
		final refusal: String = 'the grammar builds no reference to the moved member(s) through "${via.name}"';
		for (h in instanceHits) {
			final edit: Null<{ span: Span, text: String }> = qualifyEdit(h, owner, build);
			if (edit == null) return refusal;
			ScopeFiles.editsFor(editsByFile, prep.srcFile).push(edit);
			outsideCallersOf[h.m.name] = (outsideCallersOf[h.m.name] ?? 0) + 1;
		}
		for (h in receivers.hits) {
			final name: String = h.m.name;
			final edit: Null<FixEdit> = build == null || owner == null ? null : build.qualifying(owner, name, h.at);
			if (edit == null) return refusal;
			if (h.inCut)
				movedTextEdits.push(edit)
			else
				ScopeFiles.editsFor(editsByFile, h.file).push(edit);
			outsideCallersOf[name] = (outsideCallersOf[name] ?? 0) + 1;
		}
		if (via.scaffold) {
			final error: Null<String> = MoveScaffold.scaffoldViaField(prep, via.name, scaffoldFields, editsByFile, plugin);
			if (error != null) return error;
			advisoryExtras.push(
				'--scaffold added via field "${via.name}" wired `new ${prep.destTypeName}(...)` in the "${prep.srcTypeName}" constructor'
			);
		} else {
			advisoryExtras.push('instance caller(s) of the moved member(s) rewired through "${via.name}"');
		}
		return null;
	}

	/**
	 * Why the via field cannot serve the callers it is about to route, or null: a SCAFFOLDED one read inside the source
	 * constructor would be read before it is initialized, and one that is not `public` cannot be reached by a
	 * receiver-qualified caller outside the source type (`g.via.m()` from another class).
	 */
	private static function viaReachError(
		prep: MovePrep, via: { name: String, scaffold: Bool }, instanceHits: Array<BareHit>, receivers: Array<ReceiverHit>,
		plugin: GrammarPlugin
	): Null<String> {
		if (via.scaffold) {
			final srcCtor: Null<MemberGroup> = constructorGroupOf(prep.srcDecl, prep.srcSource, prep.shape, plugin.lexicalRegions);
			final ctorSpan: Null<Span> = srcCtor?.member.span;
			if (ctorSpan != null && instanceHits.exists(h -> h.offset >= ctorSpan.from && h.offset < ctorSpan.to))
				return 'a moved instance member is called inside the "${prep.srcTypeName}" constructor — the scaffolded via '
					+ 'field would be read before it is initialized; move the call out of the constructor or wire the via field manually';
		}
		final outside: Null<ReceiverHit> = receivers.find(h -> h.outsideType);
		if (outside == null) return null;
		final viaPublic: Bool = !via.scaffold
			&& memberGroupOf(prep.srcDecl, via.name, prep.srcSource, prep.shape, plugin.lexicalRegions)?.modifiers.exists(mod ->
				mod.kind == 'Public'
			) == true;
		return viaPublic
			? null
			: '"${outside.m.name}" is reached through a "${prep.srcTypeName}" receiver in ${outside.file}, outside the type, and the via '
				+ 'field "${via.name}" is not public — make it public, or route those callers yourself';
	}

	/**
	 * The bare in-source callers of the moved STATIC members: each qualified as `Dest.m` — or, under `keepBare`, left
	 * bare with ONE `import <destModule>.*;` added to the source file, so a source that called them bare keeps reading as
	 * it did. Every one still counts as a caller outside the destination (visibility promotion). Returns the refusal
	 * `keepBareRefusal` gives, or null.
	 */
	private static function rewireStaticCallers(
		prep: MovePrep, hits: Array<BareHit>, keepBare: Bool, plugin: GrammarPlugin,
		editsByFile: Map<String, Array<{ span: Span, text: String }>>, outsideCallersOf: Map<String, Int>, advisoryExtras: Array<String>
	): Null<String> {
		if (keepBare && hits.length > 0) {
			final refusal: Null<String> = keepBareRefusal(prep, hits);
			if (refusal != null) return refusal;
			final wildcard: String = '${prep.destModule.path}.*';
			if (!DependencyCarry.hasModuleStaticWildcard(prep.srcInfo, prep.destModule.path)) {
				final edit: Null<{ span: Span, text: String }> = MoveSymbol.addImportEdit(prep.srcSource, prep.srcInfo, plugin, wildcard);
				if (edit != null) ScopeFiles.editsFor(editsByFile, prep.srcFile).push(edit);
			}
			advisoryExtras.push(
				'${hits.length} bare caller(s) in "${prep.srcTypeName}" kept bare through `import $wildcard;` (--keep-bare)'
			);
		}
		final build: Null<Constructs> = plugin.constructs();
		final owner: Null<Built> = build?.typeRef(prep.destTypeName);
		for (h in hits) {
			final name: String = h.m.name;
			final edit: Null<{ span: Span, text: String }> = keepBare ? null : qualifyEdit(h, owner, build);
			if (!keepBare && edit == null) return 'the grammar builds no reference to "$name" through "${prep.destTypeName}"';
			if (edit != null) ScopeFiles.editsFor(editsByFile, prep.srcFile).push(edit);
			outsideCallersOf[name] = (outsideCallersOf[name] ?? 0) + 1;
		}
		return null;
	}

	/**
	 * Why `import <destModule>.*;` cannot keep the source's bare callers bound to the moved statics, or null when it can.
	 *
	 * The wildcard brings in EVERY static of the destination's main class (`DependencyCarry.wildcardBoundNames`), and it
	 * binds a bare name only after the file's own resolution has failed: a local, a member of the enclosing class or of its
	 * supertypes, a module-level value of the source module, an explicit field import — each wins over it (compile-probed
	 * on 4.3.7 for the class static and the module-level function). So the proof is positive and whole: the destination is
	 * its module's MAIN class in another module, the source's supertype chain resolves and declares none of the names, the
	 * source module declares no module-level value and imports none of them, and no identifier of the source file spells
	 * one of them anywhere but at the kept callers — a reference to anything else of that name could change what it means.
	 */
	private static function keepBareRefusal(prep: MovePrep, kept: Array<BareHit>): Null<String> {
		final head: String = '--keep-bare cannot keep the bare caller(s) bound: ';
		if (prep.srcFile == prep.destFile) return '${head}"${prep.destTypeName}" shares the source module';
		final destMain: Bool = prep.destInfo.types.exists(t -> t.name == prep.destTypeName && t.isMain);
		if (prep.destDecl.kind != 'ClassDecl' || !destMain)
			return '$head"${prep.destTypeName}'
				+ '" is not the main class of its module, and `import <module>.*;` brings in only that class\'s statics';
		if (!prep.index.subtypes.supertypeChainResolved(prep.srcTypeName))
			return '${head}the supertypes of "${prep.srcTypeName}" do not resolve in scope, and a static they declare would win';
		final names: Array<String> = DependencyCarry.wildcardBoundNames(prep.destInfo, prep.shape);
		for (m in prep.moved) if (m.isStatic) names.pushUnique(m.name);
		for (n in names) {
			final rival: Null<String> = keepBareRival(prep, n);
			if (rival != null) return '$head$rival "$n", which would win';
		}
		final clash: Null<QueryNode> = keepBareClash(prep, names, kept.map(h -> h.offset));
		if (clash == null) return null;
		final at: Position = (clash.span ?? new Span(0, 0)).lineCol(prep.srcSource);
		return '$head${prep.srcFile}:${at.line}:${at.col} spells "${clash.name}" for something the wildcard would rebind';
	}

	/** What outranks a module-static wildcard for the name `n` in the source file (`keepBareRefusal`), or null. */
	private static function keepBareRival(prep: MovePrep, n: String): Null<String> {
		final ancestor: Null<String> = prep.index.subtypes.declaringAncestorOf(prep.srcTypeName, n);
		return if (ancestor != null)
			'"$ancestor", a supertype of "${prep.srcTypeName}", declares'
		else if (prep.srcInfo.moduleFields.exists(f -> f.name == n))
			'${prep.srcFile} declares a module-level'
		else if (DependencyCarry.importsSimpleName(prep.srcInfo, n))
			'${prep.srcFile} imports its own'
		else
			null;
	}

	/** The first identifier of the source file outside the moved members that spells one of `names` and is no kept caller. */
	private static function keepBareClash(prep: MovePrep, names: Array<String>, keptAt: Array<Int>): Null<QueryNode> {
		final identKinds: Array<String> = [ for (k in [prep.shape.identKind, prep.shape.stringInterpIdentKind]) if (k != null) k ];
		function walk(node: QueryNode): Null<QueryNode> {
			final from: Int = node.span?.from ?? -1;
			return from >= 0
				&& identKinds.contains(node.kind)
				&& names.contains(node.name ?? '')
				&& !keptAt.contains(from)
				&& !insideAnyCut(prep, from)
				? node
				: node.children.findMap(c -> walk(c));
		}
		return walk(prep.srcTree);
	}

	/**
	 * Builds each moved member's text block, shifting the collected
	 * source-coordinate edits into the member's slice space.
	 */
	private static function buildMovedBlocks(prep: MovePrep, movedTextEdits: Array<{ span: Span, text: String }>): Array<String> {
		return [ for (m in prep.moved) {
			final shifted: Array<{ span: Span, text: String }> = [
				for (e in movedTextEdits)
					if (e.span.from >= m.cut.from && e.span.from < m.cut.to)
						{ span: new Span(e.span.from - m.cut.from, e.span.to - m.cut.from), text: e.text }
			];
			SourceText.trimNewlineEdges(CanonicalEdit.applyEdits(prep.srcSource.substring(m.cut.from, m.cut.to), shifted));
		} ];
	}

	/**
	 * Resolves each named member into a `MovedMember` (source order,
	 * non-overlapping cut spans), filling `moved`. Returns an error
	 * message, or null.
	 */
	private static function resolveMovedMembers(
		srcDecl: TypeDeclMatch, destDecl: TypeDeclMatch, srcSource: String, srcTypeName: String, destTypeName: String,
		memberNames: Array<String>, moved: Array<MovedMember>, destSource: String, shape: RefShape,
		lexicalRegions: (String) -> Array<LexRegion>
	): Null<String> {
		for (name in memberNames) {
			if (moved.exists(m -> m.name == name)) return 'member "$name" is listed twice';
			if (name == 'new') return 'cannot move a constructor';
			final group: Null<MemberGroup> = memberGroupOf(srcDecl, name, srcSource, shape, lexicalRegions);
			if (group == null) return 'type "$srcTypeName" has no member "$name"';
			final memberSpan: Null<Span> = group.member.span;
			if (memberSpan == null) return 'member "$name" carries no span';
			// Finding a guarded member is not licence to move it: cutting it out of its branch and
			// pasting it into the destination unguarded hands it to builds that never declared it,
			// and leaves the emptied directives behind.
			if (MemberBranchScan.isGuardedMember(srcDecl, shape, srcSource, group.member, lexicalRegions.bind(srcSource)))
				return
					'"$name" is declared inside a conditional-compilation region — moving it out of its branch would change which builds '
						+ 'declare it';
			if (memberGroupOf(destDecl, name, destSource, shape, lexicalRegions) != null)
				return 'type "$destTypeName" already declares a member "$name"';
			// Re-bind: Strict does not propagate narrowing into anonymous
			// struct fields.
			final groupNN: MemberGroup = group;
			final memberSpanNN: Span = memberSpan;
			// Staticness is a question about the HOST KIND as much as about the modifier run: an
			// `enum abstract` value carries no `static` and is one regardless. Reading the modifier
			// alone sent such a value down the instance path, where the move landed it in the
			// destination as an INSTANCE field and left every `Colour.RED` in the scope unrewritten
			// — `wrote 2 file(s)`, exit 0, and `Abstract<pal.Colour> has no field RED` on the next
			// build.
			final modifierStatic: Bool = groupNN.modifiers.exists(m -> m.kind == 'Static');
			final hostStatic: Bool = MemberKinds.implicitlyStaticMember(srcDecl.kind, groupNN.member.kind, shape);
			// Knowing it is static is not licence to MOVE it. Such a member is bound to its host in
			// a way relocation cannot preserve: an `enum abstract` value is TYPED as its declaring
			// type, so a class destination turns it into a plain `Int` (and a mutable `static var`,
			// which Haxe then refuses as a `case` pattern: "Only inline or read-only fields can be
			// used as a pattern"), while another `enum abstract` destination retypes it just as
			// surely ("pal.Shade should be pal.Colour"). The abstract PROPERTY that shares this
			// shape — `var x(get, never)`, whose accessor clause the projection drops — would leave
			// its `get_x` behind. Both compiler-probed; see `implicitlyStaticMember`.
			if (hostStatic && !modifierStatic)
				return 'member "$name" carries no `static` modifier yet is static anyway — "$srcTypeName"\'s kind decides, and no '
					+ 'destination preserves what such a member means: an `enum abstract` value is TYPED as its declaring type, so every '
					+ 'reference would be retyped and a class destination could not serve it as a `case` pattern, while an abstract\'s '
					+ 'modifier-less `var` is a property whose accessors stay behind';
			moved.push({
				name: name,
				group: groupNN,
				span: memberSpanNN,
				cut: ElementSpan.memberCutSpan(srcSource, groupNN.groupSpan, lexicalRegions(srcSource)),
				isStatic: modifierStatic || hostStatic
			});
		}
		moved.sort((a, b) -> Compare.compareInt(a.cut.from, b.cut.from));
		for (i in 1...moved.length) if (moved[i].cut.from < moved[i - 1].cut.to)
			return 'members "${moved[i - 1].name}" and "${moved[i].name}" resolve to overlapping source spans';
		return null;
	}

	/**
	 * `--closure` expansion: grows `seed` to the transitive closure of
	 * instance-METHOD siblings called from the moved bodies (the members
	 * that would otherwise force a "staysBehind" refusal, one per manual
	 * iteration). Static siblings (qualified `Src.x`) and data-field reads
	 * (sibling-fields contract) are NOT pulled in — only non-static
	 * function members reached by a real in-body reference. Terminates by
	 * fixpoint over the finite member set.
	 */
	private static function expandInstanceCallClosure(
		srcDecl: TypeDeclMatch, srcTree: QueryNode, srcSource: String, seed: Array<String>, plugin: GrammarPlugin
	): Array<String> {
		final names: Array<String> = seed.copy();
		final allMembers: Array<MemberGroup> = membersOf(srcDecl, srcSource, plugin.refShape(), plugin.lexicalRegions);
		final byName: Map<String, MemberGroup> = [];
		for (g in allMembers) {
			final nm: Null<String> = g.member.name;
			if (nm != null) byName[nm] = g;
		}
		final srcRegions: Array<LexRegion> = plugin.lexicalRegions(srcSource);
		while (true) {
			final cuts: Array<Span> = [ for (name in names) {
				final g: Null<MemberGroup> = byName[name];
				if (g != null) ElementSpan.memberCutSpan(srcSource, g.groupSpan, srcRegions);
			} ];
			final added: Array<String> = instanceCallsInto(allMembers, names, cuts, srcSource, srcTree, plugin);
			if (added.length == 0) break;
			for (name in added) names.push(name);
		}
		return names;
	}

	/**
	 * The non-static function siblings (not already in `names`) reached by
	 * a real in-body reference from within `cuts` — one closure step.
	 */
	private static function instanceCallsInto(
		allMembers: Array<MemberGroup>, names: Array<String>, cuts: Array<Span>, srcSource: String, srcTree: QueryNode,
		plugin: GrammarPlugin
	): Array<String> {
		final slices: String = cuts.map(c -> srcSource.substring(c.from, c.to)).join('\n');
		final candidates: Array<MemberGroup> = [ for (g in allMembers) {
			final nm: Null<String> = g.member.name;
			if (
				nm != null && g.member.span != null
				&& !names.contains(nm)
				&& MemberKinds.FN_DECL_KINDS.contains(g.member.kind)
				&& !g.modifiers.exists(mod -> mod.kind == 'Static')
				&& slices.indexOf(nm) != -1
			)
				g;
		} ];
		if (candidates.length == 0) return [];
		final hitsByName: Map<String, Array<RefHit>> = Refs.findMulti(candidates.map(c -> c.member.name ?? ''), srcTree, plugin.refShape());
		final added: Array<String> = [];
		for (c in candidates) {
			final cSpan: Null<Span> = c.member.span;
			final nm: String = c.member.name ?? '';
			if (cSpan != null && calledFromCuts(hitsByName[nm] ?? [], cSpan, cuts)) added.pushUnique(nm);
		}
		return added;
	}

	/**
	 * Whether any of `hits` (references to the member declared at `declSpan`)
	 * lands inside one of the `cuts` — i.e. the member is called from within
	 * a moved body.
	 */
	private static function calledFromCuts(hits: Array<RefHit>, declSpan: Span, cuts: Array<Span>): Bool {
		for (hit in hits) if (hit.kind != RefKind.Decl) {
			final binding: Null<Span> = hit.bindingSpan;
			if (binding == null || binding.from != declSpan.from) continue;
			if (cuts.exists(cut -> hit.span.from >= cut.from && hit.span.from < cut.to)) return true;
		}
		return false;
	}

	/**
	 * The refusal messages for the three violation buckets `scanSibling`
	 * fills — reported together so one run surfaces the whole closure.
	 */
	private static function siblingProblems(prep: MovePrep, state: SiblingScanState, scaffold: Bool, plugin: GrammarPlugin): Array<String> {
		final problems: Array<String> = [];
		if (state.staysBehind.length > 0)
			problems.push(
				'moved bodies call instance member(s) ${quoted(state.staysBehind)} which stay on '
				+ '"${prep.srcTypeName}" — add them to the move list or move them first (or pass --closure)'
			);
		if (state.mutableDeps.length > 0)
			problems.push(
				'moved bodies read mutable instance field(s) ${quoted(state.mutableDeps)} — shared mutable state cannot be mirrored onto '
				+ '"${prep.destTypeName}"${stayingReadersNote(prep, state.mutableDeps, plugin)}; make them final or refactor first'
			);
		// A missing final field on the destination is a hard error UNLESS
		// --scaffold is on, which generates the field + constructor instead.
		if (!scaffold && state.missingDestFields.length > 0)
			problems.push(
				'moved bodies read final field(s) ${quoted(state.missingDestFields)} — "${prep.destTypeName}" must '
				+ 'declare them as same-named final fields (sibling-fields contract) wired in its constructor (or pass --scaffold)'
			);
		return problems;
	}

	/**
	 * Applies `collectSiblingEdits`'s outcome: the `@:access` grant the moved bodies reading a private static sibling need,
	 * plus the final-field-dep advisory (the caller must construct the destination with the same values). One such body
	 * takes the grant on its own declaration; two or more share ONE on the destination type (`typeAccessEdit`) instead of
	 * a copy per member.
	 */
	private static function applySiblingOutcome(
		prep: MovePrep, accessMembers: Array<String>, fieldDeps: Array<String>, movedTextEdits: Array<{ span: Span, text: String }>,
		editsByFile: Map<String, Array<{ span: Span, text: String }>>, advisoryExtras: Array<String>, plugin: GrammarPlugin
	): Null<String> {
		final granted: Array<MovedMember> = prep.moved.filter(m -> accessMembers.contains(m.name));
		final accessPath: Null<String> = granted.length == 0 ? null : missingAccessGrant(prep);
		final build: Null<Constructs> = plugin.constructs();
		final type: Null<Built> = accessPath == null ? null : build?.typeRef(accessPath);
		final grant: Null<Built> = type == null ? null : build?.privateAccess(type);
		if (accessPath != null && grant == null) return 'the grammar builds no grant of access to the private members of "$accessPath"';
		if (grant != null && granted.length > 1)
			typeAccessEdit(prep, granted, grant, editsByFile, advisoryExtras);
		else if (grant != null)
			for (m in granted) accessEdit(prep, m, grant, movedTextEdits, advisoryExtras);
		if (fieldDeps.length > 0)
			advisoryExtras.push(
				'moved bodies read final field(s) ${quoted(fieldDeps)} — construct "${prep.destTypeName}" with the same values'
			);
		return null;
	}

	/**
	 * Cuts the moved members from the source and pushes the destination
	 * insert: the scaffold block (fields + constructor) when generating,
	 * then a blank-framed run of the moved members before the closing `}`.
	 * Returns an error message, or null.
	 */
	private static function assembleDestination(
		prep: MovePrep, scaffoldFields: Array<ScaffoldField>, movedTextEdits: Array<{ span: Span, text: String }>,
		editsByFile: Map<String, Array<{ span: Span, text: String }>>, advisoryExtras: Array<String>, plugin: GrammarPlugin
	): Null<String> {
		var destPrepend: String = '';
		if (scaffoldFields.length > 0) {
			final scaf: { error: Null<String>, prependBlock: String } = MoveScaffold.applyDestScaffold(
				prep, scaffoldFields, editsByFile, plugin
			);
			if (scaf.error != null) return scaf.error;
			destPrepend = scaf.prependBlock;
			advisoryExtras.push('--scaffold generated ${scaffoldFields.length} final field(s) + constructor on "${prep.destTypeName}"');
		}
		final blocks: Array<String> = buildMovedBlocks(prep, movedTextEdits);
		for (m in prep.moved) ScopeFiles.editsFor(editsByFile, prep.srcFile).push({ span: m.cut, text: '' });
		final bodyClose: Null<Int> = RefactorSupport.typeBodyCloseOffset(prep.destSource, prep.destDecl);
		if (bodyClose == null) return '"${prep.destTypeName}" has no brace body to receive the member';
		var wsStart: Int = bodyClose;
		while (wsStart > 0 && SourceText.isSpace(prep.destSource.fastCodeAt(wsStart - 1))) wsStart--;
		final destFrame: String = destPrepend == '' ? '\n\n${blocks.join('\n\n')}\n\n' : '\n\n$destPrepend\n\n${blocks.join('\n\n')}\n\n';
		ScopeFiles.editsFor(editsByFile, prep.destFile).push({ span: new Span(wsStart, bodyClose), text: destFrame });
		return null;
	}

	/**
	 * Import wiring between the two ENDPOINTS of the move: after it the source file
	 * references `Dest` (rewritten callers) and the destination file may reference `Src`
	 * (sibling-qualified `Src.other` calls in the moved body). Add the import each side
	 * owes (deduped by `addImportEdit`) unless the bare name already resolves there.
	 *
	 * Not a cross-package pass: a SUB-MODULE endpoint needs its import from a sibling
	 * file in its own package too, and only a move that never leaves the file is free.
	 */
	private static function pushEndpointImports(
		prep: MovePrep, editsByFile: Map<String, Array<{ span: Span, text: String }>>, movedTextEdits: Array<{ span: Span, text: String }>,
		plugin: GrammarPlugin
	): Void {
		// Types of ONE module see each other with no import, so a move that stays in the file
		// owes nothing on either side.
		if (prep.srcFile == prep.destFile) return;
		final srcEdits: Array<{ span: Span, text: String }> = editsByFile[prep.srcFile] ?? [];
		final destPath: String = RefactorSupport.rootQualifiedPath(prep.destTypeName, prep.destModule);
		// A dotted caller was repointed at the destination's WHOLE path, which carries itself; only a
		// BARE spelling puts the source file in debt. The two coincide for a root-package main type,
		// where the whole path IS the bare name — there the debt stands.
		final wholePath: String = destPath == prep.destTypeName ? '' : destPath;
		final srcNamesDestBare: Bool = srcEdits.exists(e ->
			e.text != '' && e.text != wholePath && StringTools.contains(e.text, prep.destTypeName)
		);
		if (srcNamesDestBare && !RefactorSupport.bareNameResolves(prep.destTypeName, prep.destModule, prep.srcInfo.pkg)) {
			final edit: Null<{ span: Span, text: String }> = MoveSymbol.addImportEdit(prep.srcSource, prep.srcInfo, plugin, destPath);
			if (edit != null) ScopeFiles.editsFor(editsByFile, prep.srcFile).push(edit);
		}
		if (!movedTextEdits.exists(e -> StringTools.contains(e.text, '${prep.srcTypeName}.'))) return;
		if (RefactorSupport.bareNameResolves(prep.srcTypeName, prep.srcModule, prep.destInfo.pkg)) return;
		final srcPath: String = RefactorSupport.rootQualifiedPath(prep.srcTypeName, prep.srcModule);
		final edit: Null<{ span: Span, text: String }> = MoveSymbol.addImportEdit(prep.destSource, prep.destInfo, plugin, srcPath);
		if (edit != null) ScopeFiles.editsFor(editsByFile, prep.destFile).push(edit);
	}

	/**
	 * The refusal for a cross-package move of an INSTANCE member — this
	 * increment repoints qualified static callers and wires the src/dest
	 * imports, but an instance move across packages would also need the via
	 * field's type imported into the source and is deferred. Null within one
	 * package or for an all-static move.
	 */
	private static function crossPackageStaticGuard(srcInfo: FileInfo, destInfo: FileInfo, moved: Array<MovedMember>): Null<String> {
		return srcInfo.pkg != destInfo.pkg && moved.exists(m -> !m.isStatic)
			? 'cross-package move supports static members only in this increment '
				+ '(source package "${srcInfo.pkg}" != destination package "${destInfo.pkg}")'
			: null;
	}

	/**
	 * Why a moved INSTANCE member cannot leave its type's inheritance family, or null when it provably belongs to none. Moving
	 * one writes a tree Haxe rejects, every shape compile-probed on 4.3.7: an `override` lands in a destination it overrides
	 * nothing in; the implementation of a supertype's member — an interface method, an `abstract` one, which carry no
	 * `override` — leaves the source short of it ("Field isPure needed by p.I is missing"); and a member a subtype overrides
	 * leaves that override overriding nothing. Positive: an `implements` target that does not resolve in scope, or a
	 * super-interface of one, may declare the member, so it refuses too. An unresolved SUPERCLASS needs no such refusal for a
	 * plain class ancestor — a member it declares could only be redeclared here with `override` — and is the one residual:
	 * an `abstract class` outside the scope whose `abstract` method this member implements.
	 */
	private static function inheritanceRefusal(prep: MovePrep): Null<String> {
		final src: String = prep.srcTypeName;
		final interfacesSeen: Array<String> = [];
		function interfacesResolve(names: Array<String>): Bool {
			for (name in names) if (!interfacesSeen.contains(name)) {
				interfacesSeen.push(name);
				final decl: Null<ResolvedType> = prep.index.refs.onlyDeclaration(name);
				if (decl == null || !interfacesResolve(decl.type.supertypes)) return false;
			}
			return true;
		}
		function chainInterfacesResolve(name: String, seen: Array<String>): Bool {
			final only: Null<ResolvedType> = prep.index.refs.onlyDeclaration(name);
			if (only == null || seen.contains(name)) return true;
			seen.push(name);
			final decl: TypeDeclInfo = only.type;
			return interfacesResolve(decl.interfaces)
				&& decl.supertypes.foreach(sup -> decl.interfaces.contains(sup) || chainInterfacesResolve(sup, seen));
		}
		for (m in prep.moved) if (!m.isStatic) {
			final head: String = 'cannot move "${m.name}" out of "$src"';
			final overrideKind: Null<String> = prep.shape.overrideModifierKind;
			if (overrideKind != null && m.group.modifiers.exists(mod -> mod.kind == overrideKind))
				return '$head: it overrides a supertype\'s member, and the destination would declare an override of nothing';
			final ancestor: Null<String> = prep.index.subtypes.declaringAncestorOf(src, m.name);
			if (ancestor != null) return '$head: "$ancestor", a supertype of "$src", declares it, and "$src" would no longer implement it';
			if (prep.index.subtypes.subtypeDeclaresMember(src, m.name))
				return '$head: a subtype of "$src" declares it too, and its override would override nothing';
			if (!chainInterfacesResolve(src, []))
				return '$head: an interface "$src" implements does not resolve in scope and may declare it';
		}
		return null;
	}

}
