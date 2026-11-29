package anyparse.query;

import anyparse.check.scan.ReflectionMemo;
import anyparse.query.CachingGrammarPlugin.LibrarySources;
import anyparse.query.ElementSpan.ElementHit;
import anyparse.query.GrammarPlugin.RefShape;
import anyparse.query.LexicalRegions.LexRegion;
import anyparse.query.Refs.RefHit;
import anyparse.query.Refs.RefKind;
import anyparse.runtime.Span;

using Lambda;

/**
 * One resolved top-level type declaration, normalised across the plain
 * and `final`-wrapped grammar shapes so every consumer compares uniformly.
 *
 *  - A plain `class C {}` parses as a single `ClassDecl C` node — `name`
 *    and `kind` come from the node, both `nameNode` and `declNode` ARE the
 *    node, and `fullSpan` is the node's own span.
 *  - A `final class C {}` parses as `FinalDecl(ClassForm C …)` — the OUTER
 *    `FinalDecl` carries NO name and a span that INCLUDES the `final `
 *    keyword; the INNER `ClassForm` carries the name `C` and a span that
 *    EXCLUDES `final `. For this shape `kind` is normalised to `ClassDecl`
 *    (a final class IS a class), `nameNode` is the inner `ClassForm` (it
 *    holds the name token, so `identTokenContains` and the decl-name
 *    occurrence anchor on it), `declNode` is the OUTER `FinalDecl`, and
 *    `fullSpan` is that node's span so a move cuts `final class C {…}` WITH
 *    its `final ` keyword.
 *
 * `final` is the only modifier that WRAPS a decl (it is legal in Haxe
 * only on `class` — `final interface` / `final abstract` are parse
 * errors). Every other modifier (`private` / `public` / `extern`) is a
 * SEPARATE preceding sibling node (`Private` / `Extern`) that leaves the
 * named decl node a plain `ClassDecl` / … — those already resolve through the
 * node-on-node branch, so no wrapper handling is needed for them. They are NOT
 * in `fullSpan` either: a caller that must cover them (a cut, a replace) folds
 * the group with `declGroupSpan(declNode, …)`, which is what `declNode` is for.
 */
typedef TypeDeclMatch = {
	var name: String;
	var kind: String;
	var nameNode: QueryNode;
	var declNode: QueryNode;
	var fullSpan: Span;
}

/**
 * The MODULE a type is declared in, in the three shapes a qualified reference needs.
 *
 *  - `path` — the module's full dotted path (`pkg.Mod`, or bare `Mod` in the root package).
 *  - `pkg` — the module's package (`''` in the root package).
 *  - `base` — the module's basename, i.e. the name its MAIN type must carry.
 *
 * A dotted reference names a type THROUGH this path, so a cross-file rewrite compares the
 * receiver's WHOLE path against what `qualifiedPaths` makes legal — never against the
 * reference's last segment, which a same-named module in another package also satisfies.
 */
typedef ModulePath = { final path: String; final pkg: String; final base: String; }

/**
 * Cursor-resolution and identifier/span primitives shared by the scope-correct refactoring
 * operations (`Rename`, `Inline`). Every member is `public static` and behaviour-preserving: the
 * bodies were lifted verbatim out of `Rename` once a second consumer (`Inline`) needed the same
 * cursor-to-binding resolution and word-boundary identifier-token logic. Keeping them here means
 * the two operations cannot drift apart.
 *
 * Coordinate convention: callers feed `cursor` as a raw UTF-16 offset (the operations invert the
 * `apq refs` printed column before calling). The helpers never re-implement scope analysis — they
 * ride on top of the `Refs.find` resolver and operate on `QueryNode` spans only.
 */
@:nullSafety(Strict)
final class RefactorSupport {

	/**
	 * The bodyless declaration heads a `CondSharedBodyDecl` region can carry,
	 * mapped to the decl kind the same declaration projects as when written
	 * whole. `HxDeclHead` has exactly these two branches (`class` / `abstract`
	 * are the only forms observed splitting a header across `#if`).
	 */
	private static final DECL_HEAD_KINDS: Map<String, String> = ['ClassHead' => 'ClassDecl', 'AbstractHead' => 'AbstractDecl'];

	/** The grammar kind of a type declaration whose header is split across a conditional-compilation region. */
	private static final SPLIT_HEADER_KIND: String = 'CondSharedBodyDecl';

	/**
	 * The two file-wide vetoes `isPrivateMemberConfined` pairs with its per-type ones: no skipped
	 * file spells `member` (an unreadable one could hide any writer at all) and no `@:allow` hands
	 * the member to a type the index cannot name from here. Both are per-SUBJECT, not per-run - the
	 * earlier wording called this "the part ... that NO precise gate can refine", which stopped being
	 * true when the skip-parse half became `skippedMayReference(member)` and was never true of the
	 * grant half. `grants` is that refinement for the grant half (see `isPrivateMemberConfined`):
	 * the `@:allow` paths reaching THIS member, or null for the file-level answer.
	 *
	 * The other two vetoes - subtype and `@:access` grant - name a REACHABLE file each, so a caller
	 * that can scan those files for what it actually fears pairs this with its own gates
	 * instead: `prefer-final-field` asks only whether such a file WRITES the member, since
	 * a read survives `final`.
	 */
	public static inline function privateMemberScanIsSound(
		source: String, index: SymbolIndex, member: String, ?grants: Null<Array<String>>
	): Bool {
		final ungranted: Bool = grants == null ? !index.text.sourceCarriesAllowGrant(source) : grants.length == 0;
		return !index.text.skippedMayReference(member) && ungranted;
	}

	/**
	 * The resolution scope's RAW sources (report UNION the library roots) when `plugin` hosts one, else
	 * null. The text counterpart of `resolutionIndexOf`, for a scan that needs no parse: the index
	 * drops a skip-parsed file from `allFiles` (it keeps the raw source, which is what
	 * `skippedFilesMentioning` reads), so a whole-scope proof walking `allFiles` would treat that
	 * file as holding nothing at all.
	 */
	public static inline function resolutionSourcesOf(plugin: GrammarPlugin): Null<Array<{ file: String, source: String }>> {
		final host: Null<SymbolIndexHost> = plugin is SymbolIndexHost ? cast plugin : null;
		return host != null && host.hasAnyResolutionScope() ? host.resolutionFiles() : null;
	}

