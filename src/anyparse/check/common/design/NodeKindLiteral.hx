package anyparse.check.common.design;

import anyparse.check.Check.ConfigAware;
import anyparse.check.Check.DefaultOff;
import anyparse.check.Check.GroupedEdit;
import anyparse.check.Check.GroupedFix;
import anyparse.check.Check.OptionKeyed;
import anyparse.check.common.design.KindOwners;
import anyparse.check.scan.CaseValueKey;
import anyparse.check.scan.PurityScan;
import anyparse.check.scan.ReceiverShadow;
import anyparse.ds.Set;
import anyparse.query.Constructs;
import anyparse.query.ImportBindings;
import anyparse.query.IndexScope;
import anyparse.query.MemberKinds;
import anyparse.query.NominalTypes;
import anyparse.query.SourceText;
import anyparse.query.StringFold.StringFoldSupport;
import anyparse.query.StringFold.StringLiteral;
import anyparse.query.SymbolIndex;
import anyparse.query.TypeInfoProvider;
import anyparse.query.TypeRefPrinter;
import anyparse.query.TypeResolver;
import anyparse.query.TypeSyntax;
import anyparse.query.ValueDoors;
import anyparse.query.TypingService as Typing;

/** The `RefShape` seams and the kind vocabulary `NodeKindLiteral` reads, resolved once per run. */
private typedef Seams = {

	/** The grammar's projected kinds: a literal names a node kind exactly when it spells one of these. */
	final kinds: Array<String>;

	final plugin: GrammarPlugin;
	final shape: RefShape;
	final fold: StringFoldSupport;
	final typed: Null<TypeInfoProvider>;
	final identKind: String;
	final fieldAccessKind: String;
	final eqKind: Null<String>;
	final orKind: Null<String>;
	final equalityKinds: Array<String>;
	final switchKinds: Array<String>;
	final caseBranchKind: Null<String>;
	final casePatternKind: Null<String>;
	final orPatternKind: Null<String>;
	final parenKind: Null<String>;
	final arrayKind: Null<String>;
	final callKind: Null<String>;

	/** The reflective calls answering an enum value's constructor name, spelled `Type.method`. */
	final constructorNameCalls: Array<String>;

	final membership: Null<String>;
	final readOnlyArrayMethods: Array<String>;

};

/** What the subject of a comparison or a switch reads: a projected node's kind, a grammar constructor's name, or neither. */
private enum Provenance {
	NodeKind;
	ConstructorName;
	Unrelated;
}

/** How a reported literal is used: against a node's kind as an equality operand, a case pattern or an array, or as a constructor name. */
private enum SiteForm {
	Compared;
	Case;
	Listed;
	Constructor;
}

/**
 * One file as the rule walks it: its tree and source, the simple names of the node types its `nodeTypes` option names, the
 * arrays a call already judged as its receiver, the files whose declarations write each simple type name (kept for the
 * whole run), whether a type written in another scope reads here as it reads there, and its receiver typing, built on
 * first need.
 */
private typedef FileScan = {
	final seams: Seams;
	final tree: QueryNode;
	final source: String;
	final file: String;
	final nodeTypes: Array<String>;
	final symbols: () -> Null<SymbolIndex>;
	final claimed: Array<QueryNode>;
	final writers: Map<String, Array<FileInfo>>;
	final reads: Map<String, Bool>;
	var typing: Null<ReceiverTyping>;
}

/**
 * A literal the rule reports: the literal (or the array), its span, its form, the kinds it spells and the message; for an
 * equality operand the equality and the operand reading the kind, for an array the call it is the receiver of.
 */
private typedef Site = {
	final node: QueryNode;
	final span: Span;
	final form: SiteForm;
	final kinds: Array<String>;
	final message: String;
	final test: Null<QueryNode>;
	final subject: Null<QueryNode>;
	final call: Null<QueryNode>;
}

/**
 * A disjunction of equalities of one operand with kind literals
 * (`n.kind == 'A' || n.kind == 'B'`): the disjunction, the operand and its sites.
 */
private typedef Chain = { final node: QueryNode; final subject: QueryNode; final sites: Array<Site>; }

/** An edit the fix plans: the span it replaces, its text, and the owner type whose import it needs. */
private typedef Planned = { final span: Span; final text: String; final path: String; }

