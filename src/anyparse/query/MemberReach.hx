package anyparse.query;

import anyparse.core.PhaseTimings;
import anyparse.ds.Set;
import anyparse.query.CallGraph.CallEdge;
import anyparse.query.CallGraph.EdgeKind;
import anyparse.query.CallGraph.FnDeclaration;
import anyparse.query.CallGraph.FnNode;
import anyparse.query.CallGraph.SplicedSite;
import anyparse.query.CallGraph.UnresolvedAccess;
import anyparse.query.CallGraph.UnresolvedCall;
import anyparse.query.CallGraphFacts.QualifiedRead;
import anyparse.query.CompilerFacts.FactNode;
import anyparse.query.CompilerFacts.FactPos;
import anyparse.query.CompilerFacts.FieldDeclFact;
import anyparse.query.CompilerFacts.FieldFact;
import anyparse.query.CompilerFacts.NativeFact;
import anyparse.query.FactsTypeTree;
import anyparse.query.FactsView.ExternCalls;
import anyparse.query.FactsView.FactsSource;
import anyparse.query.FactsView.TruthSites;
import anyparse.query.GrammarPlugin.RefShape;
import anyparse.query.ImplicitSites.ImplicitSite;
import anyparse.query.ImplicitSites.SiteFamily;
import anyparse.query.MemberTouchScan.FreshContext;
import anyparse.query.MemberTouchScan.MemberTouches;
import anyparse.query.MemberTouchScan.Occurrence;
import anyparse.query.MemberTouchScan.OwnMethods;
import anyparse.query.NativeSiteReach.NativeHands;
import anyparse.query.NativeSiteReach.NativeVerdict;
import anyparse.query.ReachAdmission.Admission;
import anyparse.query.ReachGraph.OwnedId;
import anyparse.query.ReachGraph.ReflectedMembers;
import anyparse.query.ReachHazards.ReachHazard;
import anyparse.query.ReachLiveness.ReachBuilds;
import anyparse.query.ReachLiveness.ReachConfiguration;
import anyparse.query.SymbolIndex.FileInfo;
import anyparse.query.SymbolIndex.MemberInfo;
import anyparse.query.ValueCarriers.CarryRelation;
import anyparse.runtime.Span;

using anyparse.util.Arrays;
using anyparse.util.Groups;
using Lambda;

/**
 * What the question asks the reached code to do to the member. `Mutate` is a
 * write, or a change to the object the member holds through ANY alias of it.
 */
enum ReachAccess {
	Read;
	Write;
	Mutate;
}

/**
 * Where execution starts: the invocations at `sites` in `file` (a call, a `new`, a property access whose
 * accessor runs code), or everything a `Region` of `file` runs — its calls, constructors, accessors and the
 * lambdas it creates, plus its own direct touches of the member.
 */
enum ReachEntry {
	Calls(file: String, sites: Array<QueryNode>);
	Region(file: String, span: Span);
}

/** One hop of a `Reached` path: an edge of the call graph, or a site the walk admitted through a blind channel (`kind` says which). */
typedef ReachStep = {
	var from: String;
	var to: String;
	var kind: String;
	var file: String;
	var span: Null<Span>;
}

/**
 * An array one `return` hands out that nothing else holds: `value`, the expression that builds it, and `local`, the
 * declaration it was returned through, when the `return` names one.
 */
typedef FreshReturn = { final value: QueryNode; final local: Null<QueryNode>; }

/** Why `Proven` could not be reached although no path to the member was found either. Every variant names where it was met. */
enum ReachUnknown {

	/** A file the member's touchers or the reached code may live in did not parse. */
	SkipParse(file: String);

	/** A conditional-compilation region the parser kept raw sits on the path or spells the member. */
	OpaqueCond(file: String, span: Span);

	/** A build macro can rewrite a type on the path, or the member's owner. */
	Reification(file: String, span: Null<Span>);

	/** Reached code switches the typer off. */
	Untyped(file: String, span: Span);

	/** A reached call names a target no indexed type declares. */
	UnresolvedDispatch(file: String, span: Null<Span>, what: String);

	/** Reached code reflects on a member whose name it computes. */
	DynamicName(file: String, span: Span);

	/**
	 * The member's value is shared: it flows out of the member or arrives
	 * from elsewhere, so an alias may be changed by code that never names it.
	 */
	Escape(file: String, span: Span);

	/** A value shared at `shared` of `file` meets code at `culprit` of `culpritFile` that may change it through another name. */
	Aliased(file: String, shared: Span, culpritFile: String, culprit: Span);

	/**
	 * A value shared at `shared` of `file` meets the library code `member` (a graph node id, `Type.name`) the walk cannot
	 * read — no declaration of it the index holds, or its type's files do not load — which may change it through another name.
	 */
	AliasedUnread(file: String, shared: Span, member: String);

	/** Reached code hands text to the target language. */
	NativeCode(file: String, span: Span);

	/** Reached code holds a construct the grammar does not declare modelled (`ExecutionShape.modelledKinds`). */
	Unmodelled(file: String, span: Span, kind: String);

	/**
	 * A type on the path shares its simple name with another declaration, so its members are
	 * not provably its own. Under the truth a declaration in a file no build read is none,
	 * declarations of the one type the builds typed are that type (`FactsView.soleType`), and
	 * a call whose fact names the type it calls enters that type's member alone
	 * (`CallGraphFacts.qualify`), as does an implicit-call site whose facts name its operands'
	 * types (`ReachGraph.ownedIdsAt`): the name stays shared only where the walk enters it by
	 * an edge or an admission no fact names an owner of — the syntax's, a dispatch's, one of a
	 * value of any type. The member's own owner is the type the fact of the question's read
	 * names (`MemberRef.site`, `FactsView.pinnedOwner`).
	 */
	Ambiguous(typeName: String);

	/** The run does not hold every file a toucher could live in. */
	OutOfScope(what: String);

	/** The walk into library code grew past its bound. */
	Budget(what: String);

}

/** The answer: no reached code can do the asked thing to the member, a path that does, or the first blind spot that stops a proof. */
enum ReachResult {
	Proven;
	Reached(path: Array<ReachStep>);
	Unknown(reason: ReachUnknown);
}

/**
 * What `MemberReach.freshOnlyReads` found: code that writes nothing but objects it built, with every member of shared state
 * it may read, or the first site where it may write anything else or the walk cannot see — `file` a path or a facts table
 * key, `what` one line saying which.
 */
enum FreshOnlyAnswer {
	Confined(reads: Array<SharedRead>);
	Unconfined(file: String, span: Null<Span>, what: String);
}

/**
 * A member of shared state code may read: the graph's simple name of its declaring type, its name, and whether its value is
 * inert (`LibraryCalls.inertType`) — a string, number or boolean, which only a write of the member itself can change.
 */
typedef SharedRead = { final owner: String; final name: String; final inert: Bool; }

/**
 * A member by its declaring owner's simple name and its own name — and, optionally, a read of it at `site` in the entry's
 * file, by which the compiler facts may name which of several types sharing that simple name declares it
 * (`FactsView.pinnedOwner`).
 */
typedef MemberRef = {

	var owner: String;
	var name: String;

	@:optional
	var site: Null<Span>;

}

/** What an external target of the implicit walk turns out to be. */
private enum ImplicitTarget {
	Harmless;
	Opaque;
	Body(node: FnNode);
}

/**
 * What the entry runs, as graph facts. `region` is set for a `Region` entry, whose own touches count too.
 * What `MemberTouchScan.scan` was asked of the member: the walk asks it again of a node it makes (`MemberReach.qualifiedNode`).
 */
private typedef TouchQuestion = {
	final name: String;
	final declaring: String;
	final access: ReachAccess;
	final owns: OwnMethods;
}

private typedef Seeds = {
	var file: String;
	var region: Null<Span>;
	var edges: Array<CallEdge>;
	var unresolved: Array<UnresolvedCall>;
	var access: Array<UnresolvedAccess>;
}

/**
 * A site that admits functions the graph cannot name: those called `names`, the value channel (`values`), the
 * constructors, the implicitly-called functions no syntax narrows (`always`) and those the implicit-call sites
 * `implicit` may run — re-applied whenever the graph grew.
 */
private typedef AdmissionSite = {

	var from: String;
	var file: String;
	var span: Null<Span>;
	var kind: String;
	var names: Array<String>;
	var values: Bool;
	var constructors: Bool;
	var always: Bool;
	var implicit: Array<ImplicitSite>;

	/** Every function the admission closure holds: code that reaches members by a name it computes. */
	@:optional
	var all: Bool;

	/** These functions: the members of an object handed to code that reaches them by name. */
	@:optional
	var ids: Array<String>;

	/** These functions, each the member of the typed type it names: the methods of an object reflection reaches by name. */
	@:optional
	var owned: Array<OwnedId>;

	/**
	 * The facts type of the value an unresolved call calls, where the facts give it: of the functions used as values
	 * (`values`), only those a value of it may be (`FunctionValueTypes`).
	 */
	@:optional
	var called: Null<String>;

	/** With `called`, for a site the facts place in its function's own code: the range of the expression whose value is called. */
	@:optional
	var calledAt: Null<FactPos>;

	/**
	 * For a call of a `dynamic` method the facts name (`pack.Type.field`): of the functions used as values (`values`), only
	 * those stored into it, where the facts say which (`FunctionValueTypes.storedIn`).
	 */
	@:optional
	var stored: Null<String>;

	/** Whether the target code admitted may write the member by its name: a blind spot (`MemberReach.externSite`). */
	@:optional
	var blind: Bool;

}

/** The names code reads members by (`MemberReach.reflectedNames`), and the graph's size it was read at. */
private typedef ReflectedNames = {
	final names: Map<String, Bool>;
	var any: Bool;
	final files: Int;
	final accesses: Int;
}

/**
 * "May the code this entry runs read / write / mutate member M?" — one analysis with three answers, for
 * every check whose fix is sound only when nothing it cannot see reaches M.
 *
 * TOUCHERS are the functions that access M BY BINDING (a bare `M` that is not a local, `this.M`, `obj.M`
 * whose receiver resolves to a type M's declaration belongs to, or does not resolve at all). For `Mutate`
 * a toucher also changes the object M holds (`M.push`, `M[i] = v`), and a read that lets M's value go
 * anywhere else — an argument, a store, a `return` — or an assignment of a value that was not freshly
 * built, is an ESCAPE: an alias exists that code which never names M can change.
 *
 * `Proven` is POSITIVE: the entry and every body the walk reaches — each declaration a graph node folds, one per branch
 * of a conditional region (`CallGraph.declarationsOf`), and every field initializer a construction runs — pass
 * `ReachHazards`' whitelist of modelled node kinds, and every way the graph shows them running code was followed. The walk goes forward
 * over calls, constructors, overrides, accessors and function values, and grows the graph into library
 * files only when it reaches a target declared there. Code the graph cannot follow is admitted through
 * channels: an unresolved call (a function value, a Dynamic or untyped receiver, a body-less extern) may run
 * any function used as a value or overriding a library method, a call through an unknown receiver any
 * function of the same name, and ANY code any function the language calls implicitly — an operator,
 * conversion, index, string conversion, iteration, literal construction; every admission is narrowed to the
 * functions that can themselves reach a toucher, and re-run whenever the graph grew. Where the compiler facts are
 * the truth, code read through them runs an implicitly-called member without a call the graph holds only at a
 * string conversion — a thrown value is one — or an iteration, so a channel that can run no code read by its syntax
 * admits only those (`ReachAdmission.runsSyntaxRead`, `ReachGraph.typedImplicitIds`). Reflection by a literal name is a hand-off
 * it follows, and so, under the truth, is one by a computed name on an object the facts type as an instance of a class or
 * interface, which runs only the methods of the types it may be (`ReachGraph.reflectedMembers`) and is a blind spot only where
 * one of them carries the member; any other by a computed name, native code — under the truth only one whose text is
 * computed or names the member, or that reaches an object carrying it (`NativeSiteReach`), any other admitting what it may enter the
 * program through: the function values and the members by name of what it is handed, and what the classes its text names hold; under the
 * truth a call of an extern admits the same, read off what each caller hands it — untyped code, a raw conditional region, an unmodelled
 * construct, a build macro, an ambiguous type name or an unparsed file is `Unknown` — a build macro, where the compiler facts
 * are the truth (`FactsView.truth`), only when they show the code it made of a type is not the text (`ReachGraph.rewrittenBy`);
 * what they show a method it made or placed elsewhere touching is found all the same (`CallGraphFacts.adopt`). Under the
 * truth a call whose fact names which of the types sharing a name it calls enters that one's member alone — its
 * declarations, facts, touches and build macros (`qualifiedNode`) — and so does a member a string conversion or an
 * iteration the facts typed admits, of each type a value of the operand's type may be (`ReachGraph.ownedIdsAt`): the name
 * is ambiguous only where no fact says. A node every declaration of which lies in code no configured build compiles
 * runs nothing (`ReachLiveness.live`), however the walk came to it.
 */