	/**
	 * The PROJECT sources — report files UNION the declared `resolutionRoots` — when `plugin` hosts a
	 * scope that has any, else null (the caller falls back to the report files it was handed). The
	 * counterpart of `resolutionSourcesOf` for a proof that must widen past the LINT scope without
	 * widening past the PROJECT: a write to a project type's field lives in a project file, never in a
	 * haxelib or the std, and a scan keyed on a member NAME that admits those only loses findings to
	 * the names they happen to share.
	 *
	 * Gated on `hasDeclaredResolutionScope`, like `unused-private`'s zero-occurrence scan and unlike
	 * `resolutionIndexOf`: the implicit std-only scope declares no roots, so it can only ever answer
	 * null here anyway, and asking the narrow predicate says why in the code.
	 *
	 * TWO consumers left, and both are FIELD-WRITE proofs (`prefer-final-public-field`,
	 * `prefer-read-only-field`). It is deliberately NOT the seam for `UnusedPrivate`'s reflection gate,
	 * which asks a name-keyed question — which files could hold a `Reflect.field(x, 'name')` a deletion
	 * would break. The argument above does not reach that question: a reflective string names no TYPE, so a
	 * haxelib can spell a project member without spelling the project, and the exclusion a write proof
	 * earns a reflection proof does not. Both name-keyed sites now read `check/ReflectionScan.scopeFiles`.
	 */
	public static inline function resolutionProjectSourcesOf(plugin: GrammarPlugin): Null<Array<{ file: String, source: String }>> {
		final host: Null<SymbolIndexHost> = plugin is SymbolIndexHost ? cast plugin : null;
		return host != null && host.hasDeclaredResolutionScope() ? host.resolutionProjectFiles() : null;
	}

	/**
	 * The library sources the project declared — `resolutionRoots` and `resolutionLibs`, the std left out — when `plugin`
	 * hosts a scope, else null (`SymbolIndexHost.declaredLibrary`).
	 */
	public static inline function declaredLibraryOf(plugin: GrammarPlugin): Null<LibrarySources> {
		final host: Null<SymbolIndexHost> = plugin is SymbolIndexHost ? cast plugin : null;
		return host?.declaredLibrary();
	}

	/**
	 * The run-scoped reflection memo `plugin` hosts, or null when it hosts none — a bare plugin in a
	 * unit test, where every demand recollects and the answers stay byte-identical.
	 *
	 * NOT gated on either resolution predicate, unlike its neighbours above: the memo caches the
	 * scan's OWN result, and it is just as valid for a run whose scope is the report set alone.
	 */
	public static inline function reflectionMemoOf(plugin: GrammarPlugin): Null<ReflectionMemo> {
		final host: Null<SymbolIndexHost> = plugin is SymbolIndexHost ? cast plugin : null;
		return host?.reflectionMemo();
	}

	/**
	 * Whether a BARE `typeName` needs no import to resolve from a file in `filePkg` — which only a
	 * module's MAIN type read from that module's OWN package ever does. A SUB-MODULE type is
	 * invisible bare outside its own module, a sibling file in the same package included.
	 *
	 * The proof every import decision owes before it omits an import. "The two files share a
	 * package" is not that proof, and reading it as one leaves the file naming a type the compiler
	 * cannot find.
	 *
	 * Deliberately conservative in one place: a ROOT-package main type IS visible bare from every
	 * package, but only until the reading file's own package declares the same name, and nothing
	 * here can see out of scope to rule that out — so the answer stays `false` and the caller emits
	 * an `import Mod;` that is redundant rather than a bare name that could bind to the wrong type.
	 * The same-MODULE case (both types in one file, where the bare name always resolves) is not
	 * expressible from `filePkg` alone and is the caller's to exclude.
	 */
	public static inline function bareNameResolves(typeName: String, module: ModulePath, filePkg: String): Bool {
		return typeName == module.base && filePkg == module.pkg;
	}

	/**
	 * Whether `plugin`'s run indexes the WHOLE project — declared `resolutionRoots` that all matched
	 * (`SymbolIndexHost.completeProjectFiles`) — so a type the project declares cannot be missing from
	 * the resolution index. The precondition of any proof that a name is NOT a project type
	 * (`SymbolIndex.stdDeclarationOf`): without it a same-package or root-package declaration the run
	 * never read is invisible, and unknown is no proof.
	 */
	public static function projectIsComplete(plugin: GrammarPlugin): Bool {
		return completeProjectSourcesOf(plugin) != null;
	}

	/**
	 * Every source of the project when `plugin`'s run indexes the WHOLE of it (`projectIsComplete`), else null —
	 * `SymbolIndexHost.completeProjectFiles`, for a proof that must READ every place a project name is spelled.
	 */
	public static function completeProjectSourcesOf(plugin: GrammarPlugin): Null<Array<{ file: String, source: String }>> {
		final host: Null<SymbolIndexHost> = plugin is SymbolIndexHost ? cast plugin : null;
		return host?.completeProjectFiles();
	}

	/**
	 * Resolve the cursor to the named occurrence node it sits on, in two
	 * tiers (innermost-wins within each):
	 *
	 *  1. A named node whose IDENTIFIER TOKEN contains the cursor — the
	 *     precise case (reads / writes whose span is the bare identifier,
	 *     params whose span starts at the name, a cursor placed directly
	 *     on a decl's name).
	 *  2. Failing that, a decl-host-shaped named node whose `span.from`
	 *     EQUALS the cursor — the `apq refs --decls` convention, where the
	 *     printed column maps to the decl's span start (the `var` / `for`
	 *     keyword), not the identifier inside it.
	 *
	 * Returns null when neither tier matches — a cursor on whitespace, a
	 * delimiter, or any non-identifier byte.
	 */
	public static function resolveCursorNode(tree: QueryNode, cursor: Int, source: String): Null<QueryNode> {
		final tokenHit: Null<QueryNode> = innermostWhere(tree, cursor, node -> identTokenContains(node, cursor, source));
		return tokenHit ?? innermostWhere(tree, cursor, node -> {
			final span: Null<Span> = node.span;
			return span != null && span.from == cursor && SourceText.isRenameableName(node.name);
		});
	}

	/**
	 * Innermost (deepest, last-starting) named node satisfying `pred`
	 * whose span contains `cursor`. Descends the whole tree, keeping the
	 * last match in pre-order — a tighter enclosing node is visited after
	 * its ancestors, so the final assignment is the innermost. `module` /
	 * receiver `this` nodes are excluded via `isRenameableName`.
	 */
	public static function innermostWhere(tree: QueryNode, cursor: Int, pred: QueryNode -> Bool): Null<QueryNode> {
		var best: Null<QueryNode> = null;
		function walk(node: QueryNode): Void {
			final span: Null<Span> = node.span;
			if (span != null && cursor >= span.from && cursor < span.to && SourceText.isRenameableName(node.name) && pred(node))
				best = node;
			for (c in node.children) walk(c);
		}
		walk(tree);
		return best;
	}

