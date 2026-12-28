package anyparse.check.haxe.types;

import anyparse.check.Check.ConfigAware;
import anyparse.check.Check.DefaultOff;
import anyparse.check.Check.NoAutofix;
import anyparse.check.Check.OptionKeyed;
import anyparse.check.scan.CalleeResolver;
import anyparse.check.scan.OperandBinder;
import anyparse.query.BoolExprShape;
import anyparse.query.CondRegionLiveness;
import anyparse.query.FileIdentity;
import anyparse.query.ImportBindings;
import anyparse.query.MemberKinds;
import anyparse.query.RefactorSupport;
import anyparse.query.StdResolver;
import anyparse.query.ValueDoors;
import anyparse.query.TypingService as Typing;
import anyparse.check.LintDocuments;
import anyparse.query.SymbolIndex;
import anyparse.query.TypeNameBinding;

private typedef RuntimeScope = {
	final file: FileInfo;
	final tree: QueryNode;
	final shape: RefShape;
	final plugin: GrammarPlugin;
	final index: SymbolIndex;
	final callees: CalleeResolver;
	final members: Map<String, Map<String, Bool>>;
	final macroOnly: Array<Span>;
	final mayImport: Bool;
};

/**
 * The one answer to "which calls use Haxe runtime reflection": a call to a static member of the standard
 * Reflect or Type type that can execute in runtime code. The replacement needs the caller's typed design.
 */
@:nullSafety(Strict)
final class AvoidReflection extends HaxeRule implements ConfigAware implements DefaultOff implements NoAutofix implements OptionKeyed {

	private static inline final RULE_ID: String = 'avoid-reflection';
	private static final ALLOW_KEY: String = 'allow';
	private static final REFLECT_API: String = 'Reflect';
	private static final TYPE_API: String = 'Type';

	private var _resolveConfig: Null<(String) -> LintConfig> = null;

	public function new() {
		super(RULE_ID, 'a runtime call into the Haxe Reflect or Type API', RuleCategory.Types);
	}

	public function setConfigResolver(resolve: Null<(String) -> LintConfig>): Void {
		_resolveConfig = resolve;
	}

	public function acceptedOptions(): Array<String> {
		return [ALLOW_KEY];
	}

	public function noAutofixReason(): String {
		return 'the replacement depends on the types and runtime behavior of the caller';
	}

	public function fix(source: String, violations: Array<Violation>, plugin: GrammarPlugin, ?index: SymbolIndex): Array<FixEdit> {
		return [];
	}

	public function run(files: Array<{ file: String, source: String }>, plugin: GrammarPlugin): Array<Violation> {
		final shape: RefShape = plugin.refShape();
		final resolved: SymbolIndex = IndexScope.lazySymbolIndex(files, plugin)() ?? IndexScope.report(files, plugin);
		var macroModules: Null<Map<String, Bool>> = null;
		// The runtime caller of a macro's helper may sit outside the run, so the graph is the project's, built for a run holding a call.
		function reachedOnlyByMacros(file: String): Bool {
			final known: Map<String, Bool> = macroModules
				?? HaxeMacroReach.onlyMacro(RefactorSupport.resolutionProjectSourcesOf(plugin) ?? files, plugin, resolved);
			macroModules = known;
			return known.exists(file);
		}
		final members: Map<String, Map<String, Bool>> = [
			for (module in [REFLECT_API, TYPE_API])
				module => [ for (member in Typing.standardModuleFunctions(plugin, module)) member => true ]
		];
		return RunScan.collect(files, plugin, (entry, tree, out) -> {
			final indexedInfo: Null<FileInfo> = resolved.fileInfo(entry.file);
			if (indexedInfo == null) return;
			final info: FileInfo = indexedInfo;
			final binder: Null<OperandBinder> = OperandBinder.forFile(plugin, entry.file, entry.source, tree, resolved);
			if (binder == null) return;
			final config: LintConfig = LintConfig.resolveWith(_resolveConfig, entry.file);
			final allow: Array<Null<String>> = allowances(config, entry.file);
			final scope: RuntimeScope = {
				file: info,
				tree: tree,
				shape: shape,
				plugin: plugin,
				index: resolved,
				callees: binder.callees(),
				members: members,
				macroOnly: CondRegionLiveness.deadWithout(entry.source, shape, 'macro', plugin.lexicalRegions(entry.source)),

				mayImport: hasReflectionImport(info)
			};
			final found: Array<Violation> = [];
			walkRuntime(tree, scope, (node, span) -> {
				final callee: QueryNode = BoolExprShape.unwrapParens(node.children[0], shape.parenKind);
				final name: Null<String> = callName(callee, scope);
				if (name != null && !allow.contains(null) && !allow.contains(name)) found.push({
					file: entry.file,
					span: span,
					rule: RULE_ID,
					severity: Severity.Warning,
					message: recommendation(name)
				});
			});
			if (found.length > 0 && !reachedOnlyByMacros(entry.file)) for (v in found) out.push(v);
		});
	}