@:nullSafety(Strict) final class MemberReach {

	/** How many library files the walk may add to the graph before it gives up on a proof, by default. */
	public static inline final MAX_LIBRARY_FILES: Int = 600;

	/** How many graph nodes the walk may visit before it gives up on a proof, by default. */
	public static inline final MAX_VISITED: Int = 60000;

	/** How deep a chain of calls handing a fresh value on (`freshCall`) is followed before the value counts as shared. */
	private static inline final MAX_FRESH_DEPTH: Int = 4;

	/** The step kind of a constructor the walk admitted through reflective instantiation. */
	private static final REFLECTIVE_CONSTRUCTOR: String = 'reflective constructor';

	/** The admissions of target code by target code (`AdmissionSite.kind`): what it hands on, it was handed (`admitTarget`). */
	private static final TARGET_ADMISSIONS: Array<String> = ['extern', 'native'];

	/**
	 * A typed variable's kind (`FieldDeclFact.kind`) read straight from its storage (`readStraight`): a `default` or `null`
	 * read, and a write that is a field write, a setter call, or none.
	 */
	private static final STRAIGHT_PROPERTY: EReg = ~/^var\((default|null),(default|null|never|ctor|call)\)$/;

	private final _projectSources: Map<String, String> = [];

	/** This analysis's visited-node cap. */
	private final _maxVisited: Int;

	private final _plugin: GrammarPlugin;
	private final _shape: RefShape;
	private final _index: SymbolIndex;
	private final _project: Array<{ file: String, source: String }>;
	private final _scopeKnown: Bool;
	private final _hazards: ReachHazards;
	private final _touches: MemberTouchScan;

	/** The call graph and its on-demand growth into the library. */
	private final _g: ReachGraph;

	/** What every part of the analysis reads the project through. */
	private final _scope: ReachProject;

	/** Which functions code the graph cannot follow may enter. */
	private final _admission: ReachAdmission;

	/** Which code the configured builds may compile: the rest is never walked. */
	private final _live: ReachLiveness;

	/** Whether a value of one type may carry another type's member: the one relation every part of the analysis asks. */
	private final _carriers: ValueCarriers;

	/** The types whose instances may have left the type system, which `_carriers` adds to every value's. */
	private final _escapes: ValueEscapes;

	/** What a native site may do to a member under the truth (`nativeVerdict`), built on first need. */
	private var _nativeSites: Null<NativeSiteReach> = null;

	/** What code the graph holds reads by a name (`reflectedNames`), as of the files and accesses it held then. */
	private var _reflected: Null<ReflectedNames> = null;

	/** Which functions a call of a value of a type may run (`functionValues`), built on first need. */
	private var _functionValues: Null<FunctionValueTypes> = null;

	/** The code null guards keep from running (`guardedDead`), built on first need. */
	private var _guarded: Null<NullGuardedCode> = null;

	/** Builds the analysis under the run's configured builds (`escalation`), or answers null when the run has none; dropped once called. */
	private var _configure: Null<() -> Null<MemberReach>> = null;

	/** The analysis `_configure` built, once a question escalated. */
	private var _configured: Null<MemberReach> = null;

	/** Set when the current question met a raw conditional region: the configured builds may decide it (`escalation`). */
	private var _metRawRegion: Bool = false;

	/**
	 * Set when the current question entered code read by its syntax rather than its compiler facts: a conversion or a
	 * field-name fallback may run there without a call the graph holds, so every such function is admitted. An admission of code the walk
	 * never enters sets it too, unless the facts are the truth and that code is all read through them (`ReachAdmission.runsSyntaxRead`).
	 */
	private var _syntaxEntered: Bool = false;

	/** What `_configure` was set to, for building the analysis under the builds again after a refresh it could not take. */
	private var _reconfigure: Null<() -> Null<MemberReach>> = null;

	/**
	 * Whether the run's compiler facts may be the truth under its builds (`FactsView.truth`): every question this analysis
	 * cannot prove is then asked under them (`escalation`), where the facts may prove it.
	 */
	private var _factsTruthAvailable: Bool = false;

	/**
	 * `project` is every file a toucher of a project member can live in; `index` resolves types over at
	 * least that and, when wider, over the libraries the walk may grow into. `scopeKnown` false means the
	 * project may hold files `project` does not, so only a fresh unshared local is ever `Proven`. `configurations`
	 * are the builds an answer must hold under: a conditional branch none of them compiles is not walked, and with
	 * none every branch is. `facts` reads the compiler's facts of the run's builds once the scope is built (`FactsView.over`):
	 * a function they describe whole is read through them (`FactsView`), every other one through its syntax; facts naming
	 * exactly `configurations` are the truth (`FactsView.of`), and then a project file no build read is out of `index` too
	 * (`ReachProject.readThrough`).
	 * `reflectiveClasses` are the globs the project declares a class made from an unreadable name to match
	 * (`ReachBuilds.reflectiveClasses`); null for any class. `reflectiveMethodHolders` are the globs it declares every
	 * class whose methods a read by an unreadable name may obtain as values to match (`ReachBuilds.reflectiveMethodHolders`);
	 * null for any class.
	 */
	public function new(
		plugin: GrammarPlugin, project: Array<{ file: String, source: String }>, index: SymbolIndex, scopeKnown: Bool,
		maxLibraryFiles: Int = MAX_LIBRARY_FILES, maxVisited: Int = MAX_VISITED, ?configurations: Array<ReachConfiguration>,
		?classpathComplete: () -> Bool, ?facts: FactsSource, ?reflectiveClasses: Array<String>, ?reflectiveMethodHolders: Array<String>
	) {
		_maxVisited = maxVisited;
		final cached: GrammarPlugin = plugin is CachingGrammarPlugin ? plugin : new CachingGrammarPlugin(plugin);
		_plugin = cached;
		_shape = _plugin.refShape();
		_project = project;
		_scopeKnown = scopeKnown;
		for (f in project) _projectSources[f.file] = f.source;
		_hazards = new ReachHazards(_plugin);
		final scope: ReachProject = new ReachProject(cached, index, project, reflectiveClasses, reflectiveMethodHolders);
		final live: ReachLiveness = new ReachLiveness(cached, configurations ?? []);
		_scope = scope;
		_live = live;
		// a touch in code no configured build compiles touches nothing; the project's current text decides
		// no answer about the classpath is the answer that some compiled code is outside the index
		var escapes: Null<ValueEscapes> = null;
		final carriers: ValueCarriers = new ValueCarriers(scope, classpathComplete ?? () -> false, () -> {
			final held: Null<ValueEscapes> = escapes;
			held?.escaped();
		}, configurations != null && configurations.length > 0);
		_carriers = carriers;
		_touches = new MemberTouchScan(scope, _hazards, carriers, (file, span) -> {
			final source: Null<String> = scope.sources[file];
			source == null || live.live(file, source, span);
		});
		// under the truth a project file no build runs declares nothing: the index the analysis reads leaves it out
		final view: Null<FactsView> = facts == null ? null : facts(scope, configurations);
		scope.readThrough(view);
		_index = scope.index;
		final reachGraph: ReachGraph = new ReachGraph(_scope, carriers, maxLibraryFiles);
		_g = reachGraph;
		// an inlined call of a method that runs no project code answers for what it spliced in, as any call of it does
		if (view != null) view.runsNoUserCode = (g, type, name) -> reachGraph.library.runsNoUserCode(g, type, name, true);
		_admission = new ReachAdmission(_scope, _g);
		final built: ValueEscapes = new ValueEscapes(scope, _g, _hazards, live, carriers, scopeKnown);
		escapes = built;
		_escapes = built;
		carriers.escapedIds = built.escapedIds;
		built.onRaw = () -> _metRawRegion = true;
		// a method code reads by a name off a value of no class is a function value the walk cannot follow
		_admission.obtainedUntyped = obtainedUntyped;
	}

	/** The call graph over the project, built on first demand and grown by the walk. */
	public inline function graph(): CallGraph {
		return _g.graph();
	}

	/**
	 * May the code `entry` runs do `access` to `member`? See the type doc. `member.owner` must be the
	 * type that declares the member or one that inherits it. A question that met a raw conditional region is
	 * asked again under the configured builds (`escalation`).
	 */
	public function mayReach(entry: ReachEntry, member: MemberRef, access: ReachAccess): ReachResult {
		startQuestion();
		final answer: ReachResult = PhaseTimings.measure('reach answer', answerReach.bind(entry, member, access));
		final configured: Null<MemberReach> = PhaseTimings.measure('reach escalation', escalation.bind(answer));
		return configured == null ? answer : configured.mayReach(entry, member, access);
	}

	/**
	 * The LOCAL-collection question: may the code in `region` change the object the local (or parameter) declared by
	 * `declaration` in `fn` holds? See `answerLocal`; a question that met a raw conditional region is asked again under
	 * the configured builds (`escalation`). `owns` names the container the local holds when the caller proved it is not
	 * an array (`answerLocal`); null keeps the array question.
	 */
	public function localMutation(file: String, fn: QueryNode, declaration: QueryNode, region: Span, ?owns: OwnMethods): ReachResult {
		startQuestion();
		final answer: ReachResult = answerLocal(file, fn, declaration, region, owns);
		final configured: Null<MemberReach> = escalation(answer);
		return configured == null ? answer : configured.localMutation(file, fn, declaration, region, owns);
	}

	/**
	 * May the code in `region` of `file` change the collection the identifier `name` read at `at`
	 * binds to? A local or a parameter takes `localMutation`, a field `mayReach` with a `Region` entry
	 * and `Mutate`, owned by the type enclosing `region`. A name that binds to nothing and that the enclosing
	 * type does not declare (an imported static, a module-level value) is not a member this can follow. `localOwns` is
	 * the container a LOCAL holds when the caller proved it a non-array one (`localMutation`); a field's container is
	 * read off its declaration (`memberOwnMethods`).
	 */
	public function mayMutateNamed(file: String, name: String, at: Span, region: Span, ?localOwns: OwnMethods): ReachResult {
		final tree: Null<QueryNode> = _g.treeOf(file);
		if (tree == null) return Unknown(SkipParse(file));
		final decl: Null<QueryNode> = TypeResolver.bindingNodeFrom(name, at, tree, _shape);
		final declSpan: Null<Span> = decl?.span;
		if (decl != null && declSpan != null && !(_shape.fieldDeclKinds ?? []).contains(decl.kind)) {
			final fn: Null<QueryNode> = enclosingFunctionNode(tree, declSpan);
			return fn == null ? Unknown(Escape(file, declSpan)) : localMutation(file, fn, decl, region, localOwns);
		}
		final owner: Null<String> = TypeResolver.enclosingTypeDeclAt(tree, region.from)?.name;
		if (owner == null) return Unknown(OutOfScope('`$name` belongs to no type the analysis can name'));
		final ownerName: String = owner;
		return graph().types.declaringTypeOf(ownerName, name) == null
			? Unknown(OutOfScope('`$name` is not a member of `$ownerName` or its supertypes — an import or a module-level value'))
			: mayReach(Region(file, region), { owner: ownerName, name: name, site: at }, Mutate);
	}

	/**
	 * The analysis whose compiler facts are the truth (`FactsView.truth`): this one, or the one under the run's configured
	 * builds (`escalation`), built on first need — or null when neither's are. A consumer whose proof must not rest on the
	 * syntax's reading asks every question of it there.
	 */
	public function underTruth(): Null<MemberReach> {
		if (_scope.facts?.truth == true) return this;
		if (!_factsTruthAvailable) return null;
		final configure: Null<() -> Null<MemberReach>> = _configure;
		if (configure != null) {
			_configure = null;
			_configured = configure();
		}
		final configured: Null<MemberReach> = _configured;
		return configured?._scope.facts?.truth == true ? configured : null;
	}

	/**
	 * What the code at `span` of `file`, and everything it runs, may READ of state it did not build — when it provably
	 * WRITES nothing but objects it built itself: `Confined` with those reads, else `Unconfined` naming the first site that
	 * may write anything else, or that the walk cannot see through. Asked only where the compiler facts are the truth
	 * (`FactsView.truth`, `underTruth`); anywhere else the answer is `Unconfined`.
	 *
	 * The walk follows what `reachedArrayChange` follows — every call, construction, override, accessor, function value and
	 * implicit call, into library bodies — and reads each body through its compiler facts, which it must have (a body the
	 * facts do not describe is `Unconfined`). A positive list of what passes:
	 *
	 * - a field WRITE only on `this` inside a constructor or the instance-field initializers of a class (a body every typed
	 *   piece of which is a class constructor, or the `<init>` node's initializers), spelled there as the bare name or
	 *   `this.name` (`MemberTouchScan.onSelf`) in the body's own text. Any constructor the walk enters builds an object the
	 *   entry's code allocated — a construction there, or the base half of one — so that `this` is fresh. A write anywhere
	 *   else, a method's own `this` included, is `Unconfined`: a method may run on an object other code holds.
	 * - a field READ of an instance or static member, recorded once as a `SharedRead` — unless it is such a fresh `this`.
	 *   A method read as a value, an enum constructor, and nothing else, reads no state; a structure's or a dynamic field is
	 *   `Unconfined`.
	 * - a library call only when it runs no user code and is no `ExecutionShape.statefulLibraryCalls` entry, or when its
	 *   library body passes the same list.
	 *
	 * Every hazard a body holds is `Unconfined` — target code, untyped code, a raw conditional region, an unmodelled
	 * construct, reflection, an array change on anything but a fresh local (`bodyChangesSharedArray`) — and so is an
	 * unresolved call or access, a build macro that may rewrite a body, a name several types share, and a walk past its bound.
	 * A read of a member a later write may change is the caller's to judge: `mayReach` answers whether other code writes it.
	 */
	public function freshOnlyReads(file: String, span: Span): FreshOnlyAnswer {
		final found: Null<FactsView> = _scope.facts;
		if (found == null || !found.truth) return Unconfined(file, span, 'the compiler facts are not the truth');
		final view: FactsView = found;
		startQuestion();
		_g.startQuestion();
		final idle: Null<ReachUnknown> = idleEntry(file);
		if (idle != null) return Unconfined(file, span, blindText(idle));
		final g: CallGraph = graph();
		final tree: Null<QueryNode> = _g.treeOf(file);
		if (tree == null) return Unconfined(file, span, '$file did not parse');
		final blind: Null<ReachUnknown> = entryRewritten(g, file, [span]) ?? view.blindIn(file, span, g);
		if (blind != null) return Unconfined(file, span, blindText(blind));
		for (h in hazardsOf(g, file, [span])) return Unconfined(h.file, h.hazard.span, 'code the walk cannot see through');
		// a file the run rewrote holds no facts any more (`CompilerFacts.invalidate`): nothing would say what the code reads
		if (!view.faceted(g, file, span)) return Unconfined(file, span, 'the compiler facts do not describe the code');
		final entryFacts: Null<Array<FieldFact>> = view.fieldsIn(g, file, span);
		if (entryFacts == null) return Unconfined(file, span, 'a fact of the code has no place');
		final reads: Array<SharedRead> = [];
		for (f in entryFacts) {
			final why: Null<FreshOnlyAnswer> = sharedAccess(f, false, reads);
			if (why != null) return why;
		}
		final seeds: Seeds = seedsOf(g, Region(file, span));
		if (seeds.unresolved.length > 0 || seeds.access.length > 0) return Unconfined(file, span, 'a call no graph edge resolves');
		final entryNode: Null<FnNode> = g.node(g.functionAt(file, span.from) ?? '');
		return freshOnlyWalk(g, file, tree, span, seeds.edges, entryNode, reads);
	}

	/** One line saying why `result` is not `Proven`, with `file:line` positions; empty for `Proven`. */
	public function explain(result: ReachResult): String {
		return switch result {
			case Proven: '';
			case Reached(path): 'a call can reach code that changes it: ${pathText(path)}';
			case Unknown(reason): blindText(reason);
		};
	}

	/**
	 * What each `return` of the function at `span` of `file` hands out, when nothing else holds any of it; null when some
	 * `return` hands out a value something may keep, when there is no value `return`, or when the function holds code the
	 * analysis is blind to. The one answer to "does this function hand its caller a value only the caller holds". A call of
	 * a project function is followed only when the run holds its whole project; one whose overrides only the builds can rule
	 * out is asked again under them (`escalation`).
	 */
	public function freshReturns(file: String, span: Span): Null<Array<FreshReturn>> {
		startQuestion();
		final answer: Null<Array<FreshReturn>> = freshReturnsAt(file, span, 0);
		return answer != null || !(_metRawRegion || _carriers.metIncomplete)
			? answer : escalation(Unknown(OutOfScope('only the builds say which code a call runs')))?.freshReturns(file, span);
	}

	/**
	 * The return type, as written, of the one project or library function the call `call` of `file` runs (`soleTarget`); null
	 * when it runs no such one, or one written with no return type.
	 */
	public function declaredReturnOf(file: String, call: QueryNode): Null<String> {
		final at: Null<Span> = call.span;
		final target: Null<FnNode> = at == null ? null : soleTarget(file, at);
		final type: Null<String> = target?.typeName;
		final name: Null<String> = target?.name;
		return type == null || name == null ? null : graph().types.memberOnChain(type, name)?.returnSource;
	}

	/**
	 * The analysis a question this one could not prove is asked again under — the configured builds' (`_configure`),
	 * built on first need — or null. Only a question that met a raw conditional region, or whose answer rested on the
	 * classpath (`ValueCarriers.metIncomplete`), escalates: the builds decide which branches any of them compiles and
	 * which library code they compile at all, and learning them costs a compile per configuration, so every other
	 * question keeps this analysis's answer, which holds under every build since it walks every branch. With compiler
	 * facts (`_factsTruthAvailable`) every unproved question escalates: under the builds the facts may be the truth. A
	 * proved one does too, and takes that analysis's answer when its facts ARE the truth (`FactsView.truth`): the facts see
	 * what this reading cannot — a static member imported under another name, a body or a member a build macro made, a
	 * method a reflective value obtains — so the truth answers every question it can.
	 */
	private function escalation(answer: ReachResult): Null<MemberReach> {
		final builds: Bool = _metRawRegion || _carriers.metIncomplete || answer.match(Unknown(OpaqueCond(_, _)));
		final proven: Bool = answer == Proven;
		if (proven ? !_factsTruthAvailable : !(builds || _factsTruthAvailable)) return null;
		final configure: Null<() -> Null<MemberReach>> = _configure;
		if (configure != null) {
			_configure = null;
			_configured = configure();
		}
		final configured: Null<MemberReach> = _configured;
		return proven && configured?._scope.facts?.truth != true ? null : configured;
	}

	/** `mayReach` under this analysis alone. */
	private function answerReach(entry: ReachEntry, member: MemberRef, access: ReachAccess): ReachResult {
		_g.startQuestion();
		final entryFile: String = switch entry {
			case Region(f, _), Calls(f, _): f;
		};
		final idle: Null<ReachUnknown> = idleEntry(entryFile);
		if (idle != null) return Unknown(idle);
		final g: CallGraph = graph();
		final seeds: Seeds = seedsOf(g, entry);
		final declaring: String = g.types.declaringTypeOf(member.owner, member.name) ?? member.owner;
		final owns: OwnMethods = memberOwnMethods(g, declaring, member.name);
		final scan: MemberTouches = _touches.scan(g, member.name, declaring, access, owns, seeds.file, seeds.region);
		if (scan.inRegion != null) return Reached([scan.inRegion]);
		if (!_scopeKnown)
			return Unknown(
				OutOfScope('the run declared no project roots that all matched, so a toucher may live in a file it did not read')
			);
		// declarations of the one type the builds typed, a copy per build, are that type (`FactsView.soleType`); of several
		// types, the owner is the one the compiler resolved the member's read at the question's site on (`FactsView.pinnedOwner`)
		final shared: Bool = g.types.declarationCount(declaring) > 1 && _scope.facts?.soleType(declaring) == null;
		final site: Null<Span> = member.site;
		final pinned: Null<String> = shared && site != null ? _scope.facts?.pinnedOwner(g, entryFile, site, declaring, member.name) : null;
		if (shared && pinned == null) return Unknown(Ambiguous(declaring));
		final ownerFile: Null<String> = ownerFileOf(declaring, pinned);
		if (ownerFile == null)
			return Unknown(OutOfScope('`$declaring` is not declared in the project, so library code may name `${member.name}`'));
		final built: Null<ReachUnknown> = storageHidden(g, entry, entryFile, member, declaring, ownerFile, pinned);
		if (built != null) return Unknown(built);
		if (access == Mutate && scan.escapes.length > 0) {
			final aliased: Null<ReachUnknown> = sharedMemberChange(g, entry, scan.escapes[0], memberIsArray(g, declaring, member.name));
			if (aliased != null) return Unknown(aliased);
		}
		final marked: Null<ReachUnknown> = enterEntry(g, entry);
		if (marked != null) return Unknown(marked);
		final question: TouchQuestion = {
			name: member.name,
			declaring: declaring,
			access: access,
			owns: owns
		};
		return walk(g, seeds, entryHazards(g, entry), entrySites(g, entry), scan, member, question);
	}

	/**
	 * Why the member `declaring.name` is not the storage `answerReach` walks to, declared in `ownerFile` — on the owner the
	 * compiler `pinned`, when one is: a property accessor stands between its readers and the storage, or a macro rewrote
	 * the owner or the entry's code. Null when neither holds.
	 */
	private function storageHidden(
		g: CallGraph, entry: ReachEntry, entryFile: String, member: MemberRef, declaring: String, ownerFile: String, pinned: Null<String>
	): Null<ReachUnknown> {
		final info: Null<MemberInfo> = g.types.memberOnChain(declaring, member.name);
		if (info != null && (info.hasGetter || info.hasSetter) && !readStraight(declaring, member.name))
			return UnresolvedDispatch(
				ownerFile, null, '`${member.name}` is a property whose accessor stands between the reader and the storage'
			);
		final rewritten: Null<ReachUnknown> = pinned == null ? _g.rewrittenBy(declaring) : _g.rewrittenAs(g, ownerFile, declaring, pinned);
		return rewritten ?? entryRewritten(g, entryFile, entrySpans(entry));
	}

	/**
	 * The project file declaring `declaring`, the member's owner: the index's one declaration site of the name
	 * (`ReachProject.siteOf`) — or, for the one of several types of that name the compiler facts pin (`pinned`,
	 * `FactsView.pinnedOwner`), a file declaring that type, when every one of them is a project file. Null otherwise.
	 */
	private function ownerFileOf(declaring: String, pinned: Null<String>): Null<String> {
		final facts: Null<FactsView> = _scope.facts;
		if (pinned == null || facts == null) {
			final site: Null<String> = _scope.siteOf(declaring)?.file;
			return site != null && _projectSources.exists(site) ? site : null;
		}
		final homes: Array<String> = facts.ownerFiles(declaring, pinned);
		return homes.length > 0 && homes.foreach(f -> _projectSources.exists(f)) ? homes[0] : null;
	}

	/**
	 * The LOCAL-collection question: may the code in `region` change the object the local (or parameter)
	 * declared by `declaration` in `fn` holds, under this analysis alone? Target-language code, untyped code, a raw conditional region or
	 * an unmodelled construct in `fn` from the declaration on refuses at once — any of them can name a local.
	 * Then `Proven` without the graph when the local has a FRESH initializer and nothing up to the last point
	 * the region can run lets the value escape (no argument, store, reassignment or closure capture; a `return` ends the call):
	 * no other code holds a reference. A shared value — a parameter, an escaped local — is `Proven` only when
	 * the run declares its whole project and the region runs nothing that could change it: every array change
	 * there must be confined to a fresh local of `fn`, and nothing the region runs — a function it calls, constructs
	 * or reads a property through, or one the language calls implicitly — may change any array other than a fresh
	 * local of its own (`reachedArrayChange`). Which array such code changes is not asked: an array handed to library
	 * code, the receiver of a built-in array method included, leaves the type system (`ValueEscapes`), and then an array
	 * of any element type may be this one.
	 */
	private function answerLocal(file: String, fn: QueryNode, declaration: QueryNode, region: Span, owns: Null<OwnMethods>): ReachResult {
		_g.startQuestion();
		final idle: Null<ReachUnknown> = idleEntry(file);
		if (idle != null) return Unknown(idle);
		final tree: Null<QueryNode> = _g.treeOf(file);
		final source: Null<String> = _projectSources[file];
		final declSpan: Null<Span> = declaration.span;
		final name: Null<String> = declaration.name;
		if (tree == null || source == null) return Unknown(SkipParse(file));
		if (declSpan == null || name == null) return Unknown(OutOfScope('the declaration of the collection carries no span'));
		final rebuilt: Null<ReachUnknown> = entryRewritten(graph(), file, [region]);
		if (rebuilt != null) return Unknown(rebuilt);
		final rerun: Span = new Span(declSpan.from, _touches.rerunEnd(fn, region));
		final blind: Null<ReachUnknown> = firstBlind(file, liveHazards(file, tree, source, rerun)) ?? _scope.facts?.blindIn(file, rerun);
		if (blind != null) return Unknown(blind);
		// a container named by the caller is changed by its own name in the region too, where an array question's rule
		// has already refused every mention but an element read
		final direct: Null<Span> = owns == null ? null : _touches.localTouch(fn, name, declSpan.from, region, owns);
		if (direct != null) {
			final step: ReachStep = {
				from: 'entry',
				to: declaration.name ?? '',
				kind: 'touch',
				file: file,
				span: direct
			};
			return Reached([step]);
		}
		final root: QueryNode = tree;
		final text: String = source;
		final context: FreshContext = {
			file: file,
			tree: root,
			source: text,
			call: freshCall.bind(file, root, _, 0)
		};
		final escape: Null<Span> = _touches.localEscape(context, fn, declaration, name, region, owns);
		if (escape == null) return Proven;
		// what follows asks how an ARRAY shared through another name is changed, which says nothing of another container
		if (owns != null) return Unknown(Escape(file, escape));
		if (!_scopeKnown)
			return Unknown(OutOfScope(
				'the run declared no project roots that all matched, so a function called implicitly may live in a file it did not read'
			));
		final shared: Span = escape;
		// a project file that did not parse may hold a function the language calls implicitly
		final g: CallGraph = graph();
		for (skipped in g.skippedFiles) if (_projectSources.exists(skipped)) return Unknown(SkipParse(skipped));
		final callees: Array<CallEdge> = [];
		final culprit: Null<Span> = regionCulprit(file, tree, source, fn, region, callees);
		if (culprit != null) return Unknown(Aliased(file, shared, file, culprit));
		final change: Null<ReachUnknown> = reachedArrayChange(g, file, tree, region, callees, shared);
		return change == null ? Proven : Unknown(change);
	}

	/**
	 * Whether the call `call` of `file` returns an object nothing else holds, so a local initialised by it starts
	 * unshared: the call runs exactly one function (`soleTarget`), whose text answers for it (`answersByText`) and whose
	 * every `return` hands out a fresh value (`returnsFresh`). The run must hold its whole project, every file of it
	 * parsed: a file it does not read may declare an override the graph cannot see. `depth` bounds a chain of such calls.
	 */
	private function freshCall(file: String, tree: QueryNode, call: QueryNode, depth: Int): Bool {
		if (listedFreshCall(file, tree, call)) return true;
		final at: Null<Span> = call.span;
		if (at == null || depth >= MAX_FRESH_DEPTH || !_scopeKnown) return false;
		if (graph().skippedFiles.exists(f -> _projectSources.exists(f))) return false;
		final target: Null<FnNode> = soleTarget(file, at);
		return target != null && answersByText(target) && returnsFresh(target, depth);
	}

	/**
	 * The one function the call site `at` of `file` runs: every edge the graph records there is a plain `Call` to it — no
	 * override reachable by dispatch, no function value, no unresolved reading of the site. Null otherwise.
	 */
	private function soleTarget(file: String, at: Span): Null<FnNode> {
		final g: CallGraph = graph();
		final from: Null<String> = g.functionAt(file, at.from);
		if (from == null) return null;
		final sited: Array<CallEdge> = [ for (e in g.outEdges(from)) if (e.file == file && sameSpan(e.span, at)) e ];
		// a faceted body records the site twice, its syntax's edge and its facts', both to the one function
		return if (sited.length == 0 || !sited.foreach(e -> e.kind == Call && e.to == sited[0].to))
			null
		else if (g.unresolved.exists(u -> u.file == file && sameSpan(u.span, at)))
			null
		else
			g.node(sited[0].to);
	}

	/**
	 * Whether the text of `target` is what runs: a project function with a body, not `dynamic`, declared once and outside
	 * any conditional region in a type named once — the one declaration the graph node stands for (`CallGraph.declarationsOf`)
	 * — whose every subtype the builds compile is known (`subtypesKnown`) and none of which the index or the compiler facts
	 * see overriding it — and, under a build macro, a compiled body the facts show is its text (`FactsProvenance.bodyIsSource`).
	 */
	private function answersByText(target: FnNode): Bool {
		final type: Null<String> = target.typeName;
		final name: Null<String> = target.name;
		if (type == null || name == null || target.isExternal || target.isBodyless || target.isDynamic) return false;
		final g: CallGraph = graph();
		return _projectSources.exists(target.file)
			&& g.types.declarationCount(type) == 1
			&& declaredOnce(target.file, type, name)
			&& g.declarationsOf(target.id).length == 1
			&& _carriers.subtypesKnown(type)
			&& !(g.virtualTargets(type, name).length > 0)
			&& !overriddenInFacts(g, type, name)
			&& (_g.rewrittenBy(type) == null || _scope.provenance()?.bodyIsSource(g, target) == true);
	}

	/**
	 * Whether the type `type` of `file` declares `name` exactly once and outside any conditional region: a graph node
	 * folds every declaration of a name into the first one's body, so a twin in another branch, or an overload, would go
	 * unread.
	 */
	private function declaredOnce(file: String, type: String, name: String): Bool {
		final members: Array<MemberInfo> = [
			for (t in _index.fileInfo(file)?.types ?? []) if (t.name == type) for (m in t.members) if (m.name == name) m
		];
		return members.length == 1 && !members[0].guarded;
	}

	/** Whether the compiler facts know a subtype of any typed type the graph calls `type` that overrides `name`. */
	private function overriddenInFacts(g: CallGraph, type: String, name: String): Bool {
		final view: Null<FactsView> = _scope.facts;
		return view != null && (view.bySimpleName()[type] ?? []).exists(id -> view.overrides(g, id, name).length > 0);
	}

	/**
	 * Whether every `return` of the project function `target` hands out a fresh value (`freshReturnsAt`).
	 */
	private function returnsFresh(target: FnNode, depth: Int): Bool {
		final span: Null<Span> = target.span;
		return span != null && freshReturnsAt(target.file, span, depth) != null;
	}

	/** The value `return`s of the function `fn`, outside the functions and lambdas nested in it: those return their own. */
	private function valueReturns(fn: QueryNode): Array<QueryNode> {
		final returnKinds: Array<String> = _shape.valueReturnKinds ?? [];
		final nested: Array<String> = ShapeVocab.functionLikeKinds(_shape);
		final out: Array<QueryNode> = [];
		function collect(node: QueryNode): Void {
			for (c in node.children) if (!nested.contains(c.kind)) {
				if (returnKinds.contains(c.kind)) out.push(c);
				collect(c);
			}
		}
		collect(fn);
		return out;
	}

	/**
	 * What `value`, a value a `return` of the function `fn` (at `fnSpan`) hands out, is built by when nothing else holds it:
	 * itself when `isFresh` accepts it — a further call through `ctx.call` included — or the initializer of a local of `fn`
	 * whose initializer is fresh and which nothing lets go before that `return` reads it (`MemberTouchScan.localEscape`).
	 * Null otherwise.
	 */
	private function freshValue(value: QueryNode, ctx: FreshContext, fn: QueryNode, fnSpan: Span): Null<FreshReturn> {
		if (_touches.isFresh(value, ctx)) return { value: value, local: null };
		final local: Null<String> = value.kind == _shape.identKind ? value.name : null;
		final at: Null<Span> = value.span;
		if (local == null || at == null) return null;
		final decl: Null<QueryNode> = TypeResolver.bindingNodeFrom(local, at, ctx.tree, _shape);
		final init: Null<QueryNode> = decl == null ? null : CtorFieldFold.declInitializer(decl, _shape);
		if (decl == null || init == null || !within(decl.span, fnSpan)) return null;
		final escape: Null<Span> = _touches.localEscape(ctx, fn, decl, local, new Span(at.from, at.from));
		return escape == null ? { value: BoolExprShape.unwrapParens(init, _shape.parenKind), local: decl } : null;
	}

	/** The innermost function or lambda node of `tree` whose span contains `span`. */
	private function enclosingFunctionNode(tree: QueryNode, span: Span): Null<QueryNode> {
		final kinds: Array<String> = ShapeVocab.functionLikeKinds(_shape);
		var found: Null<QueryNode> = null;
		function walk(node: QueryNode): Void {
			final s: Null<Span> = node.span;
			if (s != null && (span.from < s.from || span.to > s.to)) return;
			if (s != null && kinds.contains(node.kind)) found = node;
			for (c in node.children) walk(c);
		}
		walk(tree);
		return found;
	}

	/** One line naming a blind spot and where it was met. */
	private function blindText(reason: ReachUnknown): String {
		return switch reason {
			case SkipParse(file): '$file did not parse';
			case OpaqueCond(file, span): 'an unparsed conditional region at ${at(file, span)}';
			case Reification(file, span): 'a build macro can rewrite code at ${at(file, span)}';
			case Untyped(file, span): 'untyped code at ${at(file, span)}';
			case UnresolvedDispatch(file, span, what): '$what (${at(file, span)})';
			case DynamicName(file, span): 'a member named at run time at ${at(file, span)}';
			case Escape(file, span): 'its value is shared at ${at(file, span)}';
			case Aliased(file, shared, culpritFile, culprit):
				'its value is shared at ${at(file, shared)} and code at ${at(culpritFile, culprit)} may change it';
			case AliasedUnread(file, shared, member):
				'its value is shared at ${at(file, shared)} and library code `$member` the walk cannot read may change it';
			case NativeCode(file, span): 'target-language code at ${at(file, span)}';
			case Unmodelled(file, span, kind): 'a `$kind` the analysis does not model at ${at(file, span)}';
			case Ambiguous(typeName): 'more than one type is named `$typeName`';
			case OutOfScope(what), Budget(what): what;
		};
	}

	/** `file:line` of `span`, `file` alone when the line cannot be read, or a note that the code has no file the run read. */
	private function at(file: String, span: Null<Span>): String {
		if (file == '') return 'library code the run did not read';
		// an escalated answer names code of the analysis under the builds
		final source: Null<String> = _projectSources[file] ?? _g.sourceOf(file) ?? _index.sourceOf(file) ?? _configured?.sourceAt(file);
		if (span == null || source == null) return file;
		var line: Int = 1;
		for (i in 0...span.from) if (source.fastCodeAt(i) == '\n'.code) line++;
		return '$file:$line';
	}

	private function pathText(path: Array<ReachStep>): String {
		if (path.length == 0) return '';
		final names: Array<String> = [path[0].from];
		for (step in path) if (step.from != step.to) names.push(step.to);
		final last: ReachStep = path[path.length - 1];
		return '${names.join(' -> ')} (${at(last.file, last.span)})';
	}

	// -- entry ------------------------------------------------------------------------------------

	/**
	 * The graph facts the entry starts from: the edges, unresolved calls
	 * and accesses at its sites, and the region its own touches are read in —
	 * with, where the facts are the truth, those of a faceted body meeting it that
	 * have no site of their own and may run there (`splicedInto`, `splicedAt`).
	 */
	private function seedsOf(g: CallGraph, entry: ReachEntry): Seeds {
		return switch entry {
			case Region(file, span):
				seedsWhere(
					g, file, span, s -> s != null && s.from >= span.from && s.to <= span.to && isLive(g, file, s),
					splicedInto(g, file, [span]), [span]
				);
			case Calls(file, sites):
				final starts: Array<Int> = [ for (s in sites) if (s.span != null) s.span.from ];
				final spans: Array<Span> = [ for (s in sites) if (s.span != null) s.span ];
				seedsWhere(
					g, file, null, s -> s != null && starts.contains(s.from) && isLive(g, file, s), splicedInto(g, file, spans), spans
				);
		};
	}

	/**
	 * The faceted nodes of `file` meeting one of `spans`, when the facts are the truth (`FactsView.truth`): what an inlined
	 * body spliced into one of them runs, it runs at a site of it no range names (`CallGraphFacts.siteOf`), which may lie
	 * in `spans`. Empty otherwise: such a body is read by its syntax.
	 */
	private function splicedInto(g: CallGraph, file: String, spans: Array<Span>): Array<String> {
		final facts: Null<CallGraphFacts> = g.facts;
		if (_scope.facts?.truth != true || facts == null) return [];
		final key: String = CallGraphNames.normalizePath(file);
		// every declaration the node folds is its code: a range meeting any of them may run what its facts filed off it
		return [
			for (id in facts.faceted.keys())
				if (
					g.declarationsOf(id).exists(
						d -> CallGraphNames.normalizePath(d.file) == key && spans.exists(s -> d.span.from < s.to && s.from < d.span.to)
					)
				)
					id
		];
	}

	/**
	 * Whether the member `name` of `declaring` holds an array: its declaration types it one, or — an unannotated
	 * `var items = []` included, which the index cannot type — the facts, being the truth (`FactsView.truth`), type it one
	 * in every build: each typed type standing for `declaring` declares it, and every type a build gave it is the array type.
	 */
	private function memberOwnMethods(g: CallGraph, declaring: String, name: String): OwnMethods {
		return if (memberIsArray(g, declaring, name))
			MemberTouchScan.arrayMethods(_shape)
		else if (memberIsMap(g, declaring, name))
			MemberTouchScan.mapMethods(_shape)
		else
			{ reads: [], changes: [] };
	}

	/**
	 * Whether the member `name` of `declaring` is DECLARED one of the built-in maps (`ExecutionShape.mapTypeNames`) under
	 * a name no project type rebinds: only the standard map's own methods are the ones the lists name. Unlike
	 * `memberIsArray` an unannotated member is none, so each method call on it stays a change and an escape.
	 */
	private function memberIsMap(g: CallGraph, declaring: String, name: String): Bool {
		final typeSource: Null<String> = g.types.memberOnChain(declaring, name)?.typeSource;
		final outer: Null<String> = typeSource == null ? null : NominalTypes.outerPathOf(typeSource, [], _plugin.typeSyntax);
		if (outer == null || !(_shape.execution?.mapTypeNames ?? []).contains(SourceText.lastSegment(outer))) return false;
		// the tables key a type by its simple name, so any declaration of the owner's may be the one writing the member
		final owner: Null<String> = g.types.declaringTypeOf(declaring, name);
		return owner != null && !_index.refs.declaringPaths(owner).exists(NominalTypes.shadowedByNonStdType.bind(_index, outer, _));
	}

	private function memberIsArray(g: CallGraph, declaring: String, name: String): Bool {
		final arrays: Array<String> = _shape.arrayTypeNames ?? [];
		final typeSource: Null<String> = g.types.memberOnChain(declaring, name)?.typeSource;
		final outer: Null<String> = typeSource == null ? null : NominalTypes.outerNominalOf(typeSource, _plugin.typeSyntax);
		if (outer != null && arrays.contains(outer)) return true;
		final fields: Null<Array<FieldDeclFact>> = typedFields(declaring, name);
		return fields != null && fields.foreach(f -> f.types.foreach(t -> arrays.contains(outerTypeName(t))));
	}

	/**
	 * Whether the facts, being the truth (`FactsView.truth`), say every build reads the property `name` of `declaring`
	 * straight from its storage: each typed type standing for `declaring` declares it with a `default` or `null` read — a
	 * physical field, read by a field access — and a write that is a field write, never, or a setter call. A setter then
	 * stands between a writer and the storage only as a call the facts name, whose body writes the storage by a field
	 * access (`MemberTouchScan.typedAccesses`). A getter decides what a reader sees whatever the storage holds, so a
	 * property with one is never read straight, `@:isVar` or not.
	 */
	private function readStraight(declaring: String, name: String): Bool {
		final fields: Null<Array<FieldDeclFact>> = typedFields(declaring, name);
		// every kind a build gave it: a property one build declares with an accessor is read through it there
		return fields != null && fields.foreach(f -> f.kinds.foreach(k -> STRAIGHT_PROPERTY.match(k)));
	}

	/**
	 * The declarations of the member `name` by every typed type standing for `declaring` (`FactsView.bySimpleName`), when
	 * the facts are the truth and each of them declares it; null otherwise.
	 */
	private function typedFields(declaring: String, name: String): Null<Array<FieldDeclFact>> {
		final view: Null<FactsView> = _scope.facts;
		if (view == null || !view.truth) return null;
		final ids: Array<String> = view.bySimpleName()[declaring] ?? [];
		final out: Array<FieldDeclFact> = [];
		for (id in ids) {
			final declared: Null<FieldDeclFact> = view.type(id)?.fields.find(f -> f.name == name);
			if (declared == null) return null;
			out.push(declared);
		}
		return out.length == 0 ? null : out;
	}

	/**
	 * Why a question about code of `file` has no answer here, or null: the file runs in no build (`ReachProject.runsInNoBuild`),
	 * so the graph holds none of it and whatever it calls is never walked — the code runs nowhere a proof would hold.
	 */
	private function idleEntry(file: String): Null<ReachUnknown> {
		return _scope.runsInNoBuild(file) ? OutOfScope('`$file` is compiled by no build the list names') : null;
	}

	/** The hazards inside the entry itself — the whole region, or each call site's own subtree. */
	private function entryHazards(g: CallGraph, entry: ReachEntry): Array<{ file: String, hazard: ReachHazard }> {
		return switch entry {
			case Region(file, span): hazardsOf(g, file, [span]);
			case Calls(file, sites): hazardsOf(g, file, [ for (s in sites) if (s.span != null) s.span ]);
		};
	}

	/**
	 * Under the truth (`FactsView.truth`), the site of the build macro that made the code of a type holding one of `spans`
	 * of `file` other than its text (`ReachGraph.rewrittenBy`), or null: an entry is text, which may be none of what the
	 * builds compiled there. A name several types share is asked as the one `file` declares (`ReachGraph.rewrittenAs`), when
	 * the builds typed it (`FactsView.typedIn`). Without the truth, null: the walk asks every build macro of the code it
	 * enters, the entry's among it only as the member's owner.
	 */
	private function entryRewritten(g: CallGraph, file: String, spans: Array<Span>): Null<ReachUnknown> {
		final tree: Null<QueryNode> = _g.treeOf(file);
		final facts: Null<FactsView> = _scope.facts;
		if (facts == null || !facts.truth || tree == null) return null;
		for (span in spans) {
			final type: Null<String> = TypeResolver.enclosingTypeDeclAt(tree, span.from)?.name;
			if (type == null) continue;
			final own: Null<String> = g.types.declarationCount(type) > 1 ? facts.typedIn(file, type) : null;
			final built: Null<ReachUnknown> = own == null ? _g.rewrittenBy(type) : _g.rewrittenAs(g, file, type, own);
			if (built != null) return built;
		}
		return null;
	}

	/** Record the code of the body `node` as entered (`ReachGraph.enter`); true when that widened what was. */
	private function enterBody(g: CallGraph, node: FnNode): Bool {
		var widened: Bool = false;
		for (d in bodySpans(g, node) ?? []) if (_g.enter(g, d.file, d.span, node.typeName)) widened = true;
		return widened;
	}

	/**
	 * Record the entry's own code as entered: the region, or each call site; and answer the compiler-facts mark on it that
	 * makes any answer about it Unknown (`FactsView.blindIn`), or null.
	 */
	private function enterEntry(g: CallGraph, entry: ReachEntry): Null<ReachUnknown> {
		final file: String = switch entry {
			case Region(f, _), Calls(f, _): f;
		};
		final spans: Array<Span> = entrySpans(entry);
		final tree: Null<QueryNode> = g.treeOf(file);
		var marked: Null<ReachUnknown> = null;
		for (span in spans) {
			_g.enter(g, file, span, tree == null ? null : TypeResolver.enclosingTypeDeclAt(tree, span.from)?.name);
			marked = marked ?? _scope.facts?.blindIn(file, span, g);
		}
		return marked;
	}

	/**
	 * The hazards of `tree` (the text of `file` is `source`) inside `span` that some configuration may compile
	 * (`ReachLiveness`): one inside a branch no configuration takes is skipped, and a raw conditional region only
	 * counts when code some configuration compiles is left in it.
	 */
	private function liveHazards(file: String, tree: QueryNode, source: String, span: Span): Array<ReachHazard> {
		final out: Array<ReachHazard> = [
			for (h in _hazards.hazardsIn(file, tree, source, span))
				if (
					_live.live(file, source, h.span)
					&& (h.kind != Opaque || _live.holdsLiveCode(file, source, h.span))
					&& !guardedDead(file, tree, h.span)
				)
					h
		];
		if (out.exists(h -> h.kind == Opaque)) _metRawRegion = true;
		return out;
	}

	/** Whether code at `span` of `file` may be compiled by some configuration. */
	private function isLive(g: CallGraph, file: String, span: Null<Span>): Bool {
		final source: Null<String> = g.sourceOf(file) ?? _projectSources[file];
		return source == null || (_live.live(file, source, span) && !guardedDead(file, g.treeOf(file), span));
	}

	/** Whether code at `span` of `file` lies in a branch a null guard keeps from running, under the truth (`NullGuardedCode`). */
	private function guardedDead(file: String, tree: Null<QueryNode>, span: Null<Span>): Bool {
		final held: Null<FactsView> = _scope.facts;
		if (held == null || !held.truth) return false;
		final view: FactsView = held;
		final made: NullGuardedCode = _guarded
			?? new NullGuardedCode(view, _scope, _escapes.escapedIds, _escapes.parameterBindings, () -> _g.methodValues(view));
		_guarded = made;
		return made.dead(file, tree, span);
	}

	/** The edges out of node `id` that run code — lexical containment aside — at a site some configuration compiles. */
	private function liveEdges(g: CallGraph, id: String): Array<CallEdge> {
		return [ for (e in g.outEdges(id)) if (e.kind != Contains && isLive(g, e.file, e.span)) e ];
	}

	private function liveUnresolved(g: CallGraph, id: String): Array<UnresolvedCall> {
		return [ for (u in _g.unresolvedFrom(g, id)) if (isLive(g, u.file, u.span)) u ];
	}

	private function liveAccess(g: CallGraph, id: String): Array<UnresolvedAccess> {
		return [ for (a in _g.accessFrom(g, id)) if (isLive(g, a.file, a.span)) a ];
	}

	/** The implicit-call sites inside the entry itself — the whole region, or each call site's own subtree. */
	private function entrySites(g: CallGraph, entry: ReachEntry): Array<ImplicitSite> {
		return switch entry {
			case Region(file, span): sitesOf(g, file, [span]);
			case Calls(file, sites): sitesOf(g, file, [ for (s in sites) if (s.span != null) s.span ]);
		};
	}

	/**
	 * The implicit-call sites of the code at `spans` of `file`: its compiler facts' where they replace its syntax
	 * (`FactsView.sitesIn`), else its syntax's — which marks the question as having entered code read by its syntax.
	 */
	private function sitesOf(g: CallGraph, file: String, spans: Array<Span>, ?node: String): Array<ImplicitSite> {
		final read: Null<{ tree: QueryNode, source: String }> = readOf(g, file);
		if (read == null) return [];
		final out: Array<ImplicitSite> = [];
		for (span in spans) {
			final typed: Null<Array<ImplicitSite>> = _scope.facts?.sitesIn(g, file, span, node);
			if (typed != null) {
				for (at in typed) out.push(at);
				continue;
			}
			_syntaxEntered = true;
			// a conversion where a value lands is made only by a build converting there: under the truth, one the list names
			final facts: Null<FactsView> = _scope.facts;
			final landings: Bool = facts == null || !facts.truth || facts.unchecked().convertsSomewhere();
			for (at in _g.sites.sitesIn(file, read.tree, read.source, span)) {
				final made: Bool = landings || at.landing != true;
				if (made && _live.live(file, read.source, at.span)) out.push(at);
			}
		}
		return out;
	}

	/**
	 * The implicit-call sites of the code `declared` spans (`bodySpans`), each read in its own file (`sitesOf`) — as the
	 * node `node` reads it, when given.
	 */
	private function declaredSites(g: CallGraph, declared: Array<Occurrence>, ?node: String): Array<ImplicitSite> {
		return [ for (d in declared) for (at in sitesOf(g, d.file, [d.span], node)) at ];
	}

	/**
	 * The hazards of the code at `spans` of `file` some configuration may compile (`liveHazards`), read off its syntax —
	 * or, where its compiler facts are the truth, off them wherever they record what a hazard stands for (`FactsView.truthSites`,
	 * `ReachHazards.underTruth`) — as the node `node` reads it, when given (`FactsView.faceted`).
	 */
	private function hazardsOf(
		g: CallGraph, file: String, spans: Array<Span>, ?node: String
	): Array<{ file: String, hazard: ReachHazard }> {
		final read: Null<{ tree: QueryNode, source: String }> = readOf(g, file);
		if (read == null) return [];
		final out: Array<{ file: String, hazard: ReachHazard }> = [];
		for (span in spans) {
			final syntactic: Array<ReachHazard> = liveHazards(file, read.tree, read.source, span);
			final sites: Null<TruthSites> = _scope.facts?.truthSites(g, file, span, node);
			// a fact of this file's own code a null guard keeps from running is none (`guardedDead`)
			final key: Null<String> = _scope.facts?.keyOf(file);
			inline function kept(at: FactPos): Bool {
				return at.file != key || !guardedDead(file, read.tree, at.span);
			}
			final typed: Null<TruthSites> = sites == null
				? null
				: {
					natives: [ for (n in sites.natives) if (kept(n.at)) n ],
					reflection: [ for (r in sites.reflection) if (kept(r.at)) r ]
				};
			final hazards: Array<ReachHazard> = typed == null ? syntactic : _hazards.underTruth(syntactic, typed, read.tree);
			for (h in hazards) out.push({ file: file, hazard: h });
		}
		return out;
	}

	/**
	 * The first site in `region` that may change a SHARED collection by itself: a reflective access, an array change on a
	 * receiver that is not a fresh unshared local of `fn`, a function value handed on, or an unresolved call or access
	 * other than a built-in array method on such a fresh local. Every other resolved invocation — of project code, or of
	 * library code that is not a method of the built-in array type calling no function argument
	 * (`ExecutionShape.nonMutatingArrayMethods`, or a mutating one on such a fresh local) or a
	 * `ExecutionShape.pureLibraryCalls` target — goes to `callees`, whose code `reachedArrayChange` walks. Null when the
	 * region itself holds no such site.
	 */
	private function regionCulprit(
		file: String, tree: QueryNode, source: String, fn: QueryNode, region: Span, callees: Array<CallEdge>
	): Null<Span> {
		final ctx: FreshContext = MemberTouchScan.contextOf(file, tree, source);
		for (h in liveHazards(file, tree, source, region)) switch h.kind {
			case ArrayChange:
				if (!receiverIsFreshLocal(ctx, fn, h.node, region)) return h.span;
			case _:
				return h.span;
		}
		final calls: Array<QueryNode> = _hazards.callsIn(tree, region);
		final g: CallGraph = graph();
		final seeds: Seeds = seedsOf(g, Region(file, region));
		for (u in seeds.unresolved) if (!onFreshLocalArray(ctx, fn, u, calls, region)) return u.span ?? region;
		if (seeds.access.length > 0) return seeds.access[0].span ?? region;
		for (e in seeds.edges) {
			// a function value the region hands on may be run by whatever receives it, whenever it does
			final target: Null<FnNode> = g.node(e.to);
			if (target == null || e.kind == Ref) return e.span ?? region;
			final call: Null<QueryNode> = calls.find(c -> c.span?.from == e.span?.from);
			// code a body spliced in is asked where that body is written
			final benign: Bool = e.spliced == null ? benignCall(g, ctx, fn, target, call, region) : benignWhereWritten(g, e);
			if (!target.isExternal || !benign) callees.push(e);
		}
		return null;
	}

	/**
	 * Whether the unresolved call `u` is an array method on a fresh unshared local of `fn` — an unannotated
	 * `final out = [];` leaves the graph no type to resolve `out.push` with, but a fresh local holds a new array.
	 */
	private function onFreshLocalArray(ctx: FreshContext, fn: QueryNode, u: UnresolvedCall, calls: Array<QueryNode>, region: Span): Bool {
		final method: Null<String> = switch u.reason {
			case UnresolvedReceiver(m): m;
			case _: null;
		};
		if (method == null) return false;
		final arrayMethod: Bool = (_shape.execution?.nonMutatingArrayMethods ?? []).contains(method)
			|| (_shape.execution?.mutatingArrayMethods ?? []).contains(method);
		final call: Null<QueryNode> = calls.find(c -> c.span?.from == u.span?.from);
		return arrayMethod && call != null && receiverIsFreshLocal(ctx, fn, call, region);
	}

	/** Whether a call of the external `target` (at `call`) cannot change a collection some other code shares. */
	private function benignCall(g: CallGraph, ctx: FreshContext, fn: QueryNode, target: FnNode, call: Null<QueryNode>, region: Span): Bool {
		final type: Null<String> = target.typeName;
		final name: Null<String> = target.name;
		if (type == null || name == null) return false;
		if (_g.library.isPureLibrary(g, type, name, call?.children.slice(1))) return true;
		if (!(_shape.arrayTypeNames ?? []).contains(type) || _g.library.callsItsArgument(g, type, name)) return false;
		// a method returning a string converts the elements to one (`join`), and an element's `toString` may run anything
		if (g.types.memberOnChain(type, name)?.returnNominal == _g.library.stringTypeName()) return false;
		if ((_shape.execution?.nonMutatingArrayMethods ?? []).contains(name)) return true;
		if (!(_shape.execution?.mutatingArrayMethods ?? []).contains(name) || call == null) return false;
		return receiverIsFreshLocal(ctx, fn, call, region);
	}

	/**
	 * Whether the receiver the call or element write `site` acts on is a local of `fn` with a fresh initializer
	 * that never escapes before the region can run again — no other code can hold it.
	 */
	private function receiverIsFreshLocal(ctx: FreshContext, fn: QueryNode, site: QueryNode, region: Span): Bool {
		if (site.children.length == 0) return false;
		final head: QueryNode = site.children[0];
		final receiver: Null<QueryNode> = head.children.length > 0 ? head.children[0] : null;
		final ident: Null<QueryNode> = receiver == null ? null : BoolExprShape.unwrapParens(receiver, _shape.parenKind);
		final name: Null<String> = ident?.name;
		final span: Null<Span> = ident?.span;
		if (ident == null || name == null || span == null || ident.kind != _shape.identKind) return false;
		final decl: Null<QueryNode> = TypeResolver.bindingNodeFrom(name, span, ctx.tree, _shape);
		final fnSpan: Null<Span> = fn.span;
		return decl != null && fnSpan != null && within(decl.span, fnSpan) && _touches.localEscape(ctx, fn, decl, name, region) == null;
	}

	/**
	 * Why the value shared at `shared` of `file` may be changed by code the region runs — where that code can change ANY
	 * array, or the library code it cannot read — or null when none can: the invocations `callees` resolved for it
	 * (`regionCulprit`) and every function the language may call IMPLICITLY from an operator, conversion, index, string
	 * conversion, iteration or literal construction it may spell. Walks what those functions reach — calls, overrides,
	 * accessors, function values, implicit calls — into library bodies as the main walk does; an array change on anything
	 * but a fresh unshared local of the function doing it, a blind spot, an unresolved site (a call of a `dynamic`
	 * function is one), a body a build macro may rewrite or an ambiguous type holds, and a body-less target
	 * that is not `ExecutionShape.pureLibraryCalls` all count as a change.
	 */
	private function reachedArrayChange(
		g: CallGraph, file: String, tree: QueryNode, region: Span, callees: Array<CallEdge>, shared: Span
	): Null<ReachUnknown> {
		final queue: Array<String> = [];
		final seen: Map<String, Bool> = [];
		final sites: Array<ImplicitSite> = sitesOf(g, file, [region]);
		function push(id: String): Void {
			if (seen.exists(id)) return;
			seen[id] = true;
			queue.push(id);
		}
		// entering more code may widen what a site admits (`ReachGraph.enter`), so every site is asked again then; the
		// functions no site narrows run only from code read by its syntax
		function admitAll(): Void {
			if (_syntaxEntered) for (id in _g.alwaysIds(g)) push(id);
			for (at in sites) for (id in _g.idsAt(g, at)) push(id);
		}
		// whether it widened anything does not matter: every site is asked right after
		_g.enter(g, file, region, TypeResolver.enclosingTypeDeclAt(tree, region.from)?.name); // noqa: unused-return-value
		admitAll();
		for (e in callees) {
			final unknown: Null<Occurrence> = followEdge(g, e, push);
			if (unknown != null) return Aliased(file, shared, unknown.file, unknown.span);
		}
		var qi: Int = 0;
		while (qi < queue.length) {
			if (qi >= _maxVisited) return Budget('the walk visited more than $_maxVisited functions');
			final id: String = queue[qi++];
			final found: Null<FnNode> = g.node(id);
			if (found == null) return AliasedUnread(file, shared, id);
			var node: FnNode = found;
			if (node.isExternal) {
				final target: ImplicitTarget = libraryBody(g, node, false);
				switch target {
					case Harmless:
						continue;
					case Opaque:
						return AliasedUnread(file, shared, id);
					case Body(body):
						node = body;
						// the placeholder upgraded in place IS this id; another declaration found for it may be seen already
						if (body.id != id && seen.exists(body.id)) continue;
						seen[body.id] = true;
				}
			}
			if (bodyNotItsSource(g, node)) return Aliased(file, shared, node.file, node.span ?? new Span(0, 0));
			final syntaxBefore: Bool = _syntaxEntered;
			final change: Null<Occurrence> = reachedChangeIn(g, node, push, sites);
			if (change != null) return Aliased(file, shared, change.file, change.span);
			if (enterBody(g, node) || _syntaxEntered != syntaxBefore) admitAll();
		}
		return null;
	}

	/**
	 * Where `reachedArrayChange`'s `node` may change an array other code holds, or null after queueing (`push`) what it
	 * runs and recording its implicit-call sites in `sites`: a body-less declaration dispatches to its implementations (an abstract's
	 * operator forwards to its underlying value) unless it is extern, whose code the walk cannot see, and a body
	 * counts its own array changes, blind spots and unresolved sites. A call of library code the region itself could
	 * make freely (`benignCall`: a pure call, a built-in array method on a fresh local of the body) is not followed.
	 */
	private function reachedChangeIn(g: CallGraph, node: FnNode, push: String -> Void, sites: Array<ImplicitSite>): Null<Occurrence> {
		final type: Null<String> = node.typeName;
		final name: Null<String> = node.name;
		final next: Array<String> = if (node.isBodyless) {
			if (type == null || name == null) return { file: node.file, span: node.span ?? new Span(0, 0) };
			final member: String = name;
			if (g.types.meta.isExtern(type) && !_g.library.externQuiet(g, type, member))
				return { file: node.file, span: node.span ?? new Span(0, 0) };
			g.virtualTargets(type, member);
		} else {
			final changed: Null<Occurrence> = bodyChangesSharedArray(g, node);
			if (changed != null) return changed;
			if (liveUnresolved(g, node.id).length > 0 || liveAccess(g, node.id).length > 0)
				return { file: node.file, span: node.span ?? new Span(0, 0) };
			// what the body runs implicitly runs too, in every declaration of it
			final bodySites: Array<ImplicitSite> = declaredSites(g, bodySpans(g, node) ?? []);
			for (at in bodySites) {
				sites.push(at);
				for (id in _g.idsAt(g, at)) push(id);
			}
			for (e in liveEdges(g, node.id)) if (!benignEdge(g, node, e)) {
				final unknown: Null<Occurrence> = followEdge(g, e, push);
				if (unknown != null) return unknown;
			}
			[];
		};
		for (id in next) push(id);
		return null;
	}

	/**
	 * Queue (`push`) the target of `e` and, for an instance dispatch, every override of it the graph holds once the
	 * library subtypes are read (`ReachGraph.loadOverrides`) — or answer the site when they cannot all be known.
	 */
	private function followEdge(g: CallGraph, e: CallEdge, push: String -> Void): Null<Occurrence> {
		push(e.to);
		final dispatch: Null<String> = e.dispatchType;
		final target: Null<String> = g.node(e.to)?.name;
		if (dispatch == null || target == null) return null;
		if (!_projectSources.exists(_scope.siteOf(dispatch)?.file ?? '') && _g.loadOverrides(g, dispatch, target) != null)
			return { file: e.file, span: e.span ?? new Span(0, 0) };
		for (v in g.virtualTargets(dispatch, target)) push(v);
		return null;
	}

	/**
	 * Whether the edge `e` out of the body `node` invokes library code that cannot change an array other code holds (`benignCall`).
	 * One the facts filed off a spliced body is asked where that body is written (`benignWhereWritten`).
	 */
	private function benignEdge(g: CallGraph, node: FnNode, e: CallEdge): Bool {
		if (e.spliced != null) return benignWhereWritten(g, e);
		final target: Null<FnNode> = g.node(e.to);
		final at: Null<Span> = e.span;
		final site: String = CallGraphNames.normalizePath(e.file);
		// the declaration of the node the edge's site lies in: its locals are the ones the call may hold fresh
		final body: Null<FnDeclaration> = at == null
			? null : g.declarationsOf(node.id).find(d -> CallGraphNames.normalizePath(d.file) == site && within(at, d.span));
		final tree: Null<QueryNode> = body == null ? null : g.treeOf(body.file);
		final source: Null<String> = body == null ? null : g.sourceOf(body.file);
		if (target == null || !target.isExternal || e.kind == Ref || tree == null || source == null || body == null || at == null)
			return false;
		final fn: Null<QueryNode> = enclosingFunctionNode(tree, body.span);
		final call: Null<QueryNode> = _hazards.callsIn(tree, at).find(c -> c.span?.from == at.from);
		return fn != null && benignCall(g, MemberTouchScan.contextOf(body.file, tree, source), fn, target, call, body.span);
	}

	/**
	 * Whether the edge `e`, which the facts filed off a body an inlined call spliced into its function, is benign in the
	 * method that body is written in (`SplicedSite.origin`), asked as that method's own edge at the code's own range: the
	 * spliced code is that method's text, so a receiver it holds fresh there is a fresh one each time it is spliced in.
	 * False when the graph holds no such method, or holds it in another file than the one the code lies in.
	 */
	private function benignWhereWritten(g: CallGraph, e: CallEdge): Bool {
		final origin: Null<{ node: String, file: String, span: Span }> = e.spliced?.origin;
		final written: Null<FnNode> = origin == null ? null : g.node(origin.node);
		if (origin == null || written == null) return false;
		final file: String = written.file;
		return _scope.facts?.keyOf(file) == origin.file && benignEdge(g, written, {
			from: written.id,
			to: e.to,
			kind: e.kind,
			via: e.via,
			file: written.file,
			span: origin.span,
			dispatchType: e.dispatchType,
			receiverField: e.receiverField
		});
	}

	/** Whether the code that runs for `node` may not be its source: a build macro may rewrite its type, or two types share the name. */
	private function bodyNotItsSource(g: CallGraph, node: FnNode): Bool {
		final type: Null<String> = node.typeName;
		return type != null && (sharedName(g, node) || _g.rewrittenBy(type) != null);
	}

	/**
	 * Whether `node` may be another type's member than the one its body is: its type's simple name has several
	 * declarations that are no copies of one type all folded into it (`ReachGraph.oneTypeEverywhere`), unless,
	 * where the facts are the truth, every one of them is the one type the builds typed
	 * (`FactsView.soleType`), only one type the builds typed declares a member so named (`FactsView.soleMember`), the
	 * node reads the name as one of them (`CallGraphFacts.qualify`), or it is code no call names by such a member — a
	 * nested function, a field-initializer run — read through its facts as theirs (`ownTypes`).
	 */
	private function sharedName(g: CallGraph, node: FnNode): Bool {
		final type: Null<String> = node.typeName;
		final name: Null<String> = node.name;
		if (type == null || g.types.declarationCount(type) <= 1 || g.facts?.qualified.exists(node.id) == true) return false;
		// copies of one type on several class paths, every one's code folded into the node, are no other type's
		if (_g.oneTypeEverywhere(g, node)) return false;
		final facts: Null<FactsView> = _scope.facts;
		return facts == null
			|| (facts.soleType(type) == null && (name == null || facts.soleMember(type, name) == null) && ownTypes(g, node) == null);
	}

	/**
	 * The typed types whose code `node` is, for a node no call names by a member another type of its name may declare, read
	 * through its facts, not its syntax (`CallGraphFacts.faceted`) — a syntax resolving a name several types share may have
	 * picked another's member: a function nested in a member, the one type its file pins (`FactsView.nestedOwner`); a
	 * field-initializer pseudo-node every initializer of which the facts read (`FactsView.faceted`), each typed type of its
	 * name (`FactsView.initializerOwners`), whose union is all it runs. Null otherwise.
	 */
	private function ownTypes(g: CallGraph, node: FnNode): Null<Array<String>> {
		final facts: Null<FactsView> = _scope.facts;
		final type: Null<String> = node.typeName;
		if (facts == null || type == null || g.facts?.faceted.exists(node.id) != true) return null;
		if (!FactsView.initializerNode(node)) {
			final nested: Null<String> = facts.nestedOwner(g, node);
			return nested == null ? null : [nested];
		}
		final spans: Null<Array<Occurrence>> = bodySpans(g, node);
		return spans == null || !spans.foreach(d -> facts.faceted(g, d.file, d.span, node.id)) ? null : facts.initializerOwners(type);
	}

	/**
	 * The site of the build macro that may have made the code of `node`, of the type `type`, other than its text
	 * (`ReachGraph.rewrittenBy`) — for a node whose code is one typed type's alone, of that type alone
	 * (`ReachGraph.rewrittenAs`): a node reading the name as one type's member (`CallGraphFacts.qualify`), or, of a name
	 * declared more than once, one the facts read as the one type every declaration is (`FactsView.soleType`) or as the
	 * one type declaring the member (`FactsView.soleMember`) — or, for a node whose code is each of several typed types'
	 * (`ownTypes`), of any of them — or null.
	 */
	private function rewrittenAt(g: CallGraph, node: FnNode, type: String): Null<ReachUnknown> {
		final read: Null<QualifiedRead> = g.facts?.qualified[node.id];
		final name: Null<String> = node.name;
		final facts: Null<FactsView> = _scope.facts;
		final sole: Null<String> = facts == null || g.types.declarationCount(type) <= 1
			? null : facts.soleType(type) ?? (name == null ? null : facts.soleMember(type, name));
		final owner: Null<String> = read?.owner ?? sole;
		if (owner != null) return _g.rewrittenAs(g, node.file, type, owner);
		final own: Null<Array<String>> = g.types.declarationCount(type) <= 1 ? null : ownTypes(g, node);
		return own == null ? _g.rewrittenBy(type) : own.findMap(o -> _g.rewrittenAs(g, node.file, type, o));
	}

	/**
	 * Whether a fact naming the owner of the target `id` may tell which of the types sharing its name runs: the facts are
	 * the truth and the index declares that name more than once.
	 */
	private function mayShare(g: CallGraph, id: String): Bool {
		final type: Null<String> = g.node(id)?.typeName;
		return type != null && _scope.facts?.truth == true && g.types.declarationCount(type) > 1;
	}

	/**
	 * The node reading the graph node `node`, of a name several types share (`sharedName`), as the member of the typed type
	 * `owner` a fact names its target's (`ReachGraph.qualified`) — when the facts read it so, and say how its body, if the
	 * project's, touches the member `question` asks of (`MemberTouchScan.scanNode`), which `scan` then records. Null
	 * otherwise: the name stays shared.
	 */
	private function qualifiedNode(
		g: CallGraph, node: FnNode, owner: String, question: TouchQuestion, scan: MemberTouches, seeds: Seeds
	): Null<FnNode> {
		final made: Null<FnNode> = _g.qualified(g, node.id, owner);
		if (made == null || !_projectSources.exists(made.file)) return made;
		final touched: Bool = _touches.scanNode(
			g, made.id, question.name, question.declaring, question.access, question.owns, scan, seeds.file, seeds.region
		);
		return touched ? made : null;
	}

	/**
	 * What the external `node` stands for once the files of its type are read
	 * (`ReachGraph.loadHomes`): harmless, a body to walk, or nothing the walk can see.
	 */
	private function libraryBody(g: CallGraph, node: FnNode, mutatorsToo: Bool): ImplicitTarget {
		final type: Null<String> = node.typeName;
		final name: Null<String> = node.name;
		if (type == null || name == null) return Opaque;
		if (_g.library.runsNoUserCode(g, type, name, mutatorsToo)) return Harmless;
		final loaded: Null<FnNode> = libraryBodyOf(g, node);
		return loaded == null ? Opaque : Body(loaded);
	}

	/**
	 * Where `node`'s own body — each declaration of it (`bodySpans`) — changes an array other code may hold, or holds a
	 * blind spot; null when none does. A reflective access by a literal name is followed by the walk asking, and is no blind
	 * spot unless `literalReflection` says it is: a walk that follows no reflection by name (`freshOnlyReads`) counts it.
	 */
	private function bodyChangesSharedArray(g: CallGraph, node: FnNode, literalReflection: Bool = false): Null<Occurrence> {
		final declared: Null<Array<Occurrence>> = bodySpans(g, node);
		if (declared == null) return { file: node.file, span: node.span ?? new Span(0, 0) };
		for (d in declared) {
			final tree: Null<QueryNode> = g.treeOf(d.file);
			final source: Null<String> = g.sourceOf(d.file);
			if (tree == null || source == null || _scope.facts?.blindIn(d.file, d.span) != null) return d;
			// the function this declaration is, whose fresh locals it may change freely: an initializer is none
			final fn: Null<QueryNode> = node.span == null ? null : enclosingFunctionNode(tree, d.span);
			for (h in liveHazards(d.file, tree, source, d.span)) switch h.kind {
				case ArrayChange:
					if (fn == null || !receiverIsFreshLocal(MemberTouchScan.contextOf(d.file, tree, source), fn, h.node, d.span))
						return { file: d.file, span: h.span };
				case ReflectiveName(literal) if (literal != null && !literalReflection):
				case _:
					return { file: d.file, span: h.span };
			}
		}
		return null;
	}

	// -- fresh-only effects -----------------------------------------------------------------------

	/**
	 * `freshOnlyReads`' walk from the entry at `span` of `file` (parsed `tree`), whose resolved invocations are `edges` and
	 * whose enclosing graph node is `entryNode`: each node is queued once, every body is read by `freshOnlyBody`, and what
	 * it reads is added to `reads`. Mirrors `reachedArrayChange`: the implicit-call sites of every body entered are asked
	 * again whenever entering more code may have widened what they admit.
	 */
	private function freshOnlyWalk(
		g: CallGraph, file: String, tree: QueryNode, span: Span, edges: Array<CallEdge>, entryNode: Null<FnNode>, reads: Array<SharedRead>
	): FreshOnlyAnswer {
		final queue: Array<String> = [];
		final seen: Map<String, Bool> = [];
		final sites: Array<ImplicitSite> = sitesOf(g, file, [span]);
		function push(id: String): Void {
			if (seen.exists(id)) return;
			seen[id] = true;
			queue.push(id);
		}
		function admitAll(): Void {
			if (_syntaxEntered) for (id in _g.alwaysIds(g)) push(id);
			for (at in sites) for (id in _g.idsAt(g, at)) push(id);
		}
		// whether it widened anything does not matter: every site is asked right after
		_g.enter(g, file, span, TypeResolver.enclosingTypeDeclAt(tree, span.from)?.name); // noqa: unused-return-value
		admitAll();
		final entered: Null<FreshOnlyAnswer> = followUnlessBenign(g, entryNode, edges, push);
		if (entered != null) return entered;
		var qi: Int = 0;
		while (qi < queue.length) {
			if (qi >= _maxVisited) return Unconfined(file, span, 'the walk visited more than $_maxVisited functions');
			final id: String = queue[qi++];
			final found: Null<FnNode> = g.node(id);
			if (found == null) return Unconfined(file, span, 'a call of `$id`, which the graph holds no node for');
			if (found.isExternal && statelessLibrary(g, found.typeName, found.name)) continue;
			final loaded: Null<FnNode> = found.isExternal ? libraryBodyOf(g, found) : found;
			if (loaded == null) return Unconfined(found.file, found.span, 'library code `${found.id}` the walk cannot read');
			final node: FnNode = loaded;
			// the placeholder upgraded in place IS this id; another declaration found for it may be seen already
			if (node.id != id && seen.exists(node.id)) continue;
			seen[node.id] = true;
			if (bodyNotItsSource(g, node)) return Unconfined(node.file, node.span, 'the code `${node.id}` runs may not be its text');
			final syntaxBefore: Bool = _syntaxEntered;
			final why: Null<FreshOnlyAnswer> = freshOnlyBody(g, node, push, sites, reads);
			if (why != null) return why;
			if (enterBody(g, node) || _syntaxEntered != syntaxBefore) admitAll();
		}
		return Confined(reads);
	}

	/**
	 * Why the body of `node` breaks `freshOnlyReads`' list, or null after recording what it reads in `reads`, queueing
	 * (`push`) what it runs and adding its implicit-call sites to `sites`. A body-less declaration dispatches to its
	 * implementations unless it is extern target code.
	 */
	private function freshOnlyBody(
		g: CallGraph, node: FnNode, push: String -> Void, sites: Array<ImplicitSite>, reads: Array<SharedRead>
	): Null<FreshOnlyAnswer> {
		if (node.isBodyless) return bodylessDispatch(g, node, push);
		final changed: Null<Occurrence> = bodyChangesSharedArray(g, node, true);
		if (changed != null) return Unconfined(changed.file, changed.span, 'code that may change shared state the walk cannot follow');
		if (liveUnresolved(g, node.id).length > 0 || liveAccess(g, node.id).length > 0)
			return Unconfined(node.file, node.span, 'a call in `${node.id}` no graph edge resolves');
		final read: Null<FreshOnlyAnswer> = freshOnlyFacts(g, node, reads);
		if (read != null) return read;
		// what the body runs implicitly runs too, in every declaration of it
		for (at in declaredSites(g, bodySpans(g, node) ?? [])) {
			sites.push(at);
			for (id in _g.idsAt(g, at)) push(id);
		}
		return followUnlessBenign(g, node, liveEdges(g, node.id), push);
	}

	/**
	 * What a body-less declaration `node` runs: the implementations it dispatches to, queued (`push`) — or, for an extern,
	 * target code no walk can read.
	 */
	private function bodylessDispatch(g: CallGraph, node: FnNode, push: String -> Void): Null<FreshOnlyAnswer> {
		final type: Null<String> = node.typeName;
		final name: Null<String> = node.name;
		if (type == null || name == null || g.types.meta.isExtern(type))
			return Unconfined(node.file, node.span, 'target code behind `${node.id}`');
		for (v in g.virtualTargets(type, name)) push(v);
		return null;
	}

	/**
	 * Why the typed field accesses of the body of `node` break `freshOnlyReads`' list (`sharedAccess`), or null after
	 * recording its reads of shared state in `reads`. The body's own `this` is fresh when every typed piece of it is a class
	 * constructor or, for the `<init>` node, an instance-field initializer; a function nested in it that is no graph node
	 * of its own is read with it, on no fresh `this`.
	 */
	private function freshOnlyFacts(g: CallGraph, node: FnNode, reads: Array<SharedRead>): Null<FreshOnlyAnswer> {
		final bodies: Null<Array<FactNode>> = g.facts?.faceted[node.id];
		final view: Null<FactsView> = _scope.facts;
		if (bodies == null || bodies.length == 0 || view == null)
			return Unconfined(node.file, node.span, 'the compiler facts do not describe the body of `${node.id}`');
		// a class constructor, or the initializers it runs first, works on the object a construction of the walk built
		final constructs: Bool = bodies.foreach(n ->
			n.kind == FactKinds.CTOR || (node.name == CallGraph.INIT_NAME && n.kind == FactKinds.VAR)
		);
		final work: Array<{ n: FactNode, fresh: Bool }> = bodies.map(n -> { n: n, fresh: constructs });
		while (work.length > 0) {
			final item: Null<{ n: FactNode, fresh: Bool }> = work.pop();
			if (item == null) break;
			final n: FactNode = item.n;
			for (f in n.fields) {
				final why: Null<FreshOnlyAnswer> = sharedAccess(
					f, item.fresh && FactsView.placed(n, f.at) && freshThisAt(g, node, f), reads
				);
				if (why != null) return why;
			}
			for (child in n.fns) {
				final nested: Null<FactNode> = view.node(child);
				if (nested == null) return Unconfined(node.file, node.span, 'a function nested in `${node.id}` has no facts');
				if (CallGraphFacts.graphNodeOf(g, node, child, view) == null) work.push({ n: nested, fresh: false });
			}
		}
		return null;
	}

	/**
	 * Queue (`push`) the target of each of `edges` out of the body `from` that is not `freshOnlyBenign` — every one when
	 * `from` is unknown — or say why one cannot be followed.
	 */
	private function followUnlessBenign(
		g: CallGraph, from: Null<FnNode>, edges: Array<CallEdge>, push: String -> Void
	): Null<FreshOnlyAnswer> {
		for (e in edges) if (from == null || !freshOnlyBenign(g, from, e)) {
			final unknown: Null<Occurrence> = followEdge(g, e, push);
			if (unknown != null) return Unconfined(unknown.file, unknown.span, 'a dispatch whose overrides cannot all be read');
		}
		return null;
	}

	/**
	 * Why the typed field access `f` breaks `freshOnlyReads`' list, or null after recording a read of shared state in
	 * `reads`. `onFresh` says the access is on the `this` of an object the walk built (`freshOnlyFacts`).
	 */
	private function sharedAccess(f: FieldFact, onFresh: Bool, reads: Array<SharedRead>): Null<FreshOnlyAnswer> {
		final owner: Null<String> = f.owner;
		if (f.write) return onFresh ? null : Unconfined(f.at.file, f.at.span, 'it writes `${owner ?? '?'}.${f.field}`');
		if (onFresh) return null;
		final view: Null<FactsView> = _scope.facts;
		return switch f.access {
			case 'FEnum': null;
			case 'FClosure' if (owner != null && view?.immutableMethod(owner, f.field) == true): null;
			case 'FInstance', 'FStatic' if (owner != null && view != null):
				final graphOwner: String = view.graphType(owner);
				final source: Null<String> = FactsView.simpleSource(f.type);
				if (!reads.exists(r -> r.owner == graphOwner && r.name == f.field))
					reads.push({ owner: graphOwner, name: f.field, inert: source != null && _g.library.inertType(source) });
				null;
			case _: Unconfined(f.at.file, f.at.span, 'it reads `${f.field}` off a value of no class');
		};
	}

	/**
	 * Whether the instance access `f` of the body of `node` is on its own `this`: an `FInstance` access whose text, in the
	 * file of `node` the fact lies in, spells the bare name or `this.name` (`MemberTouchScan.onSelf`).
	 */
	private function freshThisAt(g: CallGraph, node: FnNode, f: FieldFact): Bool {
		if (f.access != 'FInstance') return false;
		final key: String = f.at.file;
		final view: Null<FactsView> = _scope.facts;
		if (view == null) return false;
		final files: Array<String> = [node.file].concat(g.declarationsOf(node.id).map(d -> d.file)).concat(g.initializerFiles(node.id));
		final file: Null<String> = files.find(path -> view.keyOf(path) == key);
		return file != null && _touches.selfHandler(g, file, f.at.span, f.field);
	}

	/**
	 * The body the external `node` stands for once the files of its type are
	 * read (`ReachGraph.loadHomes`), or null when there is none to walk: no
	 * declaration with a body found, or a type the graph cannot load.
	 */
	private function libraryBodyOf(g: CallGraph, node: FnNode): Null<FnNode> {
		final type: Null<String> = node.typeName;
		final name: Null<String> = node.name;
		if (type == null || name == null || _g.loadHomes(g, node) != null) return null;
		final resolved: Null<String> = g.memberOnChain(type, name);
		final loaded: Null<FnNode> = resolved == null ? null : g.node(resolved);
		return loaded == null || loaded.isExternal ? null : loaded;
	}

	/**
	 * Whether a call of the library member `type.name` changes and reads no state at all: it runs no user code — a pure
	 * library call, or a reading method of the built-in array (`LibraryCalls.runsNoUserCode`) — and it is no
	 * `ExecutionShape.statefulLibraryCalls` entry; with that seam undeclared, none is.
	 */
	private function statelessLibrary(g: CallGraph, type: Null<String>, name: Null<String>): Bool {
		final stateful: Null<Array<String>> = _shape.execution?.statefulLibraryCalls;
		if (type == null || name == null || stateful == null) return false;
		final member: String = '$type.$name';
		return !stateful.contains(member) && _g.library.runsNoUserCode(g, type, name, false);
	}

	/**
	 * Whether the edge `e` out of the body `node` invokes library code that leaves every state alone: `benignEdge`'s call —
	 * a pure call, a built-in array method on a fresh local of the body — that is no `statefulLibraryCalls` entry.
	 */
	private function freshOnlyBenign(g: CallGraph, node: FnNode, e: CallEdge): Bool {
		final target: Null<FnNode> = g.node(e.to);
		final stateful: Null<Array<String>> = _shape.execution?.statefulLibraryCalls;
		final type: Null<String> = target?.typeName;
		final name: Null<String> = target?.name;
		if (type == null || name == null || stateful == null) return false;
		final member: String = '$type.$name';
		return !stateful.contains(member) && benignEdge(g, node, e);
	}

	// -- the walk ---------------------------------------------------------------------------------

	private function walk(
		g: CallGraph, seeds: Seeds, entry: Array<{ file: String, hazard: ReachHazard }>, entryImplicit: Array<ImplicitSite>,
		scan: MemberTouches, member: MemberRef, question: TouchQuestion
	): ReachResult {
		// noqa: complexity
		final touchers: Map<String, Occurrence> = scan.touchers;
		final reflectiveNames: Map<String, Int> = _shape.execution?.reflectiveNameCalls ?? [];
		var blind: Null<ReachUnknown> = scan.hidden;
		final reach: Map<String, Null<ReachStep>> = [];
		final queue: Array<String> = [];
		// per queued node: the typed type a fact names its owner (`CallEdge.typed`) where its name may be shared, and the step
		// that queued it then — such a node is queued once per owner, apart from its queueing by name
		final queueTyped: Array<Null<String>> = [];
		final queueSteps: Array<Null<ReachStep>> = [];
		final queued: Set<String> = new Set<String>();
		// under the truth, a node queued so far only by inlined calls whose bodies' facts their callers hold (`CallEdge.inlined`)
		// runs nowhere as itself: each caller's splice runs its body at the types that call instantiated it at, so its own
		// implicit-call sites — read at its declared, generic types — wait here until something else runs it (`pending`)
		final truth: Bool = _scope.facts?.truth == true;
		final spliceOnly: Map<String, Bool> = [];
		final deferredSites: Map<String, AdmissionSite> = [];
		final pending: Array<AdmissionSite> = [];
		// an extern's admission reads what one caller's calls of it hand its target code — under the truth all of them
		// (`externHanded`), else the one call its syntax holds at a site — and every other caller or call hands its own: each
		// that queued it, before its admission (`callers`) and after (`externRevisits`), is read in turn — but a caller that
		// runs nowhere as itself (`spliceOnly`), whose calls run spliced into its callers at the types they hand, only once
		// something else runs it (`waitingExterns`)
		final callers: Map<String, Array<ReachStep>> = [];
		// the callers already noted, by node and what tells two of them apart: a set beside the lists — a conversion standing at
		// every flow of a body admits each `toString` in play once per site, and a scan of the list made that quadratic
		final callerKeys: Set<String> = new Set<String>();
		final externs: Map<String, { type: String, name: String }> = [];
		final externRevisits: Array<{ id: String, step: ReachStep }> = [];
		final waitingExterns: Map<String, Array<{ id: String, step: ReachStep }>> = [];
		// a warm-up for its side effect: the members admitted anywhere become graph placeholders before the admission
		// closure below is computed, so the closure can hold them
		_g.alwaysIds(g); // noqa: unused-return-value
		for (at in entryImplicit) _g.idsAt(g, at);
		var admission: Admission = _admission.of(g, touchers);
		var admittedAt: Int = g.edges.length;
		var placeholdersAt: Int = _g.placeholders;
		final sites: Array<AdmissionSite> = [];
		var widened: Bool = false;

		function enqueueTyped(id: String, step: ReachStep, typed: Null<String>, inlined: Bool = false): Void {
			if (!inlined || !truth) {
				spliceOnly[id] = false;
				final held: Null<AdmissionSite> = deferredSites[id];
				if (held != null) {
					deferredSites.remove(id);
					pending.push(held);
				}
				final waiting: Null<Array<{ id: String, step: ReachStep }>> = waitingExterns[id];
				if (waiting != null) {
					waitingExterns.remove(id);
					for (w in waiting) externRevisits.push(w);
				}
			} else if (!spliceOnly.exists(id)) {
				spliceOnly[id] = true;
			}
			final owner: Null<String> = typed != null && mayShare(g, id) ? typed : null;
			final key: String = owner == null ? id : '$id@$owner';
			final known: Array<ReachStep> = callers[id] ?? [];
			final callerKey: String = truth ? '$id\n${step.from}' : '$id\n${step.from}\n${step.file}\n${step.span?.from}\n${step.span?.to}';
			if (step.from != id && !callerKeys.has(callerKey)) {
				callerKeys.add(callerKey);
				known.push(step);
				callers[id] = known;
				if (externs.exists(id)) externRevisits.push({ id: id, step: step });
			}
			if (queued.has(key)) return;
			queued.add(key);
			if (!reach.exists(id)) reach[id] = step;
			queue.push(id);
			queueTyped.push(owner);
			queueSteps.push(step);
		}
		function enqueue(id: String, step: ReachStep): Void {
			enqueueTyped(id, step, null);
		}
		function edgeStep(e: CallEdge): ReachStep {
			return {
				from: e.from,
				to: e.to,
				kind: e.kind.label(),
				file: e.file,
				span: e.span
			};
		}

		// the implicit-call sites of the code a call at `site` may run without the walk entering it, when it may run nothing but
		// the function expressions the invocations of its method hand the parameter it calls (`FunctionValueTypes.handedValues`)
		// and all of that code is read through its compiler facts, where they are the truth: those functions and every function
		// they invoke or hand on as values, a dispatch's overrides among them, each file read as the walk would read it. Code the
		// walk does not enter reaches no toucher by an edge or a channel (`ReachAdmission.of`), so only an implicit call there
		// may: a string conversion or an iteration its facts spell (`FactsView.sitesIn`). Null when some of it is not so read —
		// library code whose file does not read, a body-less member that may run code, a name several types share, a dispatch on
		// a library type whose overrides do not read — or the site has another channel (`onlyValues`)
		function sitesRunBy(site: AdmissionSite): Null<Array<ImplicitSite>> {
			final facts: Null<FactsView> = _scope.facts;
			final values: Null<Array<FactPos>> = facts == null || !onlyValues(site) ? null : functionValues()?.handedValues(site.calledAt);
			if (facts == null || values == null) return null;
			final toRead: Array<String> = [];
			for (v in values) {
				// a function written in a file the graph has not read yet is read now: its code is what the call runs
				final indexed: Null<FileInfo> = facts.indexedFile(v.file);
				if (indexed == null || _g.loadFile(g, indexed.file) != null) return null;
				final written: Array<String> = [
					for (id in g.nodes.keys())
						if (g.declarationsOf(id).exists(d -> facts.keyOf(d.file) == v.file && d.span.from == v.span.from)) id
				];
				if (written.length == 0) return null;
				toRead.pushAllUnique(written);
			}
			final seen: Map<String, Bool> = [ for (id in toRead) id => true ];
			final out: Array<ImplicitSite> = [];
			var i: Int = 0;
			while (i < toRead.length) {
				final id: String = toRead[i++];
				final found: Null<FnNode> = g.node(id);
				if (found == null) return null;
				final type: Null<String> = found.typeName;
				final name: Null<String> = found.name;
				// library code that runs no project code runs no implicit call of it either, read or not
				if (
					type != null && name != null && (found.isExternal || found.isBodyless) && _g.library.runsNoUserCode(g, type, name, true)
				)
					continue;
				// library code not read yet is read now, from the file declaring its type
				final owner: Null<String> = !found.isExternal || type == null ? null : _scope.siteOf(type)?.file;
				if (owner != null && _g.loadFile(g, owner) != null) return null;
				final node: Null<FnNode> = owner == null ? found : g.node(id);
				if (node == null || node.isExternal || sharedName(g, node)) return null;
				// a body-less member the walk runs nothing for (`walk`): a declaration that only dispatches, a quiet extern's
				if (node.isBodyless) {
					if (type == null || name == null) return null;
					if (g.types.meta.isExtern(type) && !_g.library.externQuiet(g, type, name)) return null;
					continue;
				}
				final spans: Null<Array<Occurrence>> = bodySpans(g, node);
				if (spans == null) return null;
				for (d in spans) {
					final typed: Null<Array<ImplicitSite>> = facts.sitesIn(g, d.file, d.span, node.id);
					if (typed == null) return null;
					for (at in typed) out.push(at);
				}
				for (e in g.outEdges(node.id)) if (e.kind.isInvocation() || e.kind == Ref) {
					final targets: Array<String> = [e.to];
					final dispatch: Null<String> = e.dispatchType;
					final dispatched: Null<String> = g.node(e.to)?.name;
					if (dispatch != null && dispatched != null) {
						// a library type's overrides are read as a walk following the dispatch reads them (`follow`), unless the builds
						// type no subtype of it
						final typed: Array<String> = facts.bySimpleName()[dispatch] ?? [];
						final extended: Bool = typed.length == 0 || typed.exists(t -> facts.subtypesOf(t).length > 0);
						final library: Bool = !_projectSources.exists(_scope.siteOf(dispatch)?.file ?? '');
						if (library && extended && _g.loadOverrides(g, dispatch, dispatched) != null) return null;
						for (v in g.virtualTargets(dispatch, dispatched)) targets.push(v);
					}
					for (t in targets) if (!seen.exists(t)) {
						seen[t] = true;
						toRead.push(t);
					}
				}
			}
			return out;
		}
		function apply(site: AdmissionSite): Void {
			final called: Null<String> = site.called;
			final values: Null<FunctionValueTypes> = called == null ? null : functionValues();
			final stored: Null<String> = site.stored;
			final held: Null<Array<String>> = stored == null ? null : functionValues()?.storedIn(g, admission.value, stored);
			// of the functions used as values, those stored into a `dynamic` method, else those of the type called
			inline function typed(): Array<String> {
				return called == null || values == null
					? admission.value.copy()
					: values.admitted(g, admission.value, called, site.calledAt);
			}
			final ids: Array<String> = site.values ? held ?? typed() : [];
			// a set beside the list: a site admitting the whole closure made `ids.contains` quadratic
			final have: Map<String, Bool> = [ for (id in ids) id => true ];
			function admit(id: String): Void {
				if (have.exists(id)) return;
				have[id] = true;
				ids.push(id);
			}
			if (site.all == true) for (id in admission.closure.keys()) if (g.node(id)?.isExternal == false) admit(id);
			if (site.ids != null) for (id in site.ids) if (admission.closure.exists(id)) admit(id);
			for (n in site.names) for (target in g.resolveTarget(n)) if (admission.closure.exists(target.id)) admit(target.id);
			if (site.constructors) for (c in admission.constructors) admit(c);
			final implicit: Array<String> = site.always ? _g.alwaysIds(g).copy() : [];
			// a member the facts name the typed owner of is that type's, not every type's of its simple name
			final owned: Array<OwnedId> = [];
			for (at in site.implicit) for (o in _g.ownedIdsAt(g, at))
				if (o.owner == null)
					implicit.push(o.id)
				else
					owned.push(o);
			// a conversion of a type whose text the index does not hold is no candidate the index holds (`ReachGraph.unheldInPlay`)
			final converted: Null<String> = site.always ? _g.unheldInPlay([], true) : null;
			if (converted != null)
				blind = blind ?? UnresolvedDispatch(
					site.file, site.span, 'the conversions of `$converted`, a type no candidate the index holds stands for'
				);
			for (at in site.implicit) {
				// a type whose text the index does not hold runs members no implicit candidate stands for (`ReachGraph.unheldAt`)
				final unheld: Null<String> = _g.unheldAt(g, at);
				if (unheld != null)
					blind = blind ?? UnresolvedDispatch(
						site.file, at.span, 'the implicit calls of `$unheld`, a type no candidate the index holds stands for'
					);
			}
			// the methods of an object reflection reaches by name are each the member of the type the facts name
			if (site.owned != null) for (o in site.owned) owned.push(o);
			for (id in implicit) if (admission.closure.exists(id)) admit(id);

			function step(id: String): ReachStep {
				return {
					from: site.from,
					to: id,
					kind: site.kind,
					file: site.file,
					span: site.span
				};
			}
			for (id in ids) enqueue(id, step(id));
			for (o in owned) if (admission.closure.exists(o.id)) enqueueTyped(o.id, step(o.id), o.owner);
		}
		// a conversion or a field-name fallback can run from any code the walk enters that is read by its syntax — code read
		// through its compiler facts spells each as a call — and every other implicitly-called function from a site of its
		// own family: the entry's here, each body's as it is entered
		var alwaysAdmitted: Bool = false;
		var unreadAdmitted: Bool = false;
		// the sites whose unread admission was narrowed to what the facts leave implicit, one per set of channels: each is asked
		// again whenever the graph grew, and widened once it holds code read by its syntax one of them may run (`admitUnread`)
		final narrowed: Array<AdmissionSite> = [];
		final narrowedChannels: Array<String> = [];
		// a value call's range -> the implicit-call sites of the code it runs (`sitesRunBy`), asked once
		final ran: Map<String, Null<Array<ImplicitSite>>> = [];
		function admitAlways(): Void {
			if (alwaysAdmitted || !_syntaxEntered) return;
			alwaysAdmitted = true;
			final always: AdmissionSite = {
				from: 'entry',
				file: seeds.file,
				span: seeds.region,
				kind: 'implicit',
				names: [],
				values: false,
				constructors: false,
				always: true,
				implicit: []
			};
			sites.push(always);
			apply(always);
		}
		// a channel may run code the walk never enters, since it reaches no toucher by an edge — code read by its syntax, a
		// library's — which may run any implicitly-called member on any value it holds: a conversion, an iteration, an
		// operator, an index access, a literal construction. Code read through its compiler facts, where they are the truth,
		// runs one without a call the graph holds only at a string conversion or an iteration (`ReachGraph.typedImplicitIds`)
		function admitUnread(site: AdmissionSite, again: Bool): Void {
			if (unreadAdmitted || !runsUnreadCode(site)) return;
			// a call of a value whose code is all read through its compiler facts runs the implicit calls they spell, and no
			// other: no code read by its syntax, nor library code not read yet, elsewhere in the graph is code it may run
			final calledAt: Null<FactPos> = site.calledAt;
			final valueKey: String = '${site.called} ${calledAt?.file}:${calledAt?.span.from}:${calledAt?.span.to}';
			if (onlyValues(site) && !ran.exists(valueKey)) ran[valueKey] = sitesRunBy(site);
			final run: Null<Array<ImplicitSite>> = onlyValues(site) ? ran[valueKey] : null;
			final channels: String = '${site.values} ${site.constructors} ${site.all == true}' + (run == null ? '' : ' $valueKey');
			if (!again && narrowedChannels.contains(channels)) return;
			final read: Bool = run == null && _admission.runsSyntaxRead(g, site.values, site.constructors, site.all == true);
			if (!read && again) return;
			if (read) {
				unreadAdmitted = true;
				_syntaxEntered = true;
			} else {
				narrowed.push(site);
				narrowedChannels.push(channels);
			}
			// code the walk does not read may run an implicitly-called member of a type whose text the index does not hold
			final typed: Array<SiteFamily> = [SiteFamily.Text, SiteFamily.Iteration];
			final families: Array<SiteFamily> = if (read)
				typed.concat([SiteFamily.Index, SiteFamily.Operator(''), SiteFamily.Literal])
			else if (run == null)
				typed
			else
				[];
			final textless: Null<String> = _g.unheldInPlay(families, false);
			if (textless != null)
				blind = blind ?? UnresolvedDispatch(
					site.file, site.span,
					'the implicit calls of `$textless` code the walk does not read may run, a type no candidate the index holds stands for'
				);
			final unread: AdmissionSite = {
				from: site.from,
				file: site.file,
				span: site.span,
				kind: 'implicit',
				names: [],
				values: false,
				constructors: false,
				// code read through its facts spells every conversion as a call (`admitAlways`)
				always: run == null,
				implicit: run ?? [],
				ids: read ? _g.implicitIds(g) : run == null ? _g.typedImplicitIds(g) : []
			};
			sites.push(unread);
			apply(unread);
		}
		function admit(site: AdmissionSite): Void {
			sites.push(site);
			apply(site);
			admitUnread(site, false);
			admitAlways();
		}
		// an extern's admission, and its blind spot when its target code may write the member by its name — where program code
		// hands it values (`via`): target code that runs it was handed no more than it hands on, and was judged where it was
		function admitTarget(site: AdmissionSite, via: Null<String>): Void {
			if (site.blind == true && !TARGET_ADMISSIONS.contains(via ?? ''))
				blind = blind ?? NativeCode(site.file, site.span ?? new Span(0, 0));
			admit(site);
		}
		// the extern `id`'s admission for the caller `s` queued it from, unless that caller runs nowhere as itself yet
		function admitExternFrom(id: String, s: ReachStep): Void {
			final target: Null<{ type: String, name: String }> = externs[id];
			if (target == null) return;
			if (spliceOnly[s.from] == true) {
				final waiting: Array<{ id: String, step: ReachStep }> = waitingExterns[s.from] ?? [];
				waiting.push({ id: id, step: s });
				waitingExterns[s.from] = waiting;
				return;
			}
			admitTarget(externSite(g, id, s.file, s.span, target.type, target.name, s.from, question.declaring), s.kind);
		}
		// the admission of the target code of the extern `type.name`, the node `id`, met at `file`/`span`: once for every node —
		// without the truth, every call site — that queued it (`callers`), each read by what its calls of it hand (`externSite`),
		// and again for each that queues it later (`externRevisits`)
		function admitExtern(id: String, from: String, file: String, span: Null<Span>, type: String, name: String): Void {
			final steps: Array<ReachStep> = (callers[id] ?? []).copy();
			if (steps.length == 0) {
				admitTarget(externSite(g, from, file, span, type, name, reach[id]?.from, question.declaring), reach[id]?.kind);
				return;
			}
			externs[id] = { type: type, name: name };
			for (s in steps) admitExternFrom(id, s);
		}
		// the reflective accesses by a computed name whose object the facts type (`ReachGraph.reflectedMembers`): what a call of
		// the accessor runs there is what its admission lets run, so its body, which reaches members by a name it is handed
		// as any reflection does, is not entered from that call
		final bounded: Array<Occurrence> = [];
		function boundedCall(e: CallEdge): Bool {
			final target: Null<FnNode> = g.node(e.to);
			final at: Null<Span> = e.span;
			if (target == null || at == null || !reflectiveNames.exists('${target.typeName}.${target.name}')) return false;
			return bounded.exists(b -> b.file == e.file && sameSpan(b.span, at));
		}
		// the native sites the facts read that reach no object carrying the member: what the call there runs is what their
		// admission lets run (`nativeSite`), so the call is not followed again
		final judged: Array<Occurrence> = [];
		function judgedAt(file: String, span: Null<Span>): Bool {
			return span != null && judged.exists(j -> j.file == file && sameSpan(j.span, span));
		}
		function follow(e: CallEdge): Void {
			if (boundedCall(e) || judgedAt(e.file, e.span)) return;
			enqueueTyped(e.to, edgeStep(e), e.typed, e.inlined == true);
			final dispatch: Null<String> = e.dispatchType;
			final target: Null<String> = g.node(e.to)?.name;
			if (dispatch == null || target == null) return;
			if (!_projectSources.exists(_scope.siteOf(dispatch)?.file ?? '')) {
				final grown: Null<ReachUnknown> = _g.loadOverrides(g, dispatch, target);
				if (grown != null) blind = blind ?? grown;
			}
			for (v in g.virtualTargets(dispatch, target)) enqueue(v, {
				from: e.from,
				to: v,
				kind: EdgeKind.Virtual.label(),
				file: e.file,
				span: e.span
			});
		}
		function admitUnresolved(u: UnresolvedCall): Void {
			if (judgedAt(u.file, u.span)) return;
			switch u.reason {
				case Unseen(what):
					// code the compiler resolved and the graph holds no node for: nothing can say what it touches
					blind = blind ?? UnresolvedDispatch(u.file, u.span, what);
				case _:
					final unresolved: AdmissionSite = site(u.from, u.file, u.span, 'unresolved', ReachAdmission.admittedNames(u), true);
					unresolved.called = u.called;
					unresolved.stored = u.stored;
					// a site filed off a body spliced in is that body's code, whose parameters are the caller's locals there
					if (u.spliced == null) unresolved.calledAt = u.calledAt;
					admit(unresolved);
			}
		}
		function admitAccess(a: UnresolvedAccess): Void {
			// the member's accessors, and the member itself: a method read off an untyped receiver runs later as a value
			admit(site(a.from, a.file, a.span, 'unresolved access', _admission.accessNames(a.member), false));
		}
		// an access of the member by its own name in library code — project code's are touches of the scan already
		var libraryTouchAt: Null<{ from: String, file: String, span: Span }> = null;
		final ownNames: Array<String> = [ for (p in _shape.accessorMethodPrefixes ?? []) p + member.name ].concat([member.name]);
		function libraryTouch(from: String, file: String, span: Span, relation: CarryRelation): Void {
			switch relation {
				case Carries:
					if (libraryTouchAt == null) libraryTouchAt = { from: from, file: file, span: span };
				case MayCarry:
					blind = blind ?? DynamicName(file, span);
				case CannotCarry:
			}
		}
		function inspectAll(from: String, hazards: Array<{ file: String, hazard: ReachHazard }>): Void {
			for (entry in hazards) {
				final h: ReachHazard = entry.hazard;
				switch h.kind {
					case ReflectiveName(literal) if (literal != null):
						final named: String = literal;
						if (ownNames.contains(named) && !_projectSources.exists(entry.file))
							libraryTouch(
								from, entry.file, h.span, receiverRelation(g, entry.file, _hazards.reflectiveReceiverOf(h.node), member)
							);
						final names: Array<String> = [ for (p in _shape.accessorMethodPrefixes ?? []) p + named ];
						names.push(named);
						admit(site(from, entry.file, h.span, 'reflection', names, false));
					case ReflectiveName(null):
						// an object of a type the facts name reaches only its own type's members by a name it computes
						final reached: Null<ReflectedMembers> = _g.reflectedMembers(g, h.receivers ?? []);
						if (reached == null || reached.types.contains(question.declaring)) {
							blind = blind ?? DynamicName(entry.file, h.span);
						} else {
							final reflected: AdmissionSite = site(from, entry.file, h.span, 'reflection', [], false);
							reflected.owned = reached.ids;
							bounded.push({ file: entry.file, span: h.span });
							admit(reflected);
						}
					case ArrayChange:
					case Native:
						// target code the facts read reaches only what it is handed: what reaches no object carrying the member runs
						// at most what the objects and function values it is handed let it run
						final x: Null<NativeFact> = h.native;
						final verdict: NativeVerdict = x == null ? Blind : nativeVerdict(x, ownNames, question.declaring);
						switch verdict {
							case Blind: blind = blind ?? NativeCode(x?.at.file ?? entry.file, h.span);
							case Hands(types, values, classes):
								judged.push({ file: entry.file, span: h.span });
								if (types == null || types.length > 0 || values || classes.length > 0)
									admit(nativeSite(g, from, entry.file, h.span, types, values, classes));
						}
					// a raw conditional region the facts read whole holds each build's branch among them (`FactsView.rawRegionRead`)
					case Opaque if (_scope.facts?.rawRegionRead(g, entry.file, h.span, from, ownNames) == true):
					case _:
						blind = blind ?? firstBlind(entry.file, [h]);
				}
			}
		}

		admit({
			from: 'entry',
			file: seeds.file,
			span: seeds.region,
			kind: 'implicit',
			names: [],
			values: false,
			constructors: false,
			always: false,
			implicit: entryImplicit
		});
		inspectAll('entry', entry);
		for (e in seeds.edges) follow(e);
		for (u in seeds.unresolved) admitUnresolved(u);
		for (a in seeds.access) admitAccess(a);

		var qi: Int = 0;
		while (true) {
			while (qi < queue.length || pending.length > 0 || externRevisits.length > 0) {
				final released: Null<AdmissionSite> = pending.shift();
				if (released != null) {
					admit(released);
					continue;
				}
				final revisit: Null<{ id: String, step: ReachStep }> = externRevisits.shift();
				if (revisit != null) {
					admitExternFrom(revisit.id, revisit.step);
					continue;
				}
				if (qi >= _maxVisited) return Unknown(blind ?? Budget('the walk visited more than $_maxVisited functions'));
				final id: String = queue[qi];
				final typed: Null<String> = queueTyped[qi];
				final step: Null<ReachStep> = typed == null ? reach[id] : queueSteps[qi];
				qi++;
				if (blind != null) _g.stopGrowing = true;
				// the files of the type a fact names are read first: a name two types share names no one file to read
				final unread: Null<ReachUnknown> = typed == null ? null : _g.loadOwner(g, id, typed);
				if (unread != null) blind = blind ?? unread;
				final found: Null<FnNode> = g.node(id);
				// a qualified visit of a name two types share touches as the node read as its owner's member, below
				final shared: Bool = typed != null && found != null && !found.isExternal && sharedName(g, found);
				if (!shared && touchers.exists(id) && !freshlyConstructed(g, id, step, scan, member))
					return Reached(pathTo(reach, id, touchers[id]));
				if (found == null) continue;
				var node: FnNode = found;
				if (node.isExternal) {
					// the declaration read for a body only ever spliced in is that body: it stays spliced in
					final spliced: Bool = spliceOnly[id] == true;
					final requeue: (String, ReachStep) -> Void = enqueueTyped.bind(_, _, null, spliced);
					final more: Null<ReachUnknown> = expandExternal(g, node, reach[id], requeue, (from, file, span, type, name) -> {
						admitExtern(id, from, file, span, type, name);
					});
					if (more != null) blind = blind ?? more;
					// the file just read may have declared this very id, which is then a body to walk
					final upgraded: Null<FnNode> = g.node(id);
					if (upgraded == null || upgraded.isExternal) continue;
					node = upgraded;
				}
				final type: Null<String> = node.typeName;
				// library code that runs no project code is not walked where its body was read either: unread, `expandExternal`
				// leaves it alone for the same reason
				final walked: Null<String> = node.name;
				if (type != null && walked != null && _g.library.runsNoUserCode(g, type, walked, true)) continue;
				// code no configuration compiles runs in no build: a node every declaration of which lies there runs nothing
				final declared: Array<FnDeclaration> = g.declarationsOf(node.id);
				if (declared.length > 0 && !declared.exists(d -> isLive(g, d.file, d.span))) continue;
				if (node.isBodyless) {
					// an interface or abstract declaration only dispatches — its implementations came through the edge — and an
					// abstract's operator forwards to its underlying value; an extern runs target code, which may call any
					// function value it was handed
					final name: Null<String> = node.name;
					if (type == null || name == null)
						blind = blind ?? UnresolvedDispatch(node.file, null, 'a call to `${node.id}`');
					else if (g.types.meta.isExtern(type) && !_g.library.externQuiet(g, type, name))
						admitExtern(id, node.id, reach[id]?.file ?? node.file, reach[id]?.span, type, name);
					continue;
				}
				// a name two types share is read as the one a fact names the target's owner, or not at all (`ReachGraph.qualified`)
				if (type != null && sharedName(g, node)) {
					final escaped: Int = scan.escapes.length;
					final read: Null<FnNode> = typed == null ? null : qualifiedNode(g, node, typed, question, scan, seeds);
					// unread as its owner's, the name touches as every declaration of it does
					if (read == null && shared && touchers.exists(id) && !freshlyConstructed(g, id, step, scan, member))
						return Reached(pathTo(reach, id, touchers[id]));
					// admitted by its name alone, it runs as the member of each typed type so named that declares it, under the truth
					final owners: Null<Array<String>> = typed == null ? _scope.facts?.ownersDeclaring(type, node.name ?? '') : null;
					if (read == null && owners != null && step != null) {
						for (o in owners) enqueueTyped(id, step, o);
						continue;
					}
					if (read == null) {
						blind = blind ?? Ambiguous(type);
					} else {
						final as: FnNode = read;
						// an escape its facts show, which the question was asked before
						final shown: Null<Occurrence> = scan.escapes.length > escaped ? scan.escapes[escaped] : null;
						if (shown != null) blind = blind ?? Escape(shown.file, shown.span);
						reach[as.id] = step == null ? null : {
							from: step.from,
							to: as.id,
							kind: step.kind,
							file: step.file,
							span: step.span
						};
						if (touchers.exists(as.id) && !freshlyConstructed(g, as.id, reach[as.id], scan, member))
							return Reached(pathTo(reach, as.id, touchers[as.id]));
						node = as;
					}
				}
				final rebuilt: Null<ReachUnknown> = type == null ? null : rewrittenAt(g, node, type);
				if (rebuilt != null) blind = blind ?? rebuilt;
				final spans: Null<Array<Occurrence>> = bodySpans(g, node);
				if (spans == null) {
					blind = blind ?? UnresolvedDispatch(node.file, null, 'the body of `${node.id}`, which the graph cannot locate');
				} else {
					if (enterBody(g, node)) widened = true;
					// every declaration the node folds runs as it: each is read whole
					for (d in spans) {
						inspectAll(node.id, hazardsOf(g, d.file, [d.span], node.id));
						blind = blind ?? _scope.facts?.blindIn(d.file, d.span, g);
						if (!_projectSources.exists(d.file)) for (access in libraryAccesses(g, d.file, [d.span], member))
							libraryTouch(node.id, d.file, access.span, access.relation);
					}
					final touch: Null<{ from: String, file: String, span: Span }> = libraryTouchAt;
					if (touch != null) return Reached(pathTo(reach, touch.from, { file: touch.file, span: touch.span }));
					final implicit: Array<ImplicitSite> = declaredSites(g, spans, node.id);
					admitAlways();
					final own: AdmissionSite = {
						from: node.id,
						file: node.file,
						span: node.span,
						kind: 'implicit',
						names: [],
						values: false,
						constructors: false,
						always: false,
						implicit: implicit
					};
					if (implicit.length > 0 && spliceOnly[node.id] == true)
						deferredSites[node.id] = own
					else if (implicit.length > 0)
						admit(own);
				}
				for (e in liveEdges(g, node.id)) follow(e);
				for (u in liveUnresolved(g, node.id)) admitUnresolved(u);
				for (a in liveAccess(g, node.id)) admitAccess(a);
			}
			// the graph grew into library files or placeholders — a function there may now reach a toucher — or the walk
			// entered code that widens what an implicit-call site admits: every admission is re-asked
			final edgeCount: Int = g.edges.length;
			final grew: Bool = edgeCount != admittedAt || _g.placeholders != placeholdersAt;
			if (!grew && !widened) break;
			if (grew) admission = _admission.of(g, touchers);
			admittedAt = edgeCount;
			placeholdersAt = _g.placeholders;
			widened = false;
			for (s in sites) apply(s);
			for (s in narrowed) admitUnread(s, true);
			admitAlways();
			// a body a re-asked admission ran as itself has its own sites still to admit (`pending`)
			if (qi >= queue.length && pending.length == 0) break;
		}
		final stop: Null<ReachUnknown> = blind;
		return stop == null ? Proven : Unknown(stop);
	}

	/**
	 * The code `node` runs, as spans of files: every declaration the graph folded into it (`CallGraph.declarationsOf`) —
	 * a member declared in each branch of a conditional region, an overload, a copy of its type per build — or, for a
	 * field-initializer pseudo-node, the initializers of its type in every file holding some (`CallGraph.initializerFiles`).
	 * A positive list: null — nothing the walk may prove — when some of that code cannot be located: a build typed the
	 * node's code in a copy of its type the graph does not hold (`FactsView.typedElsewhere`).
	 */
	private function bodySpans(g: CallGraph, node: FnNode): Null<Array<Occurrence>> {
		final declared: Array<FnDeclaration> = g.declarationsOf(node.id);
		if (declared.length > 0)
			return _scope.facts?.typedElsewhere(node, declared) == true ? null : declared.map(d -> { file: d.file, span: d.span });
		final type: Null<String> = node.typeName;
		final files: Array<String> = g.initializerFiles(node.id);
		final isStatic: Bool = node.name == CallGraph.STATIC_INIT_NAME;
		if (type == null || files.length == 0 || !(isStatic || node.name == CallGraph.INIT_NAME)) return null;
		final out: Array<Occurrence> = [];
		for (file in files) {
			final tree: Null<QueryNode> = g.treeOf(file);
			final source: Null<String> = g.sourceOf(file);
			final spans: Null<Array<Span>> =
				tree == null || source == null ? null : _hazards.initializerSpans(tree, source, type, isStatic);
			if (spans == null) return null;
			for (span in spans) out.push({ file: file, span: span });
		}
		return out;
	}

	/**
	 * Grow the graph with the file declaring the external target's type (and its supertypes'), then follow
	 * the declaration found there: a body is enqueued, a field of function type or a body-less extern member
	 * admits the value channel, and a type no indexed file declares is a blind spot.
	 */
	private function expandExternal(
		g: CallGraph, node: FnNode, via: Null<ReachStep>, enqueue: (String, ReachStep) -> Void,
		admitValue: (String, String, Null<Span>, String, String) -> Void
	): Null<ReachUnknown> {
		final type: Null<String> = node.typeName;
		final name: Null<String> = node.name;
		final file: String = via?.file ?? '';
		final span: Null<Span> = via?.span;
		if (type == null || name == null) return UnresolvedDispatch(file, span, 'a call to `${node.id}`');
		if (_g.library.runsNoUserCode(g, type, name, true)) return null;
		final loaded: Null<ReachUnknown> = _g.loadType(g, type, []);
		return loaded ?? followLoaded(g, node, type, name, via, enqueue, admitValue);
	}

	/**
	 * Follow the external target `node` (`type.name`) once its type's file is read: the declaration found there
	 * and every override loaded, the generated constructor of a type that declares none, or — for a declaration
	 * with no body — the value channel (`bodyless`).
	 */
	private function followLoaded(
		g: CallGraph, node: FnNode, type: String, name: String, via: Null<ReachStep>, enqueue: (String, ReachStep) -> Void,
		admitValue: (String, String, Null<Span>, String, String) -> Void
	): Null<ReachUnknown> {
		final file: String = via?.file ?? '';
		final span: Null<Span> = via?.span;
		final resolved: Null<String> = g.memberOnChain(type, name);
		final step: ReachStep = {
			from: node.id,
			to: resolved ?? node.id,
			kind: via?.kind == EdgeKind.New.label() ? EdgeKind.New.label() : 'declared',
			file: file,
			span: span
		};
		if (resolved != null && g.node(resolved)?.isExternal == false) enqueue(resolved, step);
		final grown: Null<ReachUnknown> = _projectSources.exists(_scope.siteOf(type)?.file ?? '') ? null : _g.loadOverrides(g, type, name);
		for (v in g.virtualTargets(type, name)) enqueue(v, step);
		if (resolved != null && g.node(resolved)?.isExternal == false) return grown;
		// a type that declares no constructor has a generated one: its initializers, then its superclass's constructor
		if (resolved != null || name != (_shape.constructorName ?? 'new') || g.types.declarationCount(type) <= 0)
			return grown ?? bodyless(g, node.id, type, name, file, span, admitValue);
		for (id in _g.generatedConstructor(g, type)) enqueue(id, step);
		return grown;
	}

	/**
	 * A target whose declaration has no body the graph holds: a field of function type or an extern member
	 * admits the value channel, implicitly-called methods and — for a reflective instantiation — the
	 * constructors; a name no indexed type declares is a blind spot.
	 */
	private function bodyless(
		g: CallGraph, id: String, type: String, name: String, file: String, span: Null<Span>,
		admitValue: (String, String, Null<Span>, String, String) -> Void
	): Null<ReachUnknown> {
		final info: Null<MemberInfo> = g.types.memberOnChain(type, name);
		if (_scope.siteOf(type) == null || info == null)
			return UnresolvedDispatch(file, span, 'a call to `$type.$name`, which no indexed type declares');
		admitValue(id, file, span, type, name);
		return null;
	}

	/**
	 * The admission of a call into target code — `type.name`, invoked at `span` of `file`. Target code may call any
	 * function value it was handed (`values`) and, for a reflective instantiation, any constructor. It also reaches a
	 * program object's members BY NAME — a `toJSON`, a `toString`, a `then` — so every object the call hands it is a
	 * reflective access with a computed name: the members its static type may carry at run time (`memberIdsOf`),
	 * or every function the admission closure holds when that is not known. And a member that returns the language's string
	 * type converts what it is handed, its receiver included, to one: a string conversion of each of them — under the truth
	 * of each value the facts say it is handed that may be an object (`handedConverted`). The built-in array's
	 * own methods and constructor reach no member by name and call only a function value the call hands them; converting the
	 * array converts its elements, of the type it is written with (the compiler's, where the syntax types no receiver).
	 */
	private function externSite(
		g: CallGraph, from: String, file: String, span: Null<Span>, type: String, name: String, caller: Null<String>, declaring: String
	): AdmissionSite {
		// noqa: complexity
		final site: AdmissionSite = {
			from: from,
			file: file,
			span: span,
			kind: 'extern',
			names: [],
			values: true,
			constructors: _g.instantiates(type, name),
			always: false,
			implicit: [],
			all: false
		};
		final tree: Null<QueryNode> = g.treeOf(file);
		final source: Null<String> = g.sourceOf(file);
		final call: Null<QueryNode> = span == null || tree == null ? null : invocationAt(tree, span);
		final takesObject: Bool = _g.library.externTakesObject(g, type, name);
		final onInstance: Bool = g.types.memberOnChain(type, name)?.isStatic == false;
		// a construction's children are its arguments alone: it names a type, not a callee
		final constructs: Bool = call?.kind == _shape.newExprKind;
		function hand(t: Null<String>): Void {
			if (t != null && _g.library.inertType(t)) return;
			final members: Null<Array<String>> = t == null ? null : _g.handedMemberIds(g, t);
			if (members == null) {
				site.all = true;
				return;
			}
			final ids: Array<String> = site.ids ?? [];
			ids.pushAllUnique(members);
			site.ids = ids;
		}
		// the built-in array's own methods, its constructor among them, reach what they hold or are handed only by converting
		// it to a string (the implicit site below) or by calling a function value the call hands them: no member by name, of an
		// element or of the array, and no function value it was handed before
		final arrayOwn: Bool = (_shape.arrayTypeNames ?? []).contains(type) && (
			(_shape.execution?.nonMutatingArrayMethods ?? []).contains(name)
			|| (_shape.execution?.mutatingArrayMethods ?? []).contains(name)
			|| name == (_shape.constructorName ?? 'new')
		);
		if (arrayOwn) site.values = _g.library.callsItsArgument(g, type, name);
		// target code handed an object carrying the member may write it by its name — a blind spot, as at a code site — unless it
		// writes no member by name: the built-in array's own methods, which store and convert what they hold, a call known to run
		// no code of the program's (`LibraryCalls.runsNoUserCode`), and a reflective access by a name, which the walk judges by the
		// name it is handed (`ExecutionShape.reflectiveNameCalls`, `ReachHazard.ReflectiveName`)
		final reflective: Map<String, Int> = _shape.execution?.reflectiveNameCalls ?? [];
		final namesNoMember: Bool = arrayOwn || _g.library.runsNoUserCode(g, type, name, true) || reflective.exists('$type.$name');
		// read by the syntax: a value its type may carry the member in, or a primitive once an object carrying it left the type
		// system, which the syntax then reads as one that may be anything
		function carried(t: Null<String>): Void {
			if (namesNoMember || (t != null && _carriers.primitive(t) && !ownerMayHaveEscaped(declaring))) return;
			if (_carriers.relation(t, declaring) != CannotCarry) site.blind = true;
		}
		final returned: Null<String> = g.types.memberOnChain(type, name)?.returnNominal;
		final stringType: Null<String> = _g.library.stringTypeName();
		// under the truth the compiler says what the caller's calls of it hand its target code, the receiver included, wherever
		// the syntax sees the call or not: read positively (`externHanded`), it replaces the syntax's reading of the arguments.
		// The built-in array's own methods call only a function value they are handed, and reach a member by name only converting
		// what they hold to a string
		final handed: Null<NativeHands> = externHanded(g, caller, type, name, declaring);
		if (handed?.blind == true && !namesNoMember) site.blind = true;
		if (handed != null && !arrayOwn) site.values = handed.values;
		if (handed != null && returned != null && returned == stringType) {
			// what its target code converts is what the facts say the calls hand it
			final converted: Array<Null<String>> = handedConverted(g, handed, arrayOwn);
			// with no place to name, a conversion of what may be an object runs what it may
			if (span == null && converted.length > 0) site.all = true;
			if (span != null && converted.length > 0) {
				final callSpan: Span = span;
				site.implicit.push({
					family: Text,
					span: callSpan,
					types: converted,
					exact: false
				});
			}
		}
		if (handed != null && !arrayOwn) {
			final types: Null<Array<String>> = handed.types;
			if (types == null)
				site.all = true
			else
				for (t in types) hand(t);
		}
		if (call == null || tree == null || source == null || (!constructs && call.children.length == 0)) {
			// the site is not in code the analysis read: nothing narrows what the call is handed, its receiver included
			if (handed == null) site.all = takesObject || onInstance;
			if (handed == null && (takesObject || onInstance)) carried(null);
			return site;
		}
		final args: Array<QueryNode> = constructs ? call.children : call.children.slice(1);
		final callee: Null<QueryNode> = constructs ? null : call.children[0];
		final receiver: Null<QueryNode> = callee != null && _hazards.isAccess(callee.kind) && callee.children.length > 0
			? callee.children[0] : null;
		final lambdas: Array<String> = _shape.lambdaKinds ?? [];
		// a literal is no object, whatever the syntax reads the type of what else is handed as
		final literals: Array<String> = (_shape.inlineConstantLiteralKinds ?? []).concat(_shape.stringLiteralKinds ?? []);
		if (handed == null && takesObject) for (arg in args) if (!lambdas.contains(arg.kind)) {
			final t: Null<String> = _g.sites.typeOf(file, tree, source, arg);
			if (!literals.contains(arg.kind) && arg.kind != _shape.nullLiteralKind) carried(t);
			if (!arrayOwn) hand(t);
		}
		// an instance member's target code holds its receiver too — a program subclass's `this` when the call is bare —
		// and reaches its members by name as it does an argument's (a native `toJSON` runs `this.toISOString()`). A
		// construction's receiver is the object it makes, an instance of exactly the target class: no program object
		final receiverType: Null<String> = receiver == null
			? TypeResolver.enclosingTypeDeclAt(tree, call.span?.from ?? 0)?.name
			: _g.sites.typeOf(file, tree, source, receiver);
		if (handed == null && onInstance && !constructs) carried(receiverType);
		if (handed == null && onInstance && !arrayOwn && !constructs) hand(receiverType);
		// a type taking type parameters is a container whose elements a conversion reaches too: any
		function containerFree(t: Null<String>): Null<String> {
			return t == null || g.types.generics.typeParamsOf(t).length > 0 ? null : t;
		}
		final at: Null<Span> = call.span;
		// what a value is typed: its syntax's reading, else — under the truth — the type the compiler gave it there
		final readTree: QueryNode = tree;
		final readSource: String = source;
		function typed(n: QueryNode): Null<String> {
			final at: Null<Span> = n.span;
			final own: Null<String> = _g.sites.typeOf(file, readTree, readSource, n);
			return own ?? (at == null || _scope.facts?.truth != true ? null : _scope.facts?.typeOfExpressionAt(file, at));
		}
		// what converting a value converts: an array the built-in array's own method holds, its elements
		function convertedType(n: QueryNode): Null<String> {
			final t: Null<String> = typed(n);
			final element: Null<String> = n == receiver && arrayOwn && t != null ? elementType(t) : null;
			return containerFree(element ?? t);
		}
		if (handed == null && returned != null && returned == stringType && at != null) {
			final converted: Array<QueryNode> = receiver == null ? args : [receiver].concat(args);
			final callSpan: Span = at;
			site.implicit.push({
				family: Text,
				span: callSpan,
				types: converted.map(convertedType),
				exact: false
			});
		}
		return site;
	}

	/**
	 * The operands of the string conversion the target code of an extern member returning a string makes, read off what the
	 * facts say its calls hand it (`externHanded`): each value that may be an object, of the type its source spells
	 * (`NativeHands.types`) — of the built-in array's own method (`arrayOwn`), the elements of the array, which it converts in
	 * turn — and any (null) for one of a type no source spells, or of a type taking type parameters, a container whose
	 * elements a conversion reaches too. A value that is no object converts none (`NativeSiteReach.take`: where every build
	 * converts what lands in an array of strings, it holds strings alone).
	 */
	private function handedConverted(g: CallGraph, handed: NativeHands, arrayOwn: Bool): Array<Null<String>> {
		final types: Null<Array<String>> = handed.types;
		return types == null ? [null] : [ for (t in types) {
			final converted: String = (arrayOwn ? elementType(t) : null) ?? t;
			final nominal: String = NominalTypes.outerNominalOf(converted, _scope.plugin.typeSyntax) ?? converted;
			g.types.generics.typeParamsOf(nominal).length > 0 ? null : converted;
		} ];
	}

	/**
	 * What the calls of the extern member `type.name` in the code of the graph node `caller` hand its target code, where the
	 * compiler facts are the truth (`FactsView.externCalls`): each value an argument hands it and each call's receiver, read
	 * positively (`NativeSiteReach.take`) — any object (`types` null) once one of them may be an object carrying a member of
	 * a type `declaring` declares, which the target code may then write by its name (`NativeHands.blind`): one of any type that
	 * is an object once such an object left the type system, one of a type carrying the member while none did. Null — the
	 * syntax reads the call — without the truth or a caller, when a declaration of the caller is not faceted or a fact there
	 * has no place, and when its facts hold no call of the member.
	 */
	private function externHanded(g: CallGraph, caller: Null<String>, type: String, name: String, declaring: String): Null<NativeHands> {
		final view: Null<FactsView> = _scope.facts;
		if (view == null || !view.truth || caller == null) return null;
		final facts: FactsView = view;
		final targets: Array<String> = [ for (id in facts.bySimpleName()[type] ?? []) '$id.$name' ];
		final declared: Array<FnDeclaration> = g.declarationsOf(caller);
		if (targets.length == 0 || declared.length == 0) return null;
		final handed: Array<Null<String>> = [];
		var count: Int = 0;
		for (d in declared) {
			final read: Null<ExternCalls> = facts.externCalls(g, d.file, d.span, targets, caller);
			if (read == null) return null;
			for (h in read.handed) handed.push(h);
			for (r in read.receivers) handed.push(r);
			count += read.count;
		}
		if (count == 0) return null;
		final sites: NativeSiteReach = nativeSites(facts);
		final escaped: Bool = ownerMayHaveEscaped(declaring);
		final any: Bool = anyMayHaveEscaped();
		final into: NativeHands = { types: [], values: false };
		// a value that may be an object carrying the member: one of any type once such an object left the type system, one of a
		// type that carries it while none did — a value no object by its type then holds only one that left it
		function take(text: Null<String>): Void {
			if (text == null) return;
			final read: Null<FactsType> = FactsTypeTree.read(text);
			if (read == null || !sites.take(read, escaped, any, into)) {
				into.types = null;
				into.values = true;
				into.blind = true;
			} else if (!escaped && !facts.unchecked().byType(read) && declaredCarrier(g, read, declaring)) {
				into.blind = true;
			}
		}
		for (h in handed) take(h);
		return into;
	}

	/**
	 * Whether a value of the facts type `t` may be or hold an object carrying a member of the type `declaring` while none left
	 * the type system: a type it is written with — itself or a type argument, whose values it may hold — is one carrying it
	 * (`ValueCarriers.declaredValueTypes`) or a supertype of one, or those are not known. A catch-all, a structure and a
	 * function type hold only what left it.
	 */
	private function declaredCarrier(g: CallGraph, t: FactsType, declaring: String): Bool {
		final owners: Null<Array<String>> = _carriers.declaredValueTypes(declaring);
		if (owners == null) return true;
		final related: Array<String> = owners.copy();
		var i: Int = 0;
		while (i < related.length) for (s in g.types.supertypesOf(related[i++])) related.pushUnique(s);
		function carries(type: FactsType): Bool {
			return switch type {
				case Named(id, args):
					related.contains(FactsView.simpleSource(id) ?? '') || args.exists(carries);
				case _: false;
			};
		}
		return carries(t);
	}

	/** The element type of a value typed `type` when that is the built-in array type written with it (`Array<T>`), else null. */
	private function elementType(type: String): Null<String> {
		return NominalTypes.elementTypeSourceOf(
			type, [ for (name in _shape.arrayTypeNames ?? []) name => 0 ],
			_shape.memberTransparentWrapperTypeNames ?? [], _scope.plugin.typeSyntax
		);
	}

	/** The call or constructor node of `tree` spanning exactly `span` — a chained call starting there is another node. */
	private function invocationAt(tree: QueryNode, span: Span): Null<QueryNode> {
		var found: Null<QueryNode> = null;
		function walk(node: QueryNode): Void {
			final s: Null<Span> = node.span;
			if (found != null || (s != null && (span.from < s.from || span.from >= s.to))) return;
			if (s != null && s.from == span.from && s.to == span.to && (node.kind == _shape.callKind || node.kind == _shape.newExprKind)) {
				found = node;
				return;
			}
			for (c in node.children) walk(c);
		}
		walk(tree);
		return found;
	}

	/**
	 * Whether toucher `id` is a constructor the walk entered to build a NEW object, and it touches an
	 * instance member only on that object's own `this`: the object under construction is not the one the
	 * entry runs on, so those touches cannot reach it. A static member has no per-object copy and is never
	 * excused.
	 */
	private function freshlyConstructed(g: CallGraph, id: String, step: Null<ReachStep>, scan: MemberTouches, member: MemberRef): Bool {
		if (step == null || (step.kind != EdgeKind.New.label() && step.kind != REFLECTIVE_CONSTRUCTOR) || scan.notOnSelf.exists(id))
			return false;
		return g.node(id)?.name == (_shape.constructorName ?? 'new') && g.types.memberOnChain(member.owner, member.name)?.isStatic == false;
	}

	/** The files of `project` whose text differs from this analysis's, or null when the set of files itself differs. */
	private function changedFiles(project: Array<{ file: String, source: String }>): Null<Array<{ file: String, source: String }>> {
		if (project.length != _project.length) return null;
		final out: Array<{ file: String, source: String }> = [];
		for (f in project) {
			final held: Null<String> = _projectSources[f.file];
			if (held == null) return null;
			if (held != f.source) out.push(f);
		}
		return out;
	}

	/**
	 * Take the new text of `changed` into this analysis when none of them changed a declaration (`signatureOf`):
	 * the graph re-reads just those files and every cache over them is dropped. False, touching nothing, when one
	 * did, or when one holds a declaration of a graph node another file declares too (`ReachGraph.foldsAcrossFiles`) —
	 * the caller builds a new analysis.
	 */
	private function refresh(changed: Array<{ file: String, source: String }>): Bool {
		if (_g.foldsAcrossFiles(changed)) return false;
		final infos: Array<FileInfo> = [];
		for (f in changed) {
			final before: Null<FileInfo> = _index.fileInfo(f.file);
			final after: Null<FileInfo> = IndexScope.over([f], _plugin).fileInfo(f.file);
			if (before == null || after == null) return false;
			final rebuilt: FileInfo = after;
			if (signatureOf(before) != signatureOf(rebuilt)) return false;
			infos.push(rebuilt);
		}
		for (f in changed) {
			_projectSources[f.file] = f.source;
			_scope.sources[f.file] = f.source;
			for (i in 0..._project.length) if (_project[i].file == f.file) _project[i] = { file: f.file, source: f.source };
			_hazards.forget(f.file);
			_live.forget(f.file);
		}
		// a value may leave the type system anywhere in a body, and a file may have stopped or started parsing
		_carriers.forget();
		_escapes.forget();
		_g.refresh(changed, infos);
		final configured: Null<MemberReach> = _configured;
		// the analysis under the builds takes the same text, or is dropped and built again on the next escalation
		if (configured != null && !configured.refresh(changed)) {
			_configured = null;
			_configure = _reconfigure;
		}
		return true;
	}

	/** The text of `file` as this analysis read it, or null. */
	private function sourceAt(file: String): Null<String> {
		return _projectSources[file] ?? _g.sourceOf(file) ?? _index.sourceOf(file);
	}

	/**
	 * Every access of `member` by its own name inside `spans` of the library file `file`, with how its value relates to
	 * the member: a field access by its receiver's static type, a bare name that binds to no local by the enclosing type
	 * (a library class may extend a project one). Project files are scanned by `MemberTouchScan`; library code only as
	 * the walk enters it.
	 */
	private function libraryAccesses(
		g: CallGraph, file: String, spans: Array<Span>, member: MemberRef
	): Array<{ span: Span, relation: CarryRelation }> {
		final tree: Null<QueryNode> = g.treeOf(file);
		final out: Array<{ span: Span, relation: CarryRelation }> = [];
		final owner: String = g.types.declaringTypeOf(member.owner, member.name) ?? member.owner;
		if (tree == null) return out;
		final root: QueryNode = tree;
		function walk(node: QueryNode): Void {
			final at: Null<Span> = node.span;
			if (at != null && !spans.exists(s -> at.to > s.from && at.from < s.to)) return;
			if (node.name == member.name && at != null) {
				if (_hazards.isAccess(node.kind) && node.children.length > 0)
					out.push({ span: at, relation: receiverRelation(g, file, node.children[0], member) });
				else if (node.kind == _shape.identKind && TypeResolver.bindingNodeFrom(member.name, at, root, _shape) == null)
					out.push({ span: at, relation: _carriers.relation(TypeResolver.enclosingTypeDeclAt(root, at.from)?.name, owner) });
			}
			for (c in node.children) walk(c);
		}
		walk(root);
		return out;
	}

	/**
	 * Whether the value `receiver` of library code in `file` evaluates to may be an object carrying `member`, by its
	 * static type (`ValueCarriers.relation`); an untyped receiver, or none, may be anything.
	 */
	private function receiverRelation(g: CallGraph, file: String, receiver: Null<QueryNode>, member: MemberRef): CarryRelation {
		final tree: Null<QueryNode> = g.treeOf(file);
		final source: Null<String> = g.sourceOf(file);
		if (tree == null || source == null || receiver == null) return MayCarry;
		final owner: String = g.types.declaringTypeOf(member.owner, member.name) ?? member.owner;
		return _carriers.relation(_g.sites.typeOf(file, tree, source, receiver), owner);
	}

	/**
	 * What the native site `x`, read where the compiler facts are the truth, may do to the member `names` spell, of a type
	 * `declaring` declares (`NativeSiteReach`): an object carrying it may have left the type system when the escapes are not
	 * known, or a type a value of which carries it (`ValueCarriers.declaredValueTypes`) escaped.
	 */
	private function nativeVerdict(x: NativeFact, names: Array<String>, declaring: String): NativeVerdict {
		final view: Null<FactsView> = _scope.facts;
		if (view == null) return Blind;
		final sites: NativeSiteReach = nativeSites(view);
		return sites.judge(x, names, ownerMayHaveEscaped(declaring), anyMayHaveEscaped());
	}

	/** What native sites may do to a member under the truth (`NativeSiteReach`), read off `view`; built on first need. */
	private function nativeSites(view: FactsView): NativeSiteReach {
		final sites: NativeSiteReach = _nativeSites ?? new NativeSiteReach(view);
		_nativeSites = sites;
		return sites;
	}

	/**
	 * Whether an object carrying a member of a type `declaring` declares may have left the type system: the escapes are not
	 * known, or a type a value of which carries it (`ValueCarriers.declaredValueTypes`) escaped.
	 */
	private function ownerMayHaveEscaped(declaring: String): Bool {
		final owners: Null<Array<String>> = _carriers.declaredValueTypes(declaring);
		final escaped: Null<Array<String>> = _escapes.escaped();
		final known: Array<String> = escaped ?? [];
		return owners == null || escaped == null || owners.exists(o -> known.contains(o));
	}

	/** Whether any object may have left the type system: the escapes are not known, or name a type (`ValueEscapes.escaped`). */
	private function anyMayHaveEscaped(): Bool {
		final escaped: Null<Array<String>> = _escapes.escaped();
		return escaped == null || escaped.length > 0;
	}

	/**
	 * Whether code may obtain the method `node` as a value of no type: as the compiler facts say, where they are the truth
	 * (`FunctionValueTypes.obtainedUntyped`), else as its syntax does (`readByName`).
	 */
	private function obtainedUntyped(g: CallGraph, node: FnNode): Bool {
		return _scope.facts?.truth == true ? functionValues()?.obtainedUntyped(g, node.id) == true : readByName(g, node);
	}

	/**
	 * Whether code the graph holds may obtain the method `node` as a value of no type, read off its syntax: a reflective
	 * access naming it — or computing a name — or a read of its name off a receiver the graph cannot type
	 * (`CallGraph.unresolvedAccess`), anywhere (`reflectedNames`). Where the compiler facts are the truth, they say instead
	 * (`FunctionValueTypes.obtainedUntyped`).
	 */
	private function readByName(g: CallGraph, node: FnNode): Bool {
		final name: Null<String> = node.name;
		if (name == null || node.id.indexOf(FactsView.NESTED_MARK) >= 0) return false;
		final read: ReflectedNames = reflectedNames(g);
		return read.any || read.names.exists(name);
	}

	/**
	 * The names code the graph holds reads by reflection or off a receiver it cannot type, and whether some reflective access
	 * computes the name; read again once the graph holds more files or unresolved accesses.
	 */
	private function reflectedNames(g: CallGraph): ReflectedNames {
		final held: Array<{ file: String, source: String, tree: QueryNode }> = g.heldFiles();
		final known: Null<ReflectedNames> = _reflected;
		if (known != null && known.files == held.length && known.accesses == g.unresolvedAccess.length) return known;
		final out: ReflectedNames = {
			names: [],
			any: false,
			files: held.length,
			accesses: g.unresolvedAccess.length
		};
		for (f in held) for (h in _hazards.hazardsIn(f.file, f.tree, f.source, new Span(0, f.source.length))) switch h.kind {
			case ReflectiveName(literal):
				if (literal == null)
					out.any = true
				else
					out.names[literal] = true;
			case _:
		}
		for (a in g.unresolvedAccess) if (!a.write) out.names[a.member] = true;
		_reflected = out;
		return out;
	}

	/**
	 * Which functions a call of a value of a type may run, read off the compiler facts (`FunctionValueTypes`): null without
	 * them, when every function value is admitted.
	 */
	private function functionValues(): Null<FunctionValueTypes> {
		final held: Null<FactsView> = _scope.facts;
		if (held == null) return null;
		final view: FactsView = held;
		final made: FunctionValueTypes = _functionValues ?? new FunctionValueTypes(
			view, _scope, _escapes.escapedFunctions, _escapes.escapedIds, _escapes.parameterBindings, () -> _g.methodValues(view)
		);
		_functionValues = made;
		return made;
	}

	/**
	 * The admission of the target code at `span` of `file`, which reaches no object carrying the member: it may call the
	 * function values it is handed or an object it is handed holds (`values`), a member by its name of each object it is handed
	 * — of the types `types` spell, or of any when null (`ReachGraph.handedMemberIds`) — and what each class its text names
	 * (`classes`, typed ids) holds globally: its statics, its constructor, an instance's members (`ReachGraph.namedClassIds`).
	 */
	private function nativeSite(
		g: CallGraph, from: String, file: String, span: Span, types: Null<Array<String>>, values: Bool, classes: Array<String>
	): AdmissionSite {
		final out: AdmissionSite = site(from, file, span, 'native', [], values);
		final ids: Array<String> = [];
		final named: Array<Null<String>> = classes.map(FactsView.simpleSource);
		for (c in named) {
			final members: Null<Array<String>> = c == null ? null : _g.namedClassIds(g, c);
			if (members == null) {
				out.all = true;
				return out;
			}
			ids.pushAllUnique(members);
		}
		if (types != null) for (t in types) {
			final members: Null<Array<String>> = _g.handedMemberIds(g, t);
			if (members == null) {
				out.all = true;
				return out;
			}
			ids.pushAllUnique(members);
		}
		if (types == null)
			out.all = true
		else
			out.ids = ids;
		return out;
	}

	/**
	 * Why a member whose value is shared at `at` may be changed through another name while `entry` runs, or null when
	 * nothing `entry` runs changes any array but one it built itself. Only an ARRAY member entered as a region is asked
	 * that way (`answerLocal` asks the same of a shared local); any other shared member stays an `Escape`.
	 */
	private function sharedMemberChange(g: CallGraph, entry: ReachEntry, at: Occurrence, isArray: Bool): Null<ReachUnknown> {
		final escape: ReachUnknown = Escape(at.file, at.span);
		if (!isArray) return escape;
		return switch entry {
			case Calls(_, _): escape;
			case Region(file, region):
				final tree: Null<QueryNode> = g.treeOf(file);
				final source: Null<String> = _projectSources[file];
				final fn: Null<QueryNode> = tree == null ? null : enclosingFunctionNode(tree, region);
				if (tree == null || source == null || fn == null) return escape;
				final rebuilt: Null<ReachUnknown> = entryRewritten(g, file, [region]);
				if (rebuilt != null) return rebuilt;
				final blind: Null<ReachUnknown> = firstBlind(file, liveHazards(file, tree, source, region))
					?? _scope.facts?.blindIn(file, region);
				if (blind != null) return blind;
				// a project file that did not parse may hold a function the language calls implicitly
				for (skipped in g.skippedFiles) if (_projectSources.exists(skipped)) return SkipParse(skipped);
				final callees: Array<CallEdge> = [];
				final culprit: Null<Span> = regionCulprit(file, tree, source, fn, region, callees);
				if (culprit != null) return Aliased(at.file, at.span, file, culprit);
				// the walk reports the shared value in the file it entered, which is the region's and not the escape's
				switch reachedArrayChange(g, file, tree, region, callees, at.span) {
					case null: null;
					case Aliased(_, shared, culpritFile, changed): Aliased(at.file, shared, culpritFile, changed);
					case AliasedUnread(_, shared, member): AliasedUnread(at.file, shared, member);
					case other: other;
				}
		};
	}

	/**
	 * What each `return` of the function at `span` of `file` hands out (`freshValue`), or null when one of them is not fresh.
	 * A function with no value `return`, or holding code the analysis is blind to, answers null.
	 */
	private function freshReturnsAt(file: String, span: Span, depth: Int): Null<Array<FreshReturn>> {
		final tree: Null<QueryNode> = _g.treeOf(file);
		final source: Null<String> = _projectSources[file];
		if (tree == null || source == null) return null;
		final fn: Null<QueryNode> = enclosingFunctionNode(tree, span);
		if (fn == null || !sameSpan(fn.span, span)) return null;
		if (firstBlind(file, liveHazards(file, tree, source, span)) != null || _scope.facts?.blindIn(file, span) != null) return null;
		final read: QueryNode = tree;
		final text: String = source;
		final ctx: FreshContext = {
			file: file,
			tree: read,
			source: text,
			call: freshCall.bind(file, read, _, depth + 1)
		};
		final out: Array<FreshReturn> = [];
		for (r in valueReturns(fn)) for (value in r.children.slice(0, 1).flatMap(operandValues)) {
			final fresh: Null<FreshReturn> = freshValue(value, ctx, fn, span);
			if (fresh == null) return null;
			out.push(fresh);
		}
		return out.length > 0 ? out : null;
	}

	/** The values `node` may evaluate to: itself, or whichever operand a null coalescing or a conditional picks. */
	private function operandValues(node: QueryNode): Array<QueryNode> {
		final value: QueryNode = BoolExprShape.unwrapParens(node, _shape.parenKind);
		return if (value.kind == _shape.nullCoalesceKind)
			value.children.flatMap(operandValues)
		else if (value.kind == _shape.ternaryKind)
			value.children.slice(1).flatMap(operandValues)
		else
			[value];
	}

	/**
	 * Whether the call `call` of `file` names, by its full path or by a name the file binds to it, a library function listed
	 * as returning a new object (`ExecutionShape.freshReturningStatics`). A path whose head binds a value is none.
	 */
	private function listedFreshCall(file: String, tree: QueryNode, call: QueryNode): Bool {
		final listed: Null<Map<String, Array<String>>> = _shape.execution?.freshReturningStatics;
		final callee: Null<QueryNode> = call.children[0];
		final owner: Null<QueryNode> = callee?.children[0];
		final method: Null<String> = callee?.name;
		if (listed == null || owner == null || method == null) return false;
		final path: Null<String> = SymbolIndexBuilder.dottedPathOf(owner, _shape);
		var head: QueryNode = owner;
		while (head.children.length > 0) head = head.children[0];
		final root: Null<String> = head.name;
		final at: Null<Span> = head.span;
		if (path == null || root == null || at == null) return false;
		if (TypeResolver.bindingNodeFrom(root, at, tree, _shape) != null) return false;
		final info: Null<FileInfo> = _index.fileInfo(file);
		final written: String = path;
		for (type => methods in listed)
			if (methods.contains(method) && (written == type || (info != null && _index.typing.bareBinding(info, written, type) == Same)))
				return true;
		return false;
	}

	/** Start a new question: nothing met yet that would send it to the configured builds (`escalation`). */
	private function startQuestion(): Void {
		_metRawRegion = false;
		_syntaxEntered = false;
		_carriers.startQuestion();
	}

	/**
	 * The analysis for one lint run over `file` (whose current text is `source`): the project is the
	 * report UNION the declared `resolutionRoots` when the run's host declared roots that ALL matched, else
	 * `file` alone with the scope marked unknown; types resolve through the host's resolution index
	 * (libraries included) when there is one. Memoised on the host for the rest of the pass.
	 */
	public static function forRun(plugin: GrammarPlugin, file: String, source: String): MemberReach {
		final host: Null<SymbolIndexHost> = plugin is SymbolIndexHost ? cast plugin : null;
		final scoped: Null<Array<{ file: String, source: String }>> = host?.completeProjectFiles();
		final project: Array<{ file: String, source: String }> = scoped == null
			? [{ file: file, source: source }]
			: scoped.map(f -> f.file == file ? { file: file, source: source } : f);
		if (scoped != null && !project.exists(f -> f.file == file)) project.push({ file: file, source: source });
		// an edit applied earlier in the pass to ANY project file makes the memoised graph describe code that is gone:
		// taken in place when it changed no declaration, else the analysis is rebuilt
		final memo: Null<MemberReach> = host?.memberReach();
		final changed: Null<Array<{ file: String, source: String }>> = memo?.changedFiles(project);
		if (memo != null && changed != null && (changed.length == 0 || memo.refresh(changed))) return memo;
		final index: SymbolIndex = host?.resolutionIndex() ?? IndexScope.over(project, plugin);
		// an analysis reading compiler facts escalates on its first question (`escalation`), which probes the builds: their
		// compiles start now, beside the facts this waits on below, instead of after them
		host?.reachBuildsAhead();
		// the resolution scope is what the project declares, not what its builds compile: only the builds can say that no
		// subtype or override lies outside the index (`configuredFor`)
		final built: MemberReach = new MemberReach(
			plugin, project, index, scoped != null, MAX_LIBRARY_FILES, MAX_VISITED, null, () -> false, FactsView.over(host?.compilerFacts())
		);
		// the builds are probed only once a question needs them (`escalation`), and read the project's text as it is then
		if (host != null) {
			final configure: () -> Null<MemberReach> = configuredFor.bind(plugin, project, scoped != null, host);
			built._configure = configure;
			built._reconfigure = configure;
			built._factsTruthAvailable = built._scope.facts != null;
			if (scoped != null) host.setMemberReach(built);
		}
		return built;
	}

	/**
	 * `forRun` put off to the first ask, the one answer to "this file's reach, built only if somebody needs it": a caller whose
	 * cheaper gates settle everything never builds the call graph, and every ask after the first gets the same analysis.
	 */
	public static function onDemand(plugin: GrammarPlugin, file: String, source: String): () -> MemberReach {
		var built: Null<MemberReach> = null;
		return () -> built = built ?? forRun(plugin, file, source);
	}

	/** Whether `inner` lies within `outer`. */
	private static inline function within(inner: Null<Span>, outer: Span): Bool {
		return inner != null && outer.from <= inner.from && inner.to <= outer.to;
	}

	/** Whether the site `span` is exactly `at`. */
	private static inline function sameSpan(span: Null<Span>, at: Span): Bool {
		return span != null && span.from == at.from && span.to == at.to;
	}

	/**
	 * Whether what the admission `site` lets run may be a function the walk never enters, as it reaches no toucher by an
	 * edge: a function value (a lambda read by its syntax, a library function such as `Std.string`), a reflectively
	 * constructed object, any code at all. Such a function may run any implicitly-called member on any value it is handed.
	 */
	private static inline function runsUnreadCode(site: AdmissionSite): Bool {
		return !site.always && (site.values || site.all == true || site.constructors);
	}

	/** Whether `site` runs nothing but the function values a call of a value of a function type, no `dynamic` method's, may run. */
	private static inline function onlyValues(site: AdmissionSite): Bool {
		return site.values && site.called != null && site.stored == null && !site.constructors && site.all != true && site.names.length == 0
			&& (site.ids ?? []).length == 0
			&& (site.owned ?? []).length == 0;
	}

	/** The spans of the entry's own code: the region, or each call site. */
	private static function entrySpans(entry: ReachEntry): Array<Span> {
		return switch entry {
			case Region(_, span): [span];
			case Calls(_, sites): [ for (s in sites) if (s.span != null) s.span ];
		};
	}

	/** The tree and text of `file` as the graph holds them, or null when it holds neither. */
	private static function readOf(g: CallGraph, file: String): Null<{ tree: QueryNode, source: String }> {
		final tree: Null<QueryNode> = g.treeOf(file);
		final source: Null<String> = g.sourceOf(file);
		return tree == null || source == null ? null : { tree: tree, source: source };
	}

	/**
	 * Every declaration fact of `fi` a call graph or the reach walk reads, offsets aside: the imports, and each
	 * type's kind, flags, parameters, supertypes, alias target and forwarded members, and its members with their
	 * kinds, modifiers (`dynamic` included), accessors, implicit-call annotations and types. Another file's edges and
	 * unresolved sites were resolved against these facts, so a change to any of them rebuilds the analysis.
	 */
	private static function signatureOf(fi: FileInfo): String {
		final parts: Array<String> = [fi.pkg, fi.module];
		for (group in [fi.imports].concat(fi.ambientImports.map(g -> g.imports))) for (imp in group)
			parts.push('import ${imp.kind} ${imp.raw} ${imp.alias} ${imp.aliasTarget}');
		for (t in fi.types) {
			parts.push(
				'type ${t.name} ${t.kind} ${t.isExtern} ${t.isPrivate} ${t.typeParamNames} ${t.supertypesWritten} ${t.interfaces} '
				+ '${t.aliasTargetRaw} ${t.branches.map(b -> b.aliasTargetRaw)} ${t.hasBuild} ${t.hasAutoBuild} ${t.hasRtti} ${t.hasKeep} '
				+ '${t.constructsFromLiteral} ${t.isAnonStruct} ${t.abstractForwardUnderlying} ${t.forwardedMembers} '
				+ '${t.aliasTargetNominal} ${t.abstractSelfRebind}'
			);
			for (m in t.members)
				parts.push(
					'member ${m.name} ${m.kind} ${m.isStatic} ${m.isInline} ${m.isMacro} ${m.isOverride} ${m.visibility} '
					+ '${m.hasGetter} ${m.hasSetter} ${m.isImplicitCall} ${m.isImplicitConversion} ${m.operatorOverloads} ${m.typeSource} '
					+ '${m.returnNominal} ${m.paramTypeSources} ${m.guarded} ${m.isDynamic} ${m.implicitCallMetas}'
				);
		}
		return parts.join('\n');
	}

	/**
	 * The index over the project and exactly the library files the configured builds parse (`ReachBuilds.library`):
	 * other library code runs in none of the builds an answer must hold under, and the copy of a std type a build
	 * compiles — a target's own `_std` one — is the one the walk must read. A compiled file that is a project file
	 * stays the project's.
	 */
	private static function compiledIndex(
		project: Array<{ file: String, source: String }>, builds: ReachBuilds, plugin: GrammarPlugin
	): SymbolIndex {
		final cwd: String = Sys.getCwd();
		final projectPaths: Map<String, Bool> = [ for (f in project) FileIdentity.canonical(cwd, f.file) => true ];
		final library: Array<{ file: String, source: String }> = [ for (f in builds.library) if (!projectPaths.exists(f.file)) f ];
		return IndexScope.over(project.concat(library), plugin, library.map(f -> f.file));
	}

	// -- locals -----------------------------------------------------------------------------------

	/** The first blind spot among `hazards` of `file` — anything but an array change and a literal reflective name. */
	private static function firstBlind(file: String, hazards: Array<ReachHazard>): Null<ReachUnknown> {
		for (h in hazards) switch h.kind {
			case Native:
				return NativeCode(file, h.span);
			case Untyped:
				return Untyped(file, h.span);
			case Opaque:
				return OpaqueCond(file, h.span);
			case Unmodelled(kind):
				return Unmodelled(file, h.span, kind);
			case ReflectiveName(null):
				return DynamicName(file, h.span);
			case ReflectiveName(_), ArrayChange:
		}
		return null;
	}

	/** One admission of the walk: the site, and which functions it may enter. */
	private static function site(
		from: String, file: String, span: Null<Span>, kind: String, names: Array<String>, values: Bool
	): AdmissionSite {
		return {
			from: from,
			file: file,
			span: span,
			kind: kind,
			names: names,
			values: values,
			constructors: false,
			always: false,
			implicit: []
		};
	}

	/**
	 * The graph facts of `file` whose site `keep` admits, and those with no site of the nodes `spliced` names (`splicedInto`)
	 * that may run at one of `spans` (`splicedAt`).
	 */
	private static function seedsWhere(
		g: CallGraph, file: String, region: Null<Span>, keep: Null<Span> -> Bool, spliced: Array<String>, spans: Array<Span>
	): Seeds {
		function admits(from: String, span: Null<Span>, where: Null<SplicedSite>): Bool
			return keep(span) || (span == null && spliced.contains(from) && splicedAt(where, spans));
		return {
			file: file,
			region: region,
			edges: [ for (e in g.edges) if (e.file == file && e.kind != Contains && admits(e.from, e.span, e.spliced)) e ],
			unresolved: [ for (u in g.unresolved) if (u.file == file && admits(u.from, u.span, u.spliced)) u ],
			access: [ for (a in g.unresolvedAccess) if (a.file == file && admits(a.from, a.span, a.spliced)) a ]
		};
	}

	/**
	 * Whether what the facts filed off a body spliced in at `where` may run at one of `spans`: a site of its splice meets
	 * one, or no site is known — code no inlined call's body holds, or a fact filed without one, may run anywhere in its
	 * function.
	 */
	private static function splicedAt(where: Null<SplicedSite>, spans: Array<Span>): Bool {
		final sites: Null<Array<Span>> = where?.sites;
		return sites == null || sites.exists(s -> spans.exists(r -> s.from < r.to && r.from < s.to));
	}

	/** The path the walk took to `id`, ending with the touch it found there. */
	private static function pathTo(reach: Map<String, Null<ReachStep>>, id: String, touch: Null<Occurrence>): Array<ReachStep> {
		final path: Array<ReachStep> = [];
		var cursor: String = id;
		final seen: Array<String> = [];
		while (!seen.contains(cursor)) {
			seen.push(cursor);
			final step: Null<ReachStep> = reach[cursor];
			if (step == null) break;
			path.unshift(step);
			cursor = step.from;
		}
		if (touch != null) path.push({
			from: id,
			to: id,
			kind: 'touch',
			file: touch.file,
			span: touch.span
		});
		return path;
	}

	/**
	 * The analysis of `project` under the builds `host`'s configured compiler oracles describe (`ReachDefinesProbe`), over
	 * exactly the library files they compile (`compiledIndex`); null when the run has none. Its classpath is complete when
	 * that index declares every type the builds typed (`declaresEveryType`).
	 */
	private static function configuredFor(
		plugin: GrammarPlugin, project: Array<{ file: String, source: String }>, scopeKnown: Bool, host: SymbolIndexHost
	): Null<MemberReach> {
		final builds: Null<ReachBuilds> = host.reachBuilds();
		if (builds == null) return null;
		final compiled: ReachBuilds = builds;
		final index: SymbolIndex = compiledIndex(project, compiled, plugin);
		return new MemberReach(
			plugin, project.copy(), index, scopeKnown, MAX_LIBRARY_FILES, MAX_VISITED, compiled.configurations,
			declaresEveryType.bind(compiled, index), FactsView.over(host.compilerFacts()), compiled.reflectiveClasses,
			compiled.reflectiveMethodHolders
		);
	}

	/**
	 * The outer type a facts type string names, by its simple name: `Array` for `Array<Int>`, `Map` for `haxe.ds.Map<K,V>`;
	 * empty for a type that names none (a function, a structure, a parameter) or text the facts grammar does not read.
	 */
	private static function outerTypeName(type: String): String {
		return switch FactsTypeTree.read(type) {
			case Named(path, _): SourceText.lastSegment(path);
			case _: '';
		};
	}

	/**
	 * Whether `index` declares every type `builds` typed, in the file the compiler read it from: a type it does not hold
	 * — a file it could not read, a type a macro defined — may be a subtype or an override nothing here can see.
	 */
	private static function declaresEveryType(builds: ReachBuilds, index: SymbolIndex): Bool {
		final cwd: String = Sys.getCwd();
		final byPath: Map<String, FileInfo> = [ for (fi in index.allFiles()) FileIdentity.canonical(cwd, fi.file) => fi ];
		for (c in builds.configurations) for (t in c.types) {
			final declaring: Null<FileInfo> = byPath[t.file];
			if (declaring == null || !declaring.types.exists(d -> d.name == t.name)) return false;
		}
		return true;
	}

}