	/**
	 * Does the identifier token of `node` (the first word-boundary
	 * occurrence of its name within its span) contain `cursor`?
	 */
	public static function identTokenContains(node: QueryNode, cursor: Int, source: String): Bool {
		final span: Null<Span> = node.span;
		final name: Null<String> = node.name;
		if (span == null || name == null) return false;
		final identFrom: Int = SourceText.identTokenOffset(source, span, name);
		return identFrom >= 0 && cursor >= identFrom && cursor < identFrom + name.length;
	}

	/**
	 * Resolve which binding the cursor node belongs to, as the `from`
	 * offset of that binding's declaration:
	 *
	 *  - The cursor node sits on a Decl hit (`span.from` matches) → the decl binds itself, or - for a later
	 *    alternative of `case A(x), B(x):` - to the first capture.
	 *  - It sits on a Read / Write hit → follow the hit's `bindingSpan`.
	 *  - It is a `this.<field>` field access (no matching ref hit) → the
	 *    member decl of the same name.
	 *
	 * Returns null when nothing resolves (e.g. an unbound cross-file
	 * read).
	 */
	public static function resolveBindingFrom(node: QueryNode, hits: Array<RefHit>): Null<Int> {
		final span: Null<Span> = node.span;
		if (span == null) return null;
		final nodeFrom: Int = span.from;

		final hit: Null<RefHit> = hits.find(h -> h.span.from == nodeFrom);
		if (hit != null) {
			if (hit.kind == RefKind.Decl) return hit.bindingSpan?.from ?? hit.span.from;
			final boundTo: Null<Span> = hit.bindingSpan;
			return boundTo?.from;
		}

		// Cursor is on a node that the resolver does not emit as a ref
		// hit — the `this.<field>` field-access case. Bind it to the sole
		// member decl of the same name.
		if (node.kind != MemberKinds.FIELD_ACCESS_KIND) return null;
		final memberDecl: Null<RefHit> = hits.find(h -> h.kind == RefKind.Decl);
		return memberDecl?.span.from;
	}

	/**
	 * The first hit bound to `binding` that is a `case` pattern name one file cannot decide between a
	 * capture and a constant (`RefHit.patternUndecided`), or null when there is none. A rewrite whose
	 * occurrence set is that binding's must refuse on one: splicing it assumes an answer the source
	 * does not give — a capture of a name an import may turn into a constant, or a name a constant
	 * declaration may claim from the local it resolves to.
	 */
	public static function undecidedPatternHit(hits: Array<RefHit>, binding: Int): Null<RefHit> {
		return hits.find(h -> h.patternUndecided && ((h.bindingSpan?.from ?? h.span.from) == binding || h.patternShadows?.from == binding));
	}

	/**
	 * The node in `tree` whose `span.from == from` (first in pre-order).
	 * Drives "what kind of declaration does this binding offset name?" —
	 * `Inline` reads the kind (must be a local `var` / `final`) and the
	 * initializer child off the returned node. Null when no node starts
	 * exactly at `from`.
	 */
	public static function nodeAtFrom(tree: QueryNode, from: Int): Null<QueryNode> {
		var found: Null<QueryNode> = null;
		function walk(node: QueryNode): Void {
			if (found != null) return;
			final span: Null<Span> = node.span;
			if (span != null && span.from == from) {
				found = node;
				return;
			}
			for (c in node.children) walk(c);
		}
		walk(tree);
		return found;
	}

	/**
	 * Recognise `node` as a top-level type declaration, normalised across
	 * the plain and `final`-wrapped shapes (see `TypeDeclMatch`). Returns
	 * null when `node` is neither a plain type-decl nor a `final class`
	 * wrapper, or when the resolved decl has no name / no span.
	 *
	 *  - `node.kind` ∈ `TYPE_DECL_KINDS` with a name → the node names
	 *    itself (`kind` = the node kind, `fullSpan` = the node's span).
	 *  - `node.kind == 'FinalDecl'` wrapping a named `ClassForm` first
	 *    child → the inner `ClassForm` names the decl; `kind` normalises to
	 *    `ClassDecl` and `fullSpan` is the OUTER span (includes `final `).
	 */
	public static function typeDeclOf(node: QueryNode): Null<TypeDeclMatch> {
		final span: Null<Span> = node.span;
		if (span == null) return null;

		final name: Null<String> = node.name;
		if (name != null && MemberKinds.TYPE_DECL_KINDS.contains(node.kind)) return {
			name: name,
			kind: node.kind,
			nameNode: node,
			declNode: node,
			fullSpan: span
		};

		if (node.kind == 'FinalDecl' && node.children.length > 0) {
			final inner: QueryNode = node.children[0];
			final innerName: Null<String> = inner.name;
			if (inner.kind == 'ClassForm' && innerName != null) return {
				name: innerName,
				kind: 'ClassDecl',
				nameNode: inner,
				declNode: node,
				fullSpan: span
			};
		}
		return null;
	}

	/**
	 * The type declaration named `typeName` in `tree`, or null when the module declares none or more
	 * than one — a name that is ambiguous within one file cannot address a single declaration, so
	 * every caller wants the same refusal rather than an arbitrary first match. An empty or omitted
	 * `kinds` filters nothing; a non-empty one keeps only matches whose `TypeDeclMatch.kind` it lists
	 * (a caller that may only address, say, a CLASS).
	 */
	public static function uniqueTypeDeclNamed(tree: QueryNode, typeName: String, ?kinds: Array<String>): Null<TypeDeclMatch> {
		final allow: Array<String> = kinds ?? [];
		final matches: Array<TypeDeclMatch> = typeDeclsNamed(tree, typeName).filter(m -> allow.length == 0 || allow.contains(m.kind));
		return matches.length == 1 ? matches[0] : null;
	}