/**
 * The one answer to "which string literal spells a projected node kind compared with a node's `kind`
 * outside the kind vocabulary's owners". A kind name is the grammar's vocabulary; spelled as a literal in
 * code that reads a node, a rename in the grammar leaves it matching nothing with no error, and the
 * same set drifts apart across its copies. The user, 2026-12-04, asked that nothing let a kind be
 * spelled as a string where its owner already names it, a grammar constructor name held as a string included.
 *
 * Flagged, when the literal's text is one of `GrammarPlugin.projectedKinds()`:
 *
 * - an operand of an equality whose other operand reads a node's kind: `<expr>.kind` where the receiver's type is one the
 *   `nodeTypes` option names, or a local named `kind` initialized from one (`final kind = n.kind;`);
 * - a `case` pattern (or one alternative of an or-pattern) of a `switch` on such a kind;
 * - an array literal every element of which names a kind: two or more of them, or one when the array
 *   is the receiver of a call that passes such a kind;
 * - each of these forms against the grammar's reflective constructor-name call (`ExecutionShape.reflectiveConstructorNameCalls`),
 *   whose result is a constructor name of the grammar.
 *
 * The kind set comes from the grammar of the linted file, so a Haxe file is judged against Haxe kinds
 * only. The vocabulary owners are exempted by configuration (`excludeTypes` / `excludePaths`), never by a name written here.
 *
 * The fix, over the members `KindOwners` reads from the `owners` option: an equality operand becomes the one constant
 * holding its kind; a disjunction of equalities of one side-effect-free operand with exactly the kinds of one set becomes the
 * set's one predicate applied to the operand, else the set's membership method; an array receiver of a read-only array
 * method that holds exactly one set's kinds becomes that set, or the predicate call when the method is the membership
 * test. An array used as a value of its own stays: a reference would share one array where the literal made a fresh one.
 * A `case` pattern and a constructor name are report-only.
 */
@:nullSafety(Strict)
final class NodeKindLiteral extends RuleBase implements DefaultOff implements ConfigAware implements OptionKeyed implements GroupedFix {

	private static inline final RULE_ID: String = 'node-kind-literal';

	/** An array of a single kind is a list of kinds only where it is used against a node's `kind`. */
	private static inline final MIN_LISTED: Int = 2;

	/** The option naming the vocabulary owners, qualified type paths whose constants, sets and predicates the fix references. */
	private static final OWNERS_KEY: String = 'owners';

	/** The option naming the node types, simple or qualified, whose `kind` field holds a projected node's kind. */
	private static final NODE_TYPES_KEY: String = 'nodeTypes';

	/** The field a projected node carries its kind in (`QueryNode.kind`). */
	private static final KIND_FIELD: String = 'kind';

	private static final DECLINE_NO_CONSTANT: String = 'no single readable immutable constant of the configured owners holds this kind';
	private static final DECLINE_NO_SET: String = 'no single set of the configured owners holds exactly these kinds';

	private static final DECLINE_SHARED: String =
		'an owner set holds these kinds, but this array is a value of its own: a reference would share one array';

	private var _resolveConfig: Null<(String) -> LintConfig> = null;

	public function new() {
		super(RULE_ID, 'a node kind spelled as a string literal against a node\'s kind outside its vocabulary owner', RuleCategory.Design);
	}

	public function setConfigResolver(resolve: Null<(String) -> LintConfig>): Void {
		_resolveConfig = resolve;
	}

	public function acceptedOptions(): Array<String> {
		return [OWNERS_KEY, NODE_TYPES_KEY];
	}

	public function run(files: Array<{ file: String, source: String }>, plugin: GrammarPlugin): Array<Violation> {
		final symbols: () -> Null<SymbolIndex> = IndexScope.lazySymbolIndex(files, plugin);
		final writers: Map<String, Array<FileInfo>> = [];
		return RunScan.collectWith(files, plugin, seamsOf(plugin), (entry, tree, seams, out) -> {
			for (site in sitesOf(scanOf(seams, tree, entry.source, entry.file, symbols, writers))) out.push({
				file: entry.file,
				span: site.span,
				rule: RULE_ID,
				severity: Severity.Warning,
				message: site.message
			});
		});
	}