	private static inline function isApi(path: Null<String>): Bool {
		return path == REFLECT_API || path == TYPE_API;
	}

	private static function walkRuntime(node: QueryNode, scope: RuntimeScope, visit: (QueryNode, Span) -> Void): Void {
		final span: Null<Span> = node.span;
		if (span != null && ReificationScan.insideAny(scope.macroOnly, span)) return;
		if ((scope.shape.opaqueKinds ?? []).contains(node.kind)) return;
		if (span != null && node.kind == scope.shape.callKind && node.children.length > 0) visit(node, span);
		final functions: Array<String> = scope.shape.functionKinds ?? [];
		for (i => child in node.children)
			if (
				!functions.contains(child.kind)
				|| !MemberKinds.macroModifierPrecedes(node.children, i, scope.shape.macroModifierKind, MemberKinds.isMemberDeclNode)
			)
				walkRuntime(child, scope, visit);
	}

	private static function hasReflectionImport(file: FileInfo): Bool {
		return file.imports.concat([ for (group in file.ambientImports) for (imp in group.imports) imp ]).exists(imp -> {
			final path: String = imp.aliasTarget ?? imp.raw;
			return path.startsWith('$REFLECT_API.') || path.startsWith('$TYPE_API.');
		});
	}

	private static function callName(callee: QueryNode, scope: RuntimeScope): Null<String> {
		final member: Null<String> = callee.name;
		final span: Null<Span> = callee.span;
		if (member == null || span == null) return null;
		if (callee.kind == scope.shape.identKind && !scope.mayImport) return null;
		if (callee.kind == scope.shape.fieldAccessKind) {
			if (scope.members[REFLECT_API]?.exists(member) != true && scope.members[TYPE_API]?.exists(member) != true) return null;
			final direct: Null<String> = qualifiedCall(callee, member, scope);
			if (direct != null) return direct;
		}
		final target: Null<ResolvedCallee> = scope.callees.resolve(callee, importsAt(scope, span.from));
		if (callee.kind == scope.shape.fieldAccessKind && target?.extension != true) return null;
		if (target == null || !StdResolver.isStdFile(target.host.file.file)) return null;
		final owner: String = TypeNameBinding.canonicalPath(target.host);
		final method: Null<MemberInfo> = target.members.find(m -> scope.members[owner]?.exists(m.name) == true);
		return method == null ? null : '$owner.${method.name}';
	}

	private static function qualifiedCall(callee: QueryNode, member: String, scope: RuntimeScope): Null<String> {
		if (callee.children.length != 1) return null;
		final receiver: QueryNode = BoolExprShape.unwrapParens(callee.children[0], scope.shape.parenKind);
		final written: Null<String> = receiver.name;
		if (receiver.kind != scope.shape.identKind || written == null) return null;

		final owner: Null<String> = standardReceiver(receiver, written, scope);
		return owner != null && scope.members[owner]?.exists(member) == true ? '$owner.$member' : null;
	}

	private static function standardReceiver(receiver: QueryNode, written: String, scope: RuntimeScope): Null<String> {
		final span: Null<Span> = receiver.span;
		if (span == null) return null;
		final keep: ImportFilter = importsAt(scope, span.from);
		final path: Null<String> = Typing.standardMainAt(written, scope.file, span.from, scope.index, scope.plugin, keep);
		return path != null && isApi(path) && ValueDoors.bindsNoValue(
			receiver, written, span, scope.file, scope.tree, scope.shape, scope.file.file, scope.index, path,
			region -> !ReificationScan.insideAny(scope.macroOnly, region), keep
		)
			? path : null;
	}

	private static function recommendation(name: String): String {
		final alternative: String = if (name.startsWith('Type.enum') || name == 'Reflect.isEnumValue')
			'a typed switch on the enum'
		else if (name.startsWith('Type.create') || name.startsWith('Type.resolve'))
			'a typed factory or registry'
		else
			'a typed interface or hook';
		return 'Runtime reflection via $name. Use $alternative when possible.';
	}

	private static function allowances(config: LintConfig, file: String): Array<Null<String>> {
		return [ for (record in LintDocuments.stringRecords(config.jsonOption(RULE_ID, ALLOW_KEY))) {
			final reason: Null<String> = record['reason']?.trim();
			final path: Null<String> = record['path']?.trim();
			final member: Null<String> = record['member']?.trim();
			if (
				reason != null && reason != ''
				&& (path != null || member != null)
				&& (path == null || (path != '' && FileIdentity.realPath(path) == FileIdentity.realPath(file)))
				&& member != ''
			)
				member;
		} ];
	}

	private static function importsAt(scope: RuntimeScope, at: Int): ImportFilter {
		return ImportBindings.liveAt(scope.file, scope.index.refs.names, at, region -> !ReificationScan.insideAny(scope.macroOnly, region));
	}

}