	/**
	 * Every type declaration named `typeName` in `tree`, in document order (pre-order), each one
	 * final-aware through `typeDeclOf`. The one walk behind every by-name type lookup of the ops: the
	 * uniqueness proofs count it, `uniqueTypeDeclNamed` filters it, a move enumerates it.
	 */
	public static function typeDeclsNamed(tree: QueryNode, typeName: String): Array<TypeDeclMatch> {
		final matches: Array<TypeDeclMatch> = [];
		function walk(node: QueryNode): Void {
			final match: Null<TypeDeclMatch> = typeDeclOf(node) ?? bodyRooted(condSharedBodyDeclOf(node));
			if (match != null && match.name == typeName) matches.push(match);
			for (child in node.children) walk(child);
		}
		walk(tree);
		return matches;
	}

	/**
	 * Resolve the cursor to the type declaration it sits on: the
	 * innermost (deepest pre-order) decl whose `fullSpan` contains the
	 * cursor and whose name identifier-token contains the cursor OR whose
	 * `fullSpan.from == cursor` (the `apq refs --decls` convention, where
	 * the printed column maps to the decl's span start — the `final` /
	 * `class` / `enum` keyword). Final-aware via `typeDeclOf`. Returns
	 * null when the cursor is not on a type declaration.
	 */
	public static function resolveTypeDeclAtCursor(tree: QueryNode, cursor: Int, source: String): Null<TypeDeclMatch> {
		var best: Null<TypeDeclMatch> = null;
		function walk(node: QueryNode): Void {
			final m: Null<TypeDeclMatch> = typeDeclOf(node);
			if (m != null) {
				final span: Span = m.fullSpan;
				// Three accepted anchors, because a `final class` splits the two spans: the name
				// token, the start of the whole declaration (`final`), and the start of the NAMED
				// node - which for that shape is the inner `ClassForm` at `class`, and is exactly
				// the coordinate `apq refs --decls` prints. Without the third, the documented
				// "copy the position from refs --decls" convention resolved no type declaration
				// for a `final class` and the caller fell through to the value-namespace rename.
				final nameSpan: Null<Span> = m.nameNode.span;
				final onNameStart: Bool = nameSpan != null && nameSpan.from == cursor;
				if (
					cursor >= span.from && cursor < span.to
					&& (identTokenContains(m.nameNode, cursor, source) || span.from == cursor || onNameStart)
				)
					best = m;
			}
			for (c in node.children) walk(c);
		}
		walk(tree);
		return best;
	}

	/**
	 * The name of the module `file` declares: its basename (`baseNameOf`) up to its first dot. A module name holds no dot,
	 * so a file whose basename does is a platform variant of the module before it (`Sqlite.cpp.hx` is `Sqlite` where the
	 * build targets cpp, as the compiler loads it).
	 */
	public static function moduleNameOf(file: String): String {
		final base: String = baseNameOf(file);
		final dot: Int = base.indexOf('.');
		return dot > 0 ? base.substr(0, dot) : base;
	}

	/**
	 * File basename: the path tail after the last `/`, with the first of `extensions` it ends with
	 * removed (`.hx` when none are given). A command that knows its grammar passes that grammars own
	 * extensions, through `CliArgs.typeNameOfFile`.
	 */
	public static function baseNameOf(file: String, ?extensions: Array<String>): String {
		final slash: Int = file.lastIndexOf('/');
		final tail: String = slash < 0 ? file : file.substr(slash + 1);
		for (extension in extensions ?? ['.hx']) if (tail.endsWith(extension)) return tail.substr(0, tail.length - extension.length);
		return tail;
	}

	/**
	 * Every DOTTED path by which a file in package `filePkg` may legally name `typeName`
	 * declared in `module` — the whole set a qualified reference is matched against.
	 *
	 * For `T` in module `pkg.Mod` (file `pkg/Mod.hx`) Haxe accepts:
	 *
	 *  - `T` — from `pkg`, or after an import. Not dotted, so not listed here.
	 *  - `pkg.Mod.T` — from anywhere.
	 *  - `Mod.T` — ONLY from a file in `pkg`; `import pkg.Mod;` does NOT make it legal
	 *    elsewhere. Hence the `filePkg == module.pkg` gate: a ROOT-package module is visible
	 *    as `Mod.T` from every package, so the same text in two packages can name two
	 *    different types, and only the gate keeps a rename off the foreign one.
	 *  - `pkg.Mod` — the MAIN type alone (its name equals the basename); it has no
	 *    `<module>.<type>` form, and in the root package no dotted form at all.
	 */
	public static function qualifiedPaths(typeName: String, module: ModulePath, filePkg: String): Array<String> {
		if (typeName == module.base) return module.path == module.base ? [] : [module.path];
		final out: Array<String> = ['${module.path}.$typeName'];
		if (filePkg == module.pkg && module.path != module.base) out.push('${module.base}.$typeName');
		return out;
	}

	/**
	 * The ONE dotted path that names `typeName` in `module` from every file, whatever its package
	 * or imports: `pkg.Mod` for a module's main type, `pkg.Mod.T` for a sub-module type, and the
	 * basename alone (`Mod` / `Mod.T`) for a root-package module, which is visible everywhere.
	 * The single exception is a ROOT-package module shadowed by a same-named module in the reading
	 * file's own package — Haxe can spell only the near one, so no path reaches the root one.
	 *
	 * The root-anchored counterpart of `qualifiedPaths`: that one lists every spelling a reference
	 * MAY already use, this one is the spelling a rewrite SHOULD emit when it cannot prove which
	 * shorter form is legal at the reading site.
	 */
	public static function rootQualifiedPath(typeName: String, module: ModulePath): String {
		return typeName == module.base ? module.path : '${module.path}.$typeName';
	}

	/** The dotted path a receiver chain spells (`a.b.C`), or `''` when a link is not a plain name. */
	public static function flattenPath(node: QueryNode): String {
		final name: Null<String> = node.name;
		if (name == null) return '';
		if (node.kind == MemberKinds.IDENT_EXPR_KIND) return name;
		if (node.kind != MemberKinds.FIELD_ACCESS_KIND || node.children.length == 0) return '';
		final head: String = flattenPath(node.children[0]);
		return head == '' ? '' : '$head.$name';
	}

	/**
	 * Whether `recv` names the type `typeName` used as a NAMESPACE — the receiver half of a
	 * static access the rename owns.
	 *
	 * A bare `IdentExpr` qualifies unless the resolver bound it to a value (`valueResolved`
	 * holds those receiver offsets): an unresolved bare name is the type. A DOTTED receiver
	 * qualifies only when its WHOLE path is one of `qualified` (`qualifiedPaths`); matching its
	 * last segment instead would accept `other.Mod.T` for a rename of `pkg.Mod.T`.
	 */
	public static function receiverIsTypeNamespace(
		recv: QueryNode, typeName: String, qualified: Array<String>, valueResolved: Array<Int>
	): Bool {
		final recvSpan: Null<Span> = recv.span;
		return recv.name == typeName && recvSpan != null && (
			recv.kind == MemberKinds.IDENT_EXPR_KIND
				? !valueResolved.contains(recvSpan.from)
				: recv.kind == MemberKinds.FIELD_ACCESS_KIND && qualified.contains(flattenPath(recv))
		);
	}