	public function fix(source: String, violations: Array<Violation>, plugin: GrammarPlugin, ?index: SymbolIndex): Array<FixEdit> {
		return fixGrouped(source, violations, plugin, index).map(edit -> { span: edit.span, text: edit.text });
	}

	public function fixGrouped(
		source: String, violations: Array<Violation>, plugin: GrammarPlugin, ?index: SymbolIndex
	): Array<GroupedEdit> {
		final seams: Null<Seams> = seamsOf(plugin);
		final scope: Null<FixScope> = RunScan.fixScope(plugin, source, violations, RULE_ID, index);
		final build: Null<Constructs> = plugin.constructs();
		if (seams == null || scope == null || build == null) return [];
		final owners: Array<String> = LintConfig.resolveWith(_resolveConfig, scope.file).stringListOption(RULE_ID, OWNERS_KEY) ?? [];
		final idx: Null<SymbolIndex> = owners.length == 0 ? null : scope.scope();
		if (idx == null) return [];
		final caseSeams: CaseValueSeams = CaseValueKey.seamsOf(plugin.refShape());
		final facts: KindOwners = new KindOwners(owners, idx, plugin, caseSeams);
		final scan: FileScan = scanOf(seams, scope.tree, source, scope.file, scope.scope, []);
		final sites: Array<Site> = sitesOf(scan);
		final findings: Map<String, Violation> = RunScan.findingsBySpan(scope.sites);
		final printer: TypeRefPrinter = TypeRefPrinter.forFile(
			scope.file, source, scope.tree, RunScan.typeInfoOf(plugin)?.importMap(source, scope.file) ?? [], plugin, idx
		);
		final planned: Array<Planned> = [];
		final handled: Set<String> = new Set<String>();
		for (chain in chainsOf(scan, sites, PurityScan.contextOf(plugin, source, scope.tree, idx, scope.file))) {
			final keys: Array<String> = chain.sites.map(s -> spanKey(s.span));
			if (!keys.foreach(k -> findings.exists(k) && !handled.has(k))) continue;
			final edit: Null<Planned> = chainEdit(chain, facts, scan, build, printer);
			if (edit == null) continue;
			planned.push(edit);
			for (k in keys) handled.add(k);
		}
		for (site in sites) {
			final key: String = spanKey(site.span);
			final v: Null<Violation> = findings[key];
			if (v == null || handled.has(key)) continue;
			final edit: Null<Planned> = if (site.form == SiteForm.Compared)
				constantEdit(site, v, facts, caseSeams, scan, build, printer)
			else if (site.form == SiteForm.Listed)
				listEdit(site, v, facts, scan, build, printer)
			else
				null;
			if (edit != null) planned.push(edit);
		}
		final imports: ImportGroups = printer.importGroups();
		final edits: Array<GroupedEdit> = [ for (p in planned) { span: p.span, text: p.text, group: imports.groupOf(p.path) } ];
		return edits.concat(imports.edits);
	}

	/** One file as the rule walks it, the node types read from the file's own configuration. */
	private function scanOf(
		seams: Seams, tree: QueryNode, source: String, file: String, symbols: () -> Null<SymbolIndex>, writers: Map<String, Array<FileInfo>>
	): FileScan {
		final types: Array<String> = LintConfig.resolveWith(_resolveConfig, file).stringListOption(RULE_ID, NODE_TYPES_KEY) ?? [];
		return {
			seams: seams,
			tree: tree,
			source: source,
			file: file,
			nodeTypes: types,
			symbols: symbols,
			claimed: [],
			writers: writers,
			reads: [],
			typing: null
		};
	}

	/** Bundle what the rule reads, or null when the grammar lacks a seam it cannot work without; no published kinds match no literal. */
	private static function seamsOf(plugin: GrammarPlugin): Null<Seams> {
		final shape: RefShape = plugin.refShape();
		return {
			kinds: plugin.projectedKinds(),
			plugin: plugin,
			shape: shape,
			fold: plugin.stringFoldSupport() ?? return null,
			typed: RunScan.typeInfoOf(plugin),
			identKind: shape.identKind,
			fieldAccessKind: shape.fieldAccessKind ?? return null,
			eqKind: shape.eqKind,
			orKind: shape.logicalOrKind,
			equalityKinds: shape.equalityKinds ?? [],
			switchKinds: shape.switchKinds ?? [],
			caseBranchKind: shape.caseBranchKind,
			casePatternKind: shape.plainCasePatternKind,
			orPatternKind: shape.orPatternKind,
			parenKind: shape.parenKind,
			arrayKind: shape.arrayLiteralKind,
			callKind: shape.callKind,
			constructorNameCalls: shape.execution?.reflectiveConstructorNameCalls ?? [],
			membership: shape.execution?.arrayMembershipMethod,
			readOnlyArrayMethods: shape.execution?.nonMutatingArrayMethods ?? []
		};
	}

