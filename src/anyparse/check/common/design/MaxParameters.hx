package anyparse.check.common.design;

import anyparse.check.Check.ConfigAware;
import anyparse.check.Check.DefaultOff;
import anyparse.check.Check.NoAutofix;
import anyparse.check.Check.OptionKeyed;
import anyparse.check.Check.VolatileMessage;
import anyparse.check.scan.CheckScan;
import anyparse.query.ElementSpan;
import anyparse.query.IndexScope;
import anyparse.query.MemberBranchScan;
import anyparse.query.ShapeVocab;
import anyparse.query.SymbolIndex;

/** What one run reads: the grammar's kinds, and the project index, built when a finding first needs a supertype. */
private typedef ParameterSeams = {
	final shape: RefShape;
	final functionKinds: Array<String>;
	final paramKinds: Array<String>;
	final modifierKinds: Array<String>;
	final project: () -> SymbolIndex;
};

/** One file of the run: its path, the `#if` branch seams of its member runs, and the maximum its project declares. */
private typedef ParameterScan = { final file: String; final branches: MemberBranchSeams; final max: Int; };

/**
 * Flags a NAMED function — a method, a constructor, a module-level or a local function — that declares more parameters
 * than the project allows. `Severity.Info`.
 *
 * A long parameter list is a value nobody named: every caller repeats it in order, and two neighbours of one type can be
 * swapped unseen. A structure type carries the same values by name.
 *
 * ## The count
 *
 * Every parameter counts, optional and rest ones too. Parameters under conditional compilation count as the widest
 * single build takes them: branches of one region exclude each other, so they are never added up.
 *
 * ## Signatures fixed elsewhere are not reported
 *
 * An `override`, anything declared `extern` or inside an extern type, and a method a supertype declares without the
 * `override` keyword — an interface's, an abstract class's. The declaration that fixes the signature is reported itself.
 * The supertypes are read over the whole project, so linting one file answers as linting all of them; an interface the
 * project does not hold may declare any method, so a type implementing one has only its constructor and statics judged.
 *
 * ## Off by default, and no autofix
 *
 * `DefaultOff`: the maximum is a project's own judgement, declared as `"max-parameters": { "enabled": true, "max": N }`.
 * A lambda is not judged, since the type it is assigned to fixes its arity.
 */