	/**
	 * The `valueResolved` half of `receiverIsTypeNamespace`: the offset of every read / write of
	 * `name` in `tree` that the resolver BOUND to an in-file value (a var, param or field named like
	 * the type). A bare receiver at one of these offsets is that value, never the type used as a
	 * namespace.
	 */
	public static function valueBoundOffsets(name: String, tree: QueryNode, shape: RefShape): Array<Int> {
		return [
			for (h in Refs.find(name, tree, shape))
				if ((h.kind == RefKind.Read || h.kind == RefKind.Write) && h.bindingSpan != null) h.span.from
		];
	}

	/**
	 * Offset of the LAST segment of the dotted `pathName` within `span` — where a rewrite of the
	 * TYPE half of `a.b.C.member` must land. `pathName` is the node's name slot: an `import` /
	 * `using` declaration and a QUALIFIED type reference each carry the whole dotted path there.
	 *
	 * Exact by construction: it finds the path text and steps past its final `.`, where
	 * `identTokenOffset` takes the FIRST word-boundary occurrence of the name in the span and so
	 * mis-lands whenever an earlier segment spells it too (`import Foo.sub.Foo;`). -1 when
	 * `pathName` is null, its last segment is not `typeName`, or the path does not start in `span`.
	 */
	public static function lastSegmentOffset(source: String, span: Span, pathName: Null<String>, typeName: String): Int {
		if (pathName == null || SourceText.lastSegment(pathName) != typeName) return -1;
		final pathStart: Int = pathOffset(source, span, pathName);
		return pathStart < 0 ? -1 : pathStart + pathName.lastIndexOf('.') + 1;
	}

	/**
	 * Offset at which the dotted `pathName` starts inside `span`, or -1 when `span` does not hold
	 * the whole path contiguously (whitespace around a dot) or `pathName` is null. Both ends are
	 * checked, because the caller turns this into a REPLACEMENT span `[at, at + pathName.length)`.
	 *
	 * Where `lastSegmentOffset` finds the TYPE half of `a.b.C.member`, this finds the whole
	 * receiver: a rewrite that repoints a reference at a type reachable under a DIFFERENT module
	 * must replace the entire path, not its final segment.
	 */
	public static function pathOffset(source: String, span: Span, pathName: Null<String>): Int {
		if (pathName == null) return -1;
		final at: Int = source.indexOf(pathName, span.from);
		return at < 0 || at + pathName.length > span.to ? -1 : at;
	}

	/**
	 * Whether the type annotation ending at `typeEnd` is a function's RETURN type rather than a
	 * TYPE-PARAMETER CONSTRAINT. The two project into the SAME slot — the child immediately before the
	 * function body — under the same node kind, so `function f<T: Colour>()` and `function f(): Colour`
	 * give byte-identical trees and the slot alone proves nothing. What separates them is the PARAMETER
	 * LIST: a constraint always has one between itself and the body, a return type never does, so a gap
	 * holding no `(` is the discriminator.
	 *
	 * COMMENTS in the gap are skipped as the lexer's comment regions, because a `(` written
	 * inside one cannot be a parameter list. Without that, a block comment or a trailing line comment
	 * between the annotation and the body carries the whole function out of the proof, silently.
	 *
	 * A conditional-compilation directive needs no such arm: in `function f(): Colour #if (myflag)
	 * return X; #else return X; #end` the conditional BODY node opens AT the `#if`, so the
	 * directive and its parentheses fall inside the body rather than in the gap. Metadata behaves the
	 * same way — `@:meta("(")` before the body opens at the `@`.
	 *
	 * Every OTHER unknown is answered `false`, which is the direction both callers want: a comment that
	 * does not close before the body, an offset pair that arrives reversed, a `bodyStart` at or past
	 * the end of the source (a body always holds a byte, so one that starts there is itself unknown).
	 * That keeps a `(` the scan cannot attribute from ever reading as absent, and it bounds the
	 * scan to the window it was handed. Note what the arm does NOT buy: a comment can only ever flip a
	 * RETURN-type slot, never a constraint slot, because a constraint's `(` precedes any comment that could
	 * follow it. And this project's own writer refuses to round-trip a comment in that gap at all ("the
	 * writer round trip would drop the comment"), so the shapes the arm accepts are ones no anyparse tool
	 * could have produced — a real writer gap, recorded here because it is what makes the arm look
	 * unreachable.
	 */
	public static function isReturnTypeSlot(source: String, typeEnd: Int, bodyStart: Int, regions: Array<LexRegion>): Bool {
		if (typeEnd > bodyStart || bodyStart >= source.length) return false;
		var i: Int = typeEnd;
		while (i < bodyStart) {
			final c: Int = source.fastCodeAt(i);
			if (c == '('.code) return false;
			if (c != '/'.code || i + 1 >= bodyStart) {
				i++;
				continue;
			}
			final region: Null<LexRegion> = LexicalRegions.regionAt(i, regions);
			if (region == null || !LexicalRegions.isComment(region))
				i++;
			else if (region.to > bodyStart)
				return false;
			else
				i = region.to;
		}
		return true;
	}

	/**
	 * Whether a private member of the type named `owner` is confined to its file —
	 * i.e. unreachable from outside it, so an in-file analysis (rename, unused
	 * detection) sees every possible reference. False when any file skip-parsed (it
	 * could hide a subtype or `@:access` the index never saw), when a subtype or `@:access` grant names
	 * the type, when a file a superclass grant or an expression-level waiver (`@:privateAccess`) opens the type to spells the member,
	 * or when an `@:allow` can expose the member to another type. Conservative: any doubt is false.
	 *
	 * `grants` asks the `@:allow` half of the MEMBER (`AllowGrants.reaching`: the member's own grants
	 * and its type's) instead of the file: a grant written on ANOTHER member opens only that one, so
	 * the file-level answer refused every private member of a file holding one. Absent or null - the
	 * grants could not be read, or the caller never asked - the file-level answer stands.
	 *
	 * `ownerFile` is the file DECLARING `owner`. Given, the subtype half reads only the subtype edges
	 * that resolve to THAT declaration (`SubtypeGraph.hasSubtype`'s own disambiguation, which keeps
	 * every edge that resolves to nothing): a `private class IconButton` in one module no longer counts
	 * the subtypes of another package's `IconButton`. Absent, the simple-name union answers as before.
	 * The `@:access` half stays a simple-name test either way, the conservative direction.
	 */
	public static function isPrivateMemberConfined(
		owner: String, member: String, source: String, index: SymbolIndex, ?grants: Null<Array<String>>, ?ownerFile: String
	): Bool {
		return privateMemberScanIsSound(source, index, member, grants)
			&& !index.subtypes.hasSubtype(owner, ownerFile)
			&& !index.text.hasAccessGrant(owner)
			&& !index.text.privilegeMayReference(owner, member);
	}