	/** Every kind literal of the file used against a node's kind or a constructor name, in document order. */
	private static function sitesOf(scan: FileScan): Array<Site> {
		final out: Array<Site> = [];
		walk(scan.tree, scan, out);
		return out;
	}

	private static function walk(node: QueryNode, scan: FileScan, out: Array<Site>): Void {
		final seams: Seams = scan.seams;
		final children: Array<QueryNode> = node.children;
		if (seams.equalityKinds.contains(node.kind)) {
			compared(node, children[0], children[1], scan, out);
			compared(node, children[1], children[0], scan, out);
		} else if (seams.switchKinds.contains(node.kind)) {
			final reads: Provenance = provenance(children[0], scan);
			if (reads != Provenance.Unrelated) switchPatterns(children, reads, scan, out);
		} else if (node.kind == seams.callKind) {
			listReceiver(node, scan, out);
		} else if (node.kind == seams.arrayKind && children.length >= MIN_LISTED && !scan.claimed.contains(node)) {
			listed(node, null, Provenance.NodeKind, scan, out);
		}
		for (c in children) walk(c, scan, out);
	}

	/**
	 * What `node` reads, parentheses peeled: a constructor name when it is a reflective constructor-name call; a node's kind
	 * when it is `<receiver>.kind` with a receiver typed as a configured node type, or a bare local initialized from one
	 * (`final k = n.kind;`) and assigned nowhere; else neither. The field name alone is no evidence: an unrelated record may
	 * carry a `kind` string too.
	 */
	private static function provenance(node: QueryNode, scan: FileScan): Provenance {
		final seams: Seams = scan.seams;
		final inner: QueryNode = peeled(node, seams);
		if (constructorName(inner, scan)) return Provenance.ConstructorName;
		final read: Null<QueryNode> = if (inner.kind != seams.identKind)
			inner
		else if (NominalTypes.reassignedLocal(inner, scan.tree, seams.shape))
			null
		else
			NominalTypes.localInitializer(inner, scan.tree, seams.shape, []);
		final access: Null<QueryNode> = read == null ? null : peeled(read, seams);
		return access != null && access.kind == seams.fieldAccessKind && access.name == KIND_FIELD && isNode(access.children[0], scan)
			? Provenance.NodeKind : Provenance.Unrelated;
	}

	/**
	 * Whether the typing service gives `receiver` a type that is the declaration a configured node type path names: the type
	 * as written, read in this file, must resolve to that very declaration, so a same-named type of another package is no
	 * node. The written type may come from another file's scope (a member or a method return declared there, perhaps through
	 * an alias import of its own), so it counts only when this file wrote it as the receiver's own annotation or every file
	 * that could have written it reads it as this file does. With no index nothing is proven.
	 */
	private static function isNode(receiver: QueryNode, scan: FileScan): Bool {
		final typed: Null<TypeInfoProvider> = scan.seams.typed;
		if (scan.nodeTypes.length == 0 || typed == null) return false;
		var typing: Null<ReceiverTyping> = scan.typing;
		if (typing == null) {
			typing = ReceiverShadow.typingOf(typed, scan.seams.plugin, scan.tree, scan.source, scan.file, scan.symbols);
			scan.typing = typing;
		}
		final index: Null<SymbolIndex> = typing.symbols();
		final written: Null<String> = NominalTypes.expressionTypeSource(
			receiver, typing.root, typing.shape, typing.declaredTypes, index, typing.file, typing.chain
		);
		final file: Null<FileInfo> = index?.fileInfo(scan.file);
		if (written == null || index == null || file == null) return false;
		final bound: Null<ResolvedType> = ConfiguredTypes.resolveWritten(index, written, file, [], scan.seams.plugin.typeSyntax);
		return bound != null
			&& (annotatedHere(receiver, written, typing) || nameMeansOne(index, written, scan))
			&& scan.nodeTypes.exists(path -> {
				final configured: Null<ResolvedType> = ConfiguredTypes.resolve(index, path);
				configured != null && ConfiguredTypes.same(index, configured, bound);
			});
	}