@:nullSafety(Strict)
final class MaxParameters extends RuleBase implements ConfigAware implements DefaultOff implements NoAutofix implements OptionKeyed
		implements VolatileMessage {

	/** This check's `id()`, and the `rule` every finding carries. */
	private static inline final RULE_ID: String = 'max-parameters';

	/** The most parameters a function may declare where the project says nothing: the default of checkstyle's `ParameterNumber`. */
	private static inline final DEFAULT_MAX: Int = 7;

	/** The `apq.json` option a project overrides the default with. */
	private static final MAX_KEY: String = 'max';

	/** What precedes the count in a message, and the anchor `messageIdentity` masks the count behind. */
	private static final COUNT_LEAD: String = ' declares ';

	/** The linter's memoised per-file config resolver; null when run outside it (falls back to `LintConfig.discover`). */
	private var _resolveConfig: Null<(String) -> LintConfig> = null;

	public function new() {
		super(RULE_ID, 'a function declaring more parameters than the project allows', RuleCategory.Design);
	}

	public function setConfigResolver(resolve: Null<(String) -> LintConfig>): Void {
		_resolveConfig = resolve;
	}

	/** Mask the function's own count; the maximum after it is a threshold and stays. */
	public function messageIdentity(message: String): String {
		return MessageMask.maskAfter(message, COUNT_LEAD);
	}

	public function run(files: Array<{ file: String, source: String }>, plugin: GrammarPlugin): Array<Violation> {
		final seams: ParameterSeams = seamsOf(files, plugin);
		return RunScan.collect(files, plugin, (entry, tree, out) -> {
			final scan: ParameterScan = {
				file: entry.file,
				branches: MemberBranchScan.seamsOf(seams.shape, entry.source, ElementSpan.lazyRegions(entry.source, plugin)),
				max: LintConfig.resolveWith(_resolveConfig, entry.file).intOption(RULE_ID, MAX_KEY) ?? DEFAULT_MAX
			};
			walk(tree, [], scan, seams, out);
		});
	}

	/** No edit: which parameters belong together, and the name of the type that carries them, are the author's. */
	public function fix(source: String, violations: Array<Violation>, plugin: GrammarPlugin, ?index: SymbolIndex): Array<FixEdit> {
		return [];
	}

	public function noAutofixReason(): String {
		return 'which parameters belong together, and what the type carrying them is called, is a design decision';
	}

	public function acceptedOptions(): Array<String> {
		return [MAX_KEY];
	}

	/**
	 * The kinds this rule reads; a grammar that names no function or no parameter kind has nothing to report.
	 */
	private static function seamsOf(files: Array<{ file: String, source: String }>, plugin: GrammarPlugin): ParameterSeams {
		final shape: RefShape = plugin.refShape();
		final lambdas: Array<String> = shape.lambdaKinds ?? [];
		return {
			shape: shape,
			functionKinds: ShapeVocab.functionLikeKinds(shape).filter(k -> !lambdas.contains(k)),
			paramKinds: shape.paramKinds ?? [],
			modifierKinds: CheckScan.modifierKinds(shape),
			project: IndexScope.project.bind(files, plugin)
		};
	}

	/**
	 * Report every function under `node` past the maximum, nested ones included; `hosts` are the nodes around it, outermost first.
	 */
	private static function walk(
		node: QueryNode, hosts: Array<QueryNode>, scan: ParameterScan, seams: ParameterSeams, out: Array<Violation>
	): Void {
		if (seams.functionKinds.contains(node.kind)) {
			final count: Int = parameterCount(node, scan.branches, seams.paramKinds);
			if (count > scan.max && !signatureFixedElsewhere(node, hosts, scan, seams)) out.push({
				file: scan.file,
				span: node.span,
				rule: RULE_ID,
				severity: Severity.Info,
				message: 'function \'${node.name ?? '<anonymous>'}\'$COUNT_LEAD$count parameters (max ${scan.max})'
				+ ' — a structure type would carry them by name'
			});
		}
		// a conditional region is no host of its own: `modifiersBefore` reads through it from the node around it
		final inner: Array<QueryNode> = node.kind == seams.shape.conditionalMemberKind ? hosts : hosts.concat([node]);
		for (child in node.children) walk(child, inner, scan, seams, out);
	}

	/** How many parameters `fn` takes in the build that gives it the most. */
	private static function parameterCount(fn: QueryNode, branches: MemberBranchSeams, paramKinds: Array<String>): Int {
		return MemberBranchScan.fold(
			branches, fn.children, 0, (count, child) -> paramKinds.contains(child.kind) ? count + 1 : count,
			(a, b) -> Std.int(Math.max(a, b))
		);
	}

	/** Whether `fn`'s parameter list is dictated by another declaration: see the class doc. */
	private static function signatureFixedElsewhere(
		fn: QueryNode, hosts: Array<QueryNode>, scan: ParameterScan, seams: ParameterSeams
	): Bool {
		final shape: RefShape = seams.shape;
		for (i in 1...hosts.length)
			if (modifiersBefore(hosts[i], hosts[i - 1], scan, seams).exists(m -> m.kind == shape.externModifierKind)) return true;
		final host: QueryNode = hosts[hosts.length - 1];
		// a member opening with `final` holds the modifiers written after it
		final own: Array<QueryNode> = modifiersBefore(fn, host, scan, seams).concat(fn.children);
		return own.exists(m -> m.kind == shape.overrideModifierKind || m.kind == shape.externModifierKind)
			|| (!own.exists(m -> m.kind == shape.staticModifierKind) && supertypeDeclares(host.name, fn.name, seams));
	}

	/** The modifiers and annotations standing before `node`, a child of `host`, in any build. */
	private static function modifiersBefore(
		node: QueryNode, host: QueryNode, scan: ParameterScan, seams: ParameterSeams
	): Array<QueryNode> {
		var before: Array<QueryNode> = [];
		MemberBranchScan.eachMember(scan.branches, host, n -> !CheckScan.isLeadingAnnotation(n, seams.modifierKinds), (member, run, _) -> {
			if (member == node) before = run;
		});
		return before;
	}

	/**
	 * Whether a supertype of `type` declares, or may declare, the method `name`; a constructor implements nothing.
	 */
	private static function supertypeDeclares(type: Null<String>, name: Null<String>, seams: ParameterSeams): Bool {
		return type != null && name != null && name != seams.shape.constructorName
			&& !seams.project().typing.members.supertypesDeclareNone(type, name);
	}

}