	/**
	 * Whether `source` carries an `@:allow` grant IN CODE — the one place this project asks that
	 * question. It had two readers spelling the same `indexOf` scan (`privateMemberScanIsSound` and
	 * `Naming`s `CROSS_ALLOW_GRANT` gate), which is how a scan and the sentence describing it drift
	 * apart.
	 *
	 * Comment, string and regex regions are masked through `plugin.lexicalRegions`, the seam;
	 * `SymbolIndex` carries the plugin the memo needs. Masking is a CORRECTNESS fix rather than a
	 * tightening: a comment is not metadata, and no string literal becomes metadata on the
	 * declarations of its own file.
	 *
	 * An unmasked scan reports a grant for dozens of this project's own files while `apq meta '@:allow' src
	 * test` finds ZERO real ones — every hit a doc comment or a test fixture's source-code literal.
	 * Withheld findings read exactly like a clean tree, and in `Naming` the same hit wrote a refusal
	 * sentence naming metadata the file did not carry.
	 *
	 * COST, since consumers call this once per MEMBER: a file that does not mention the tag pays one
	 * `indexOf` exactly as before, and a file that does pays a full lex per call — the answer is a
	 * property of the FILE and is not memoised, because a process-scoped cache is what this project's
	 * first invariant forbids and the run-scoped place for one is the consumer's own file loop. The
	 * bound is (files mentioning the tag) x (their members), which leaves the project lint gate inside
	 * its own run-to-run spread. Do not reuse this in a hotter loop without hoisting it out of one.
	 *
	 * The one shape this cannot see is a `@:allow` a BUILD MACRO adds; a check whose action depends
	 * on that gates on the macro separately (`TypeTraits.transitivelyCarriesBuildMacro`,
	 * `MemberWriteScan.carriesBuildMacro`), which is the right place for it — a text scan of the
	 * carrier file could never have seen it either.
	 */
	public static function carriesAllowGrant(source: String, plugin: GrammarPlugin): Bool {
		return allowGrantOffsets(source, plugin).length > 0;
	}

	/**
	 * The offset of every `@:allow` written IN CODE in `source` - comment, string and regex regions masked
	 * through `plugin.lexicalRegions`, exactly as `carriesAllowGrant` (which asks whether there is one) needs.
	 * `AllowGrants.reaching` holds each against the annotations the projection attributes, so a grant it cannot
	 * place is never silently dropped. A file that does not spell the tag pays one `indexOf`.
	 */
	public static function allowGrantOffsets(source: String, plugin: GrammarPlugin): Array<Int> {
		final out: Array<Int> = [];
		var at: Int = source.indexOf(AllowGrants.TAG);
		if (at < 0) return out;
		final regions: Array<LexRegion> = plugin.lexicalRegions(source);
		while (at >= 0) {
			if (LexicalRegions.regionAt(at, regions) == null) out.push(at);
			at = source.indexOf(AllowGrants.TAG, at + 1);
		}
		return out;
	}

	/**
	 * The outermost node whose FIRST TOKEN the cursor falls within (the first in pre-order)
	 * together with its parent — the list element / member the cursor's first token
	 * identifies. The bound is EXCLUSIVE of the token's trailing boundary so a container's
	 * single-char delimiter (`[` / `{` / `(`) does not swallow the element beginning right
	 * after it; a column landing inside a name still resolves it. Null when no node's first
	 * token contains `cursor`. The tolerant twin of `nodeAtFrom` for the USER-cursor ops
	 * (`add-element`, `remove-element`); `nodeAtFrom` stays exact for the internal callers
	 * that pass an already-resolved binding span.
	 */
	public static function elementAtFrom(tree: QueryNode, source: String, cursor: Int): Null<ElementHit> {
		var result: Null<{ node: QueryNode, parent: Null<QueryNode> }> = null;
		function walk(node: QueryNode, parent: Null<QueryNode>): Void {
			if (result != null) return;
			final sp: Null<Span> = node.span;
			if (sp != null && cursor >= sp.from && cursor < SourceText.firstTokenEnd(source, sp.from)) {
				result = { node: node, parent: parent };
				return;
			}
			for (c in node.children) {
				if (result != null) return;
				walk(c, node);
			}
		}
		walk(tree, null);
		return result;
	}

	/**
	 * The type a BARE identifier carries when it names no value binding at all but IS a member — declared directly or
	 * INHERITED — of the enclosing type declaration: the implicit-`this` read Haxe resolves without the qualifier.
	 * `SymbolIndex`'s import-aware walk supplies it (`resolveGenericPathFinalMemberTypeSource` over a one-segment member
	 * path, the enclosing type's own parameters as its arguments), so the extends chain is followed to the SPECIFIC
	 * supertype each clause names rather than to any same-simple-named type elsewhere in the scope, and an inherited
	 * member written with a supertype's parameter reads as what the chain passes (`MemberLookup.memberRead`).
	 *
	 * Null — the caller keeps its conservative branch — whenever: `ident` is not an identifier node;
	 * it DOES resolve to a value binding; no enclosing type declaration covers it; or the member is
	 * unresolved / ambiguous anywhere along the chain.
	 *
	 * `invisibleBinders` is the gate that is not about resolution but about VISIBILITY, and it is
	 * load-bearing: a binder the scope resolver cannot see looks EXACTLY like an unbound name, so
	 * without it this arm answers the enclosing type's member for a local the author actually wrote
	 * — and a rewrite built on that answer breaks the build. Build the list with
	 * `resolverInvisibleBinderNames`, which is per-file while this is per-site. A NULL list — the
	 * grammar exposes no seam for one of the binder classes — is refused outright: an EMPTY list
	 * means "this file binds nothing invisibly", a null one means the question cannot be asked.
	 */
	public static function implicitThisMemberTypeSource(
		ident: QueryNode, root: QueryNode, shape: RefShape, index: SymbolIndex, file: String, invisibleBinders: Null<Array<String>>
	): Null<String> {
		final identKind: Null<String> = shape.identKind;
		final name: Null<String> = ident.name;
		final span: Null<Span> = ident.span;
		if (identKind == null || ident.kind != identKind || name == null || span == null) return null;
		if (name == shape.selfReferenceText) return null;
		if (invisibleBinders == null || invisibleBinders.contains(name)) return null;
		if (TypeResolver.resolveBindingFrom(name, span, root, shape) != null) return null;
		final enclosing: Null<String> = TypeResolver.enclosingTypeName(root, span);
		if (enclosing == null) return null;
		// read as `this` reads it: the enclosing type's own parameters are its arguments, so an inherited member declared with
		// a supertype's parameter is read through what the extends chain passes (`MemberLookup.memberRead`)
		final params: Array<String> = index.refs.findDeclaredType(file, enclosing)?.type.typeParamNames ?? [];
		final self: String = params.length == 0 ? enclosing : '$enclosing<${params.join(', ')}>';
		return index.paths.resolveGenericPathFinalMemberTypeSource(file, self, [name]);
	}