	/**
	 * Whether `node` calls one of the grammar's reflective constructor-name calls on the standard type: the owner name binds,
	 * at the call and under every import that may be live there, the standard type of the listed path alone, and no value the
	 * name may mean first — so an aliased project type, a local or a member named like it is not the library's call.
	 */
	private static function constructorName(node: QueryNode, scan: FileScan): Bool {
		final seams: Seams = scan.seams;
		final callee: Null<QueryNode> = node.kind == seams.callKind ? node.children[0] : null;
		final owner: Null<QueryNode> = callee != null && callee.kind == seams.fieldAccessKind ? callee.children[0] : null;
		final name: Null<String> = owner?.name;
		final at: Null<Span> = owner?.span;
		if (
			callee == null || owner == null || name == null || at == null || owner.kind != seams.identKind
			|| !seams.constructorNameCalls.contains('$name.${callee.name}')
		)
			return false;
		final index: Null<SymbolIndex> = scan.symbols();
		final file: Null<FileInfo> = index?.fileInfo(scan.file);
		if (index == null || file == null) return false;
		final live: (Span) -> Bool = _ -> true;
		final keep: ImportFilter = ImportBindings.liveAt(file, index.refs.names, at.from, live);
		final library: Bool = Typing.standardMainAt(name, file, at.from, index, seams.plugin, keep) == name;
		return library && ValueDoors.bindsNoValue(owner, name, at, file, scan.tree, seams.shape, scan.file, index, name, live, keep);
	}

	private static function peeled(node: QueryNode, seams: Seams): QueryNode {
		var at: QueryNode = node;
		while (at.kind == seams.parenKind) at = at.children[0];
		return at;
	}

	/** The kind `node` names when it is a string literal whose value the grammar projects, else null. */
	private static function kindOf(node: QueryNode, scan: FileScan): Null<String> {
		final literal: Null<StringLiteral> = scan.seams.fold.literalOf(node, scan.source);
		final value: Null<String> = literal == null ? null : scan.seams.fold.valueOf(literal);
		return value != null && scan.seams.kinds.contains(value) ? value : null;
	}

	/** Record a site at `node` when it has a span. */
	private static function site(
		node: QueryNode, form: SiteForm, kinds: Array<String>, message: String, test: Null<QueryNode>, subject: Null<QueryNode>,
		call: Null<QueryNode>, out: Array<Site>
	): Void {
		final span: Null<Span> = node.span;
		if (span == null) return;
		final at: Span = span;
		out.push({
			node: node,
			span: at,
			form: form,
			kinds: kinds,
			message: message,
			test: test,
			subject: subject,
			call: call
		});
	}

	/**
	 * Record `literalSide` of the equality `test` when it is a kind literal and `subjectSide` reads a kind or a constructor name;
	 * the walk asks both orders, and no operand is both a literal and a read of a kind.
	 */
	private static function compared(
		test: QueryNode, subjectSide: QueryNode, literalSide: QueryNode, scan: FileScan, out: Array<Site>
	): Void {
		final literal: QueryNode = peeled(literalSide, scan.seams);
		final kind: Null<String> = kindOf(literal, scan);
		if (kind == null) return;
		switch provenance(subjectSide, scan) {
			case NodeKind:
				final message: String = '\'$kind\' names a node kind compared with a node\'s $KIND_FIELD: ask the vocabulary owner for it';
				site(literal, SiteForm.Compared, [kind], message, test, subjectSide, null, out);
			case ConstructorName:
				final message: String = '\'$kind'
					+ '\' names a grammar constructor compared with a reflective constructor name: match the constructor in a typed switch';
				site(literal, SiteForm.Constructor, [kind], message, null, null, null, out);
			case Unrelated:
		}
	}

	private static function casePattern(pattern: QueryNode, reads: Provenance, scan: FileScan, out: Array<Site>): Void {
		final inner: QueryNode = peeled(pattern, scan.seams);
		if (inner.kind == scan.seams.orPatternKind) {
			for (alternative in inner.children) casePattern(alternative, reads, scan, out);
			return;
		}
		final kind: Null<String> = kindOf(inner, scan);
		if (kind == null) return;
		if (reads == Provenance.ConstructorName)
			site(
				inner, SiteForm.Constructor, [kind],
				'case \'$kind'
				+ '\' names a grammar constructor in a switch on a reflective constructor name: match the constructor in a typed switch',
				null, null, null, out
			)
		else
			site(
				inner, SiteForm.Case, [kind],
				'case \'$kind\' names a node kind in a switch on a node\'s $KIND_FIELD: ask the vocabulary owner for it', null, null, null,
				out
			);
	}

	/** Record `array` when every element names a kind; `call` is the call it is the receiver of, `reads` what that call passes. */
	private static function listed(array: QueryNode, call: Null<QueryNode>, reads: Provenance, scan: FileScan, out: Array<Site>): Void {
		final kinds: Array<Null<String>> = array.children.map(c -> kindOf(c, scan));
		if (kinds.length == 0 || kinds.contains(null)) return;
		final spelled: Array<String> = [ for (k in kinds) if (k != null) k ];
		if (reads == Provenance.ConstructorName)
			site(
				array, SiteForm.Constructor, spelled,
				'this array spells grammar constructor names ('
				+ spelled.join(', ')
				+ ') against a reflective constructor name: match the constructors in a typed switch',
				null, null, null, out
			)
		else
			site(
				array, SiteForm.Listed, spelled,
				'this array spells node kinds (${spelled.join(', ')}) by name: ask the vocabulary owner for the set', null, null, call, out
			);
	}

	/** Every disjunction of the file that is a chain of equalities of one operand with kind literals, outermost first. */
	private static function chainsOf(scan: FileScan, sites: Array<Site>, purity: Null<PurityCtx>): Array<Chain> {
		final byTest: Map<String, Site> = [];
		for (s in sites) {
			final at: Null<Span> = s.test?.span;
			if (at != null) byTest[spanKey(at)] = s;
		}
		final out: Array<Chain> = [];
		if (purity != null) collectChains(scan.tree, null, byTest, scan, purity, out);
		return out;
	}

	private static function collectChains(
		node: QueryNode, parentKind: Null<String>, byTest: Map<String, Site>, scan: FileScan, purity: PurityCtx, out: Array<Chain>
	): Void {
		final orKind: Null<String> = scan.seams.orKind;
		final chain: Null<Chain> = orKind != null && node.kind == orKind && parentKind != orKind
			? chainOf(node, byTest, scan, purity) : null;
		if (chain != null) out.push(chain);
		for (c in node.children) collectChains(c, node.kind, byTest, scan, purity, out);
	}

	/**
	 * `node` as a chain when every disjunct is an `==` site on a kind, all of one operand spelled alike that runs no code
	 * (`PurityScan`), so evaluating it once in one membership test answers the same.
	 */
	private static function chainOf(node: QueryNode, byTest: Map<String, Site>, scan: FileScan, purity: PurityCtx): Null<Chain> {
		final disjuncts: Array<QueryNode> = [];
		flatten(node, scan.seams, disjuncts);
		final sites: Array<Site> = [];
		for (d in disjuncts) {
			final at: Null<Span> = d.span;
			final site: Null<Site> = at == null || d.kind != scan.seams.eqKind ? null : byTest[spanKey(at)];
			if (site == null) return null;
			sites.push(site);
		}
		final subject: Null<QueryNode> = sites[0].subject;
		if (subject == null || !PurityScan.isPure(subject, purity)) return null;
		for (s in sites) {
			final other: Null<QueryNode> = s.subject;
			if (other == null || !MemberKinds.sameSource(other, subject, scan.source)) return null;
		}
		return { node: node, subject: subject, sites: sites };
	}

	/** The disjuncts of a disjunction, parentheses peeled. */
	private static function flatten(node: QueryNode, seams: Seams, out: Array<QueryNode>): Void {
		final inner: QueryNode = peeled(node, seams);
		if (inner.kind == seams.orKind)
			for (c in inner.children) flatten(c, seams, out)
		else
			out.push(inner);
	}