	/**
	 * The offset at which an `extends` / `implements` clause can be spliced into
	 * the header of `decl` (named `typeName`): just past its last header token,
	 * before the body `{`. AST-anchored - each header child node (a type-parameter
	 * constraint, an `extends` / `implements` clause, a conditional block) bounds
	 * the search, and the search itself steps over comments and string literals,
	 * so a `{` written inside a header comment or inside a structural type
	 * constraint is never mistaken for the body brace. Null when no body brace can
	 * be verified before the first body member; a caller that gets null must
	 * refuse the whole operation rather than splice at an unverified offset.
	 *
	 * The name token is located with `activeCodeIdentTokenOffset`, not the raw
	 * scan: a leading block comment that repeats the type name would otherwise
	 * win the race for it, and the whole header search would then run inside that
	 * comment - splicing the clause into comment text. The result still PARSES, so
	 * no downstream reparse gate catches it, while the caller has already staged
	 * the member cut: the members move out and nothing inherits them.
	 */
	public static function typeHeaderInsertOffset(
		source: String, decl: TypeDeclMatch, typeName: String, regions: Array<LexRegion>
	): Null<Int> {
		final brace: Null<Int> = typeBodyBraceOffset(source, decl, typeName, regions);
		return brace == null ? null : headerScan(source, typeHeaderFrom(source, decl, typeName, regions), brace, regions).tokenEnd;
	}

	/**
	 * The offset of `decl`'s body-opening `{`, or null when it has no brace body (`typedef T = Int;`).
	 * Scanned over the HEADER only — comment- and string-aware (`headerScan`), and cut short at the
	 * first child that starts after a located brace, so a `{` inside a type-parameter constraint or a
	 * header comment cannot be mistaken for the body's.
	 *
	 * The position an insertion takes from here is `brace + 1`: right AFTER the brace, never before
	 * the first member — that position sits past the member's leading doc comment, which the insertion
	 * would then silently steal.
	 */
	public static function typeBodyBraceOffset(
		source: String, decl: TypeDeclMatch, typeName: String, regions: Array<LexRegion>
	): Null<Int> {
		// A split-header type opens one brace per branch, so no single offset is the body's start.
		if (decl.declNode.kind == SPLIT_HEADER_KIND) return null;
		// A parsed type answers with the brace its own grammar matched. A tree with no token log scans the header text, and
		// so does a type whose braces a child matched (a typedef's anonymous structure).
		final own: Null<Span> = decl.nameNode.tokenSpelled('{', source);
		if (own != null) return own.from;
		final nameSpan: Span = decl.nameNode.span ?? decl.fullSpan;
		final limit: Int = nameSpan.to <= source.length ? nameSpan.to : source.length;
		var from: Int = typeHeaderFrom(source, decl, typeName, regions);
		var brace: Int = -1;
		// Children are in document order: the first one that starts after a located
		// brace belongs to the body, every earlier one is part of the header.
		for (child in decl.nameNode.children) {
			final s: Null<Span> = child.span;
			if (s == null) continue;
			brace = headerScan(source, from, s.from < limit ? s.from : limit, regions).brace;
			if (brace >= 0) break;
			if (s.to > from) from = s.to;
		}
		if (brace < 0) brace = headerScan(source, from, limit, regions).brace;
		return brace < 0 || source.fastCodeAt(brace) != '{'.code ? null : brace;
	}

	/**
	 * The offset of `decl`'s body-CLOSING `}`, or null when the body does not end in one.
	 *
	 * Scanned back over trailing whitespace from the end of `nameNode` — the inner `ClassForm` of a
	 * `final class`, the decl itself otherwise. NOT from `fullSpan`: the outer `FinalDecl` span of a
	 * final class swallows trailing trivia past the `}` (a following declaration's doc comment, when
	 * the final class is not the last one), so a scan from there lands in that trivia and misses the
	 * brace. `nameNode.span` ends right at the `}`, and equals `fullSpan` for every non-final shape.
	 * A type that matched its own `}` (its tree holds a token log) answers with that token instead.
	 */
	public static function typeBodyCloseOffset(source: String, decl: TypeDeclMatch): Null<Int> {
		final own: Null<Span> = decl.nameNode.tokenSpelled('}', source);
		if (own != null) return own.from;
		final bodySpan: Span = decl.nameNode.span ?? decl.fullSpan;
		var bodyClose: Int = bodySpan.to - 1;
		if (bodyClose >= source.length) bodyClose = source.length - 1;
		while (bodyClose >= bodySpan.from && SourceText.isSpace(source.fastCodeAt(bodyClose))) bodyClose--;
		return bodyClose < bodySpan.from || source.fastCodeAt(bodyClose) != '}'.code ? null : bodyClose;
	}