	/** The chain as one call: the one set holding its kinds, through its one predicate, else through the membership method. */
	private static function chainEdit(
		chain: Chain, facts: KindOwners, scan: FileScan, build: Constructs, printer: TypeRefPrinter
	): Null<Planned> {
		final sets: Array<OwnerSet> = facts.setsHolding([ for (s in chain.sites) for (k in s.kinds) k ], false);
		final span: Null<Span> = chain.node.span;
		return sets.length != 1 || span == null ? null : membershipCall(sets[0], chain.subject, span, scan, build, printer);
	}

	/** `Owner.predicate(value)` when `set` has one predicate, else `Owner.SET.<membership>(value)`, replacing `span`. */
	private static function membershipCall(
		set: OwnerSet, value: QueryNode, span: Span, scan: FileScan, build: Constructs, printer: TypeRefPrinter
	): Null<Planned> {
		final membership: Null<String> = scan.seams.membership;
		final reference: Null<Built> = set.predicates.length == 1
			? ownerMember({ path: set.member.path, name: set.predicates[0] }, span.from, build, printer)
			: ownerMember(set.member, span.from, build, printer);
		final callee: Null<Built> = reference == null || set.predicates.length == 1 || membership == null
			? reference : build.qualified(reference, membership);
		final at: Null<Span> = value.span;
		final arg: Null<Built> = at == null ? null : build.copied(scan.source, at, ConstructKind.Expression);
		final call: Null<Built> = callee == null || arg == null ? null : build.call(callee, [arg]);
		return call == null ? null : { span: span, text: call.text, path: set.member.path };
	}

	/** The one constant holding the compared literal's kind, else a decline. */
	private static function constantEdit(
		site: Site, v: Violation, facts: KindOwners, caseSeams: CaseValueSeams, scan: FileScan, build: Constructs, printer: TypeRefPrinter
	): Null<Planned> {
		final key: Null<String> = CaseValueKey.of(site.node.kind, scan.source.substring(site.span.from, site.span.to), caseSeams);
		final held: Array<OwnerMember> = key == null ? [] : facts.constantsHolding(key);
		if (held.length != 1) {
			v.declineReason = DECLINE_NO_CONSTANT;
			return null;
		}
		final reference: Null<Built> = ownerMember(held[0], site.span.from, build, printer);
		return reference == null ? null : { span: site.span, text: reference.text, path: held[0].path };
	}

	/**
	 * An array receiver of a read-only array method holding exactly one set's kinds becomes the set (in the same order, but
	 * for the membership test), or the predicate call when the method is the membership test and the set has one predicate.
	 * Any other array is declined: a value of its own would share the owner's array.
	 */
	private static function listEdit(
		site: Site, v: Violation, facts: KindOwners, scan: FileScan, build: Constructs, printer: TypeRefPrinter
	): Null<Planned> {
		final call: Null<QueryNode> = site.call;
		final method: Null<String> = call?.children[0].name;
		final membership: Bool = method != null && method == scan.seams.membership;
		final callSpan: Null<Span> = call?.span;
		if (call != null && callSpan != null && membership && call.children.length == 2) {
			final tested: Array<OwnerSet> = facts.setsHolding(site.kinds, false).filter(set -> set.predicates.length == 1);
			final edit: Null<Planned> = tested.length == 1
				? membershipCall(tested[0], call.children[1], callSpan, scan, build, printer) : null;
			if (edit != null) return edit;
		}
		final readOnly: Bool = method != null && scan.seams.readOnlyArrayMethods.contains(method);
		final sets: Array<OwnerSet> = readOnly ? facts.setsHolding(site.kinds, !membership) : [];
		if (sets.length != 1) {
			v.declineReason = readOnly || facts.setsHolding(site.kinds, false).length == 0 ? DECLINE_NO_SET : DECLINE_SHARED;
			return null;
		}
		final reference: Null<Built> = ownerMember(sets[0].member, site.span.from, build, printer);
		return reference == null ? null : { span: site.span, text: reference.text, path: sets[0].member.path };
	}

	/** `Owner.member`, the owner spelled as the file can name it at `at`. */
	private static function ownerMember(member: OwnerMember, at: Int, build: Constructs, printer: TypeRefPrinter): Null<Built> {
		final owner: Null<Built> = build.typeRef(printer.printTypeExpr(member.path, at));
		return owner == null ? null : build.qualified(owner, member.name);
	}

	private static function spanKey(span: Span): String {
		return '${span.from}:${span.to}';
	}

	/** Every `case` pattern of a switch on a kind or a constructor name, its `children` the subject and then the branches. */
	private static function switchPatterns(children: Array<QueryNode>, reads: Provenance, scan: FileScan, out: Array<Site>): Void {
		for (branch in children)
			if (branch.kind == scan.seams.caseBranchKind)
				for (pattern in branch.children)
					if (pattern.kind == scan.seams.casePatternKind)
						for (p in pattern.children) casePattern(p, reads, scan, out);
	}

	/**
	 * A call whose receiver is an array literal: the array is judged here, with the call, so the walk does not judge it again;
	 * one kind alone is a list of kinds only when an argument reads a kind or a constructor name (`['X'].contains(n.kind)`).
	 */
	private static function listReceiver(call: QueryNode, scan: FileScan, out: Array<Site>): Void {
		final callee: QueryNode = call.children[0];
		final receiver: Null<QueryNode> = callee.kind == scan.seams.fieldAccessKind ? callee.children[0] : null;
		if (receiver == null || receiver.kind != scan.seams.arrayKind) return;
		scan.claimed.push(receiver);
		var reads: Provenance = Provenance.Unrelated;
		for (arg in call.children.slice(1)) if (reads == Provenance.Unrelated) reads = provenance(arg, scan);
		if (reads != Provenance.Unrelated || receiver.children.length >= MIN_LISTED) listed(receiver, call, reads, scan, out);
	}

	/** Whether `written` is the annotation of the binding `receiver` names in this file: a type read in this file's own scope. */
	private static function annotatedHere(receiver: QueryNode, written: String, typing: ReceiverTyping): Bool {
		final from: Null<Int> = TypeResolver.identBindingFrom(receiver, typing.root, typing.shape);
		return from != null && typing.chain.declaredTypeSources[from] == written;
	}

	/**
	 * Whether the head of `written`, a type typing read in some file's scope, names in every indexed file whose declarations
	 * write its simple name what it names here (`TypeRefIndex.readsAlikeFromEach`): only such a file can have handed the
	 * spelling over, so an alias import there of another declaration, or a name that binds nothing there, declines. The scan's
	 * `reads` keeps each answer for the file, its `writers` the writing files of each name for the run.
	 */
	private static function nameMeansOne(index: SymbolIndex, written: String, scan: FileScan): Bool {
		final known: Null<Bool> = scan.reads[written];
		if (known != null) return known;
		final head: Null<String> = switch scan.seams.plugin.typeSyntax(written)?.shape {
			case Nominal(path, _): path;
			case _: null;
		};
		var one: Bool = false;
		if (head != null) {
			final name: String = SourceText.lastSegment(head);
			var writers: Null<Array<FileInfo>> = scan.writers[name];
			if (writers == null) {
				writers = index.allFiles().filter(fi -> writesType(fi, name, scan.seams.plugin));
				scan.writers[name] = writers;
			}
			one = index.refs.readsAlikeFromEach(head, writers, scan.file, [], scan.seams.plugin.typeSyntax);
		}
		scan.reads[written] = one;
		return one;
	}

	/**
	 * Whether a declaration of `fi` writes the type name `name`: in a member's type, a return or parameter of any signature a
	 * call may select, an alias target or an underlying type — the written types typing may read in that file.
	 */
	private static function writesType(fi: FileInfo, name: String, plugin: GrammarPlugin): Bool {
		return fi.types.exists(t -> {
			final texts: Array<Null<String>> = [t.aliasTargetWritten, t.underlyingRaw];
			for (m in t.members) {
				texts.push(m.typeSource);
				for (s in m.signatures) {
					texts.push(s.returnSource);
					for (p in s.params) texts.push(p.type);
				}
			}
			texts.exists(text -> text != null && text.indexOf(name) != -1 && namesType(text, name, plugin));
		});
	}

	/** Whether the written type `text` names the type `name` anywhere in it; a text the grammar cannot read may. */
	private static function namesType(text: String, name: String, plugin: GrammarPlugin): Bool {
		final syntax: Null<TypeSyntax> = plugin.typeSyntax(text);
		return syntax == null || syntax.descendants().exists(s -> switch s.shape {
			case Nominal(path, _): SourceText.lastSegment(path) == name;
			case _: false;
		});
	}

}