	/**
	 * The fully-qualified paths the `metaName` annotations written directly above `declNode` grant — the
	 * meta run that decorates that one declaration, and nothing else in the file.
	 *
	 * Not the index's FILE-wide grant list: an annotation written on a sibling MEMBER reaches only that
	 * member's body, so reading one as the type's would let a caller drop a grant a moved body needs.
	 * Walked in the tree because a type-level annotation is a MODULE-level sibling of the declaration it
	 * decorates (and of the `#if` region's, for a file wrapped in one), which no span of the type itself
	 * contains.
	 *
	 * The tag comes from the CALLER rather than being spelled here: this layer is grammar-agnostic, and
	 * `BuildMacroMetaSeamTest` fails the build on a target-language tag written into one. Each argument
	 * is flattened whole, so a multi-target annotation answers every path it names, and the spelling is
	 * returned verbatim: a caller comparing a fully-qualified path must not treat a short one — which
	 * resolves through the file's own imports — as the same grant.
	 */
	public static function accessGrantsOn(tree: Null<QueryNode>, declNode: QueryNode, metaName: String): Array<String> {
		if (tree == null) return [];
		final out: Array<String> = [];
		function walk(node: QueryNode): Void {
			var i: Int = node.children.indexOf(declNode) - 1;
			// The run in front of a declaration mixes its metadata with its modifiers (`@:access(T) public function`).
			while (i >= 0 && MemberKinds.isModifierOrMetaKind(node.children[i].kind)) {
				final meta: QueryNode = node.children[i];
				if (MemberKinds.META_KINDS.contains(meta.kind) && meta.name == metaName) for (arg in meta.children)
					out.push(flattenPath(arg));
				i--;
			}
			for (c in node.children) walk(c);
		}
		walk(tree);
		return out;
	}

	/**
	 * The name a rename addressed at `cursor` is about to replace: the type declaration the cursor lands on, else the
	 * named node it resolves to; null when it lands on no name.
	 */
	public static function renamedNameAt(tree: QueryNode, cursor: Int, source: String): Null<String> {
		final decl: Null<TypeDeclMatch> = resolveTypeDeclAtCursor(tree, cursor, source);
		return decl == null ? resolveCursorNode(tree, cursor, source)?.name : decl.name;
	}

	/**
	 * The FIRST branch's type declaration of a split-header conditional region
	 * (`CondSharedBodyDecl`), or null for any other node and for a region
	 * carrying no recognised head. The head child holds the name, the type
	 * parameters and the heritage; the shared members are that head's
	 * SIBLINGS, written after `#end`.
	 *
	 * `fullSpan` is the WRAPPER's span, not the head's. It is the only span
	 * that CONTAINS the members, so a span-containment lookup (the
	 * innermost-enclosing-type scan in `RedundantBypassAccessor`) resolves
	 * them; and it is the only one that is a complete syntactic unit - the
	 * head stops at the `{` it opens, so a mutation addressed by the head span
	 * would leave a dangling `#else ... #end` and an unmatched `}`. `nameNode`
	 * is the head, which keeps the type-parameter scan anchored past the `#if`
	 * line.
	 */
	public static function condSharedBodyDeclOf(node: QueryNode): Null<TypeDeclMatch> {
		if (node.kind != SPLIT_HEADER_KIND) return null;
		final span: Null<Span> = node.span;
		if (span == null) return null;
		// A plain `find` would have to re-read the map for the kind, so the head is
		// resolved and mapped in one pass.
		for (child in node.children) {
			final kind: Null<String> = DECL_HEAD_KINDS[child.kind];
			final name: Null<String> = child.name;
			if (kind != null && name != null) return {
				name: name,
				kind: kind,
				nameNode: child,
				declNode: node,
				fullSpan: span
			};
		}
		return null;
	}

	/**
	 * `decl` with `nameNode` re-pointed at the node that HOLDS the members, for the ops that read or splice a type body: a
	 * split-header region keeps its members as siblings of the head, so only the wrapper reaches them, and its closing brace
	 * is the wrapper's own token. Every other match already has a body-holding `nameNode` and comes back as is.
	 */
	public static function bodyRooted(decl: Null<TypeDeclMatch>): Null<TypeDeclMatch> {
		return decl == null || decl.declNode.kind != SPLIT_HEADER_KIND ? decl : {
			name: decl.name,
			kind: decl.kind,
			nameNode: decl.declNode,
			declNode: decl.declNode,
			fullSpan: decl.fullSpan
		};
	}

	/**
	 * Why an op that READS or WRITES a type's header (`extends`, `implements`) cannot act on `decl`, or null when it can. A
	 * split-header type has one head per branch and the tree carries only the first, so a clause read from it describes one build
	 * and a clause written to it leaves the other branch's head without it; the body-only ops are not asked.
	 */
	public static function splitHeaderRefusal(decl: TypeDeclMatch): Null<String> {
		return decl.declNode.kind != SPLIT_HEADER_KIND
			? null
			: '"${decl.name}" has a split `#if` header, one head per branch, and the tree carries only the first: its `extends` / '
				+ '`implements` clauses cannot be read or written for every branch — edit the headers by hand';
	}

	/** The offset just past `decl`'s NAME token — where its header (supertype clauses, type params) begins. */
	private static function typeHeaderFrom(source: String, decl: TypeDeclMatch, typeName: String, regions: Array<LexRegion>): Int {
		final nameSpan: Span = decl.nameNode.span ?? decl.fullSpan;
		final nameAt: Int = OccurrenceScan.activeCodeIdentTokenOffset(source, nameSpan, typeName, regions);
		return nameAt < 0 ? nameSpan.from : nameAt + typeName.length;
	}

	/**
	 * The first `{` and the end of the last non-whitespace token in
	 * `source[from...to)`, both computed with comments and string literals treated
	 * as invisible. `brace` is -1 when the range holds no brace outside them;
	 * `tokenEnd` falls back to `from` when the range is all trivia.
	 */
	private static function headerScan(source: String, from: Int, to: Int, regions: Array<LexRegion>): { brace: Int, tokenEnd: Int } {
		final end: Int = to <= source.length ? to : source.length;
		var brace: Int = -1;
		var tokenEnd: Int = from;
		var i: Int = from;
		while (i < end) {
			final region: Null<LexRegion> = LexicalRegions.regionAt(i, regions);
			if (region != null) {
				// A region is stepped over whole. A comment holds no token; a literal does, and a header can hold one:
				// `class X extends B<"//">` is a `@:const` type parameter that parses as a `ConstStringType`.
				i = region.to;
				if (!LexicalRegions.isComment(region)) tokenEnd = i;
				continue;
			}
			final c: Int = source.fastCodeAt(i);
			if (c == '{'.code && brace < 0) brace = i;
			if (!SourceText.isSpace(c)) tokenEnd = i + 1;
			i++;
		}
		return { brace: brace, tokenEnd: tokenEnd };
	}

}
