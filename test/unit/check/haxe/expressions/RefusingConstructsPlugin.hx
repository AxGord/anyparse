package unit.check.haxe.expressions;

import anyparse.check.Check.FixEdit;
import anyparse.query.AccessorClause;
import anyparse.query.BooleanLogic.BooleanLogicSupport;
import anyparse.query.CanonicalEdit.EditResult;
import anyparse.query.Constructs;
import anyparse.query.ControlFlow.ControlFlowSupport;
import anyparse.query.GrammarPlugin;
import anyparse.query.LexicalRegions.LexRegion;
import anyparse.query.NamingPolicy.NamingSupport;
import anyparse.query.Pattern;
import anyparse.query.QueryNode;
import anyparse.query.SpanTypeInfoProvider;
import anyparse.query.StringFold.StringFoldSupport;
import anyparse.query.TokenSpans.TokenSpan;
import anyparse.query.TypeInfoProvider;
import anyparse.query.TypeSyntax;
import anyparse.runtime.Span;

/**
 * The Haxe builder refusing every type spelled as one of `types`, every member of `members`, when `modifiers` every
 * modifier or constant-keyword edit, when `statements` every statement, run and literal it would build of parts and, when
 * `runs`, every run of statements it would copy and, when `declarations`, every header clause, method signature, parameter,
 * annotation, structure field, type declaration and module and, when `fields`, every property, instantiation and null fallback
 * and, when `references`, every qualifier,
 * string splice, access grant, leading parameter, call frame and case capture and, when `lists`, the list separator and, when
 * `fragments`, every parenthesized fragment, unchecked cast, catch head, plain access, variable type, initial or default value,
 * accessor bypass, assignment head, leading type argument and applied type and, when `uncopied`, the part spelled
 * so where it is copied, a null, a name or a list, the rest delegating.
 */
@:nullSafety(Strict) final class RefusingConstructs implements Constructs {

	private final _inner: Constructs;
	private final _types: Array<String>;
	private final _members: Array<String>;
	private final _modifiers: Bool;
	private final _statements: Bool;
	private final _runs: Bool;
	private final _declarations: Bool;
	private final _fields: Bool;
	private final _references: Bool;
	private final _lists: Bool;
	private final _fragments: Bool;
	private final _uncopied: Null<String>;

	public function new(
		inner: Constructs, types: Array<String>, members: Array<String>, modifiers: Bool = false, statements: Bool = false,
		runs: Bool = false, declarations: Bool = false, fields: Bool = false, references: Bool = false, lists: Bool = false,
		fragments: Bool = false, ?uncopied: String
	) {
		_inner = inner;
		_types = types;
		_members = members;
		_modifiers = modifiers;
		_statements = statements;
		_runs = runs;
		_declarations = declarations;
		_fields = fields;
		_references = references;
		_lists = lists;
		_fragments = fragments;
		_uncopied = uncopied;
	}

	public function copied(source: String, span: Span, kind: ConstructKind): Null<Built> {
		return _runs && kind == Statements ? null : unlessRefused(_inner.copied(source, span, kind));
	}

	public function substituted(source: String, span: Span, part: Span, by: Built, kind: ConstructKind): Null<Built> {
		return _inner.substituted(source, span, part, by, kind);
	}

	public function typeRef(spelled: String): Null<Built> {
		return _types.contains(spelled) ? null : _inner.typeRef(spelled);
	}

	public function functionType(params: Array<Built>, result: Built): Null<Built> {
		return _inner.functionType(params, result);
	}

	public function qualified(owner: Built, name: String): Null<Built> {
		return _members.contains(name) ? null : _inner.qualified(owner, name);
	}

	public function selfMember(name: String): Null<Built> {
		return _members.contains(name) ? null : _inner.selfMember(name);
	}

	public function reference(name: String): Null<Built> {
		return unlessRefused(_inner.reference(name));
	}

	public function call(callee: Built, args: Array<Built>): Null<Built> {
		return _inner.call(callee, args);
	}

	public function lambda(params: Array<String>, body: Built): Null<Built> {
		return _inner.lambda(params, body);
	}

	public function returning(value: Built): Null<Built> {
		return _inner.returning(value);
	}

	public function returningNothing(): Null<Built> {
		return _statements ? null : _inner.returningNothing();
	}

	public function continuing(): Null<Built> {
		return _statements ? null : _inner.continuing();
	}

	public function guard(condition: Built, exit: Built): Null<Built> {
		return _statements ? null : _inner.guard(condition, exit);
	}

	public function conditional(condition: Built, body: Built): Null<Built> {
		return _statements ? null : _inner.conditional(condition, body);
	}

	public function alternative(condition: Built, body: Built, otherwise: Built): Null<Built> {
		return _statements ? null : _inner.alternative(condition, body, otherwise);
	}

	public function assignment(target: Built, value: Built): Null<Built> {
		return _statements ? null : _inner.assignment(target, value);
	}

	public function compoundAssignment(target: Built, op: Arithmetic, value: Built): Null<Built> {
		return _statements ? null : _inner.compoundAssignment(target, op, value);
	}

	public function local(kind: MemberKind, name: String, type: Null<Built>, value: Null<Built>): Null<Built> {
		return _statements ? null : _inner.local(kind, name, type, value);
	}

	public function forEach(binder: String, iterable: Built, body: Built): Null<Built> {
		return _statements ? null : _inner.forEach(binder, iterable, body);
	}

	public function forEachPair(key: String, value: String, iterable: Built, body: Built): Null<Built> {
		return _statements ? null : _inner.forEachPair(key, value, iterable, body);
	}

	public function block(parts: Array<Built>): Null<Built> {
		return _statements ? null : _inner.block(parts);
	}

	public function sequence(parts: Array<Built>): Null<Built> {
		return _statements ? null : _inner.sequence(parts);
	}

	public function range(from: Built, to: Built): Null<Built> {
		return _statements ? null : _inner.range(from, to);
	}

	public function arrayOf(items: Array<Built>): Null<Built> {
		return _statements ? null : unlessRefused(_inner.arrayOf(items));
	}

	public function boolean(value: Bool): Null<Built> {
		return _statements ? null : _inner.boolean(value);
	}

	public function importOf(path: String): Null<Built> {
		return _inner.importOf(path);
	}

	public function usingOf(path: String): Null<Built> {
		return _inner.usingOf(path);
	}

	public function module(path: String, imports: Array<Built>, doc: Null<String>, declarations: Array<Built>): Null<Built> {
		return _declarations ? null : _inner.module(path, imports, doc, declarations);
	}

	public function annotation(name: String, args: Array<Built>): Null<Built> {
		return _declarations ? null : _inner.annotation(name, args);
	}

	public function modifiers(set: Array<Modifier>): Null<Built> {
		return _inner.modifiers(set);
	}

	public function withModifier(head: DeclarationHead, modifier: Modifier): Null<FixEdit> {
		return _modifiers ? null : _inner.withModifier(head, modifier);
	}

	public function asConstant(source: String, start: Int): Null<FixEdit> {
		return _modifiers ? null : _inner.asConstant(source, start);
	}

	public function member(set: Array<Modifier>, kind: MemberKind, name: String, type: Null<Built>, value: Null<Built>): Null<Built> {
		return _inner.member(set, kind, name, type, value);
	}

	public function arrayLike(source: String, array: QueryNode, items: Array<Built>): Null<Built> {
		return _inner.arrayLike(source, array, items);
	}

	public function heritage(relation: Heritage, type: Built): Null<Built> {
		return _declarations ? null : _inner.heritage(relation, type);
	}

	public function signatureOf(member: Built): Null<Built> {
		return _declarations ? null : _inner.signatureOf(member);
	}

	public function typeDeclaration(kind: TypeKind, name: String, members: Array<Built>): Null<Built> {
		return _declarations ? null : _inner.typeDeclaration(kind, name, members);
	}

	public function declaredType(header: TypeHeader, members: Array<Built>): Null<Built> {
		return _declarations ? null : _inner.declaredType(header, members);
	}

	public function parameter(name: String, type: Built): Null<Built> {
		return _declarations ? null : _inner.parameter(name, type);
	}

	public function structureType(name: String, fields: Array<Parameter>): Null<Built> {
		return _declarations ? null : _inner.structureType(name, fields);
	}

	public function structureField(name: String, type: Built, optional: Bool): Null<Built> {
		return _declarations ? null : _inner.structureField(name, type, optional);
	}

	public function structureLiteral(fields: Array<FieldValue>): Null<Built> {
		return _statements ? null : _inner.structureLiteral(fields);
	}

	public function withStructureFields(source: String, structure: QueryNode, fields: Array<Parameter>): Null<FixEdit> {
		return _declarations ? null : _inner.withStructureFields(source, structure, fields);
	}

	public function withDeclaredFields(source: String, structure: QueryNode, constants: Array<String>): Null<FixEdit> {
		return _declarations ? null : _inner.withDeclaredFields(source, structure, constants);
	}

	public function withFieldValues(source: String, literal: QueryNode, fields: Array<FieldValue>): Null<FixEdit> {
		return _statements ? null : _inner.withFieldValues(source, literal, fields);
	}

	public function property(member: Built): Null<Built> {
		return _fields ? null : _inner.property(member);
	}

	public function instantiation(type: Built, args: Array<Built>): Null<Built> {
		return _fields ? null : _inner.instantiation(type, args);
	}

	public function coalesced(value: Built, fallback: Built): Null<Built> {
		return _fields ? null : _inner.coalesced(value, fallback);
	}

	public function qualifying(owner: Built, name: String, at: Int): Null<FixEdit> {
		return _references ? null : _inner.qualifying(owner, name, at);
	}

	public function interpolated(value: Built): Null<Built> {
		return _references ? null : _inner.interpolated(value);
	}

	public function privateAccess(type: Built): Null<Built> {
		return _references ? null : _inner.privateAccess(type);
	}

	public function withParameter(before: Null<Int>, open: Int, name: String, type: Built): Null<FixEdit> {
		return _references ? null : _inner.withParameter(before, open, name, type);
	}

	public function conditionalOpening(condition: Built): Null<String> {
		return _statements ? null : _inner.conditionalOpening(condition);
	}

	public function callFrame(callee: Built): Null<CallFrame> {
		return _references ? null : _inner.callFrame(callee);
	}

	public function equality(left: Built, right: Built, equal: Bool): Null<Built> {
		return _fields ? null : _inner.equality(left, right, equal);
	}

	public function nullTest(value: Built, isNull: Bool): Null<Built> {
		return _fields ? null : _inner.nullTest(value, isNull);
	}

	public function logical(junction: Logical, left: Built, right: Built): Null<Built> {
		return _fields ? null : _inner.logical(junction, left, right);
	}

	public function choice(condition: Built, chosen: Built, otherwise: Built): Null<Built> {
		return _fields ? null : _inner.choice(condition, chosen, otherwise);
	}

	public function listMatch(subject: Built, binders: Array<String>, matched: Built, otherwise: Built): Null<Built> {
		return _fields ? null : _inner.listMatch(subject, binders, matched, otherwise);
	}

	public function integer(value: Int): Null<Built> {
		return _fields ? null : _inner.integer(value);
	}

	public function capture(binder: String, pattern: Built): Null<Built> {
		return _references ? null : _inner.capture(binder, pattern);
	}

	public function listSeparator(): Null<String> {
		return _lists ? null : _inner.listSeparator();
	}

	public function parenthesized(inner: Built): Null<Built> {
		return _fragments ? null : _inner.parenthesized(inner);
	}

	public function plainAccess(access: QueryNode): Null<FixEdit> {
		return _fragments ? null : _inner.plainAccess(access);
	}

	public function withVariableType(at: Int, type: Built): Null<FixEdit> {
		return _fragments ? null : _inner.withVariableType(at, type);
	}

	public function withTypeArgument(open: Int, type: Built): Null<FixEdit> {
		return _fragments ? null : _inner.withTypeArgument(open, type);
	}

	public function withParameterType(at: Int, type: Built): Null<FixEdit> {
		return _fragments ? null : _inner.withParameterType(at, type);
	}

	public function withReturnType(at: Int, type: Built): Null<FixEdit> {
		return _fragments ? null : _inner.withReturnType(at, type);
	}

	public function withInitialValue(at: Int, value: Built): Null<FixEdit> {
		return _fragments ? null : _inner.withInitialValue(at, value);
	}

	public function withDefaultValue(at: Int, value: Built): Null<FixEdit> {
		return _fragments ? null : _inner.withDefaultValue(at, value);
	}

	public function bypassingAccessor(at: Int): Null<FixEdit> {
		return _fragments ? null : _inner.bypassingAccessor(at);
	}

	public function assigningTo(target: Built, head: Span): Null<FixEdit> {
		return _fragments ? null : _inner.assigningTo(target, head);
	}

	public function nullable(type: Built): Null<Built> {
		return _inner.nullable(type);
	}

	public function evaluating(value: Built): Null<Built> {
		return _statements ? null : _inner.evaluating(value);
	}

	public function absent(): Null<Built> {
		return _statements ? null : unlessRefused(_inner.absent());
	}

	public function appliedType(type: Built, args: Array<Built>): Null<Built> {
		return _fragments ? null : _inner.appliedType(type, args);
	}

	public function anonymousStructure(fields: Array<Parameter>): Null<Built> {
		return _fragments ? null : _inner.anonymousStructure(fields);
	}

	public function uncheckedCast(operand: Built): Null<Built> {
		return _fragments ? null : _inner.uncheckedCast(operand);
	}

	public function catchHead(name: String, type: Built): Null<Built> {
		return _fragments ? null : _inner.catchHead(name, type);
	}

	public function matching(subject: Built, arms: Array<MatchArm>, otherwise: Null<Built>, ?beside: Array<Built>): Null<Built> {
		return _statements ? null : _inner.matching(subject, arms, otherwise, beside);
	}

	/** `part` unless it is spelled as the one refused. */
	private function unlessRefused(part: Null<Built>): Null<Built> {
		return part?.text == _uncopied ? null : part;
	}

	/**
	 * `inner` refusing every fragment it would respell: a parenthesized one, a plain access, a variable, parameter or return
	 * type, an initial or default value, an accessor bypass, an assignment head, a type argument, a type applied to its
	 * arguments.
	 */
	public static function withoutFragments(inner: Constructs): Constructs {
		return new RefusingConstructs(inner, [], [], false, false, false, false, false, false, false, true);
	}

	/** `inner` refusing the one part spelled `text`: a copy, a null, a name or a list. */
	public static function withoutCopyOf(inner: Constructs, text: String): Constructs {
		return new RefusingConstructs(inner, [], [], false, false, false, false, false, false, false, false, text);
	}

	public static function withoutReferences(inner: Constructs): Constructs {
		return new RefusingConstructs(inner, [], [], false, false, false, false, false, true, false, false);
	}

}

/**
 * The Haxe plugin whose `constructs()` answers what `wrap` makes of the Haxe builder, whose `refShape()` what `shape` makes
 * of the Haxe shape, and whose string support is `fold` when one is given, every other method delegating — the way a rule is
 * driven against a grammar that refuses a construct, builds none, leaves a seam unset or counts what it is asked, which the
 * real Haxe plugin never does.
 */
@:nullSafety(Strict)
final class RefusingConstructsPlugin implements GrammarPlugin implements TypeInfoProvider implements SpanTypeInfoProvider {

	private final _inner: HaxeQueryPlugin = new HaxeQueryPlugin();
	private final _wrap: (Constructs) -> Null<Constructs>;
	private final _shape: Null<(RefShape) -> RefShape>;
	private final _fold: Null<StringFoldSupport>;

	public function new(wrap: (Constructs) -> Null<Constructs>, ?shape: (RefShape) -> RefShape, ?fold: StringFoldSupport) {
		_wrap = wrap;
		_shape = shape;
		_fold = fold;
	}

	public function constructs(): Null<Constructs> {
		final real: Null<Constructs> = _inner.constructs();
		return real == null ? null : _wrap(real);
	}

	public function langName(): String {
		return _inner.langName();
	}

	public function parseFile(source: String): QueryNode {
		return _inner.parseFile(source);
	}

	public function parsePattern(source: String): Pattern {
		return _inner.parsePattern(source);
	}

	public function refShape(): RefShape {
		final real: RefShape = _inner.refShape();
		final edit: Null<(RefShape) -> RefShape> = _shape;
		return edit == null ? real : edit(real);
	}

	public function projectedKinds(): Array<String> {
		return _inner.projectedKinds();
	}

	public function metaShape(): MetaShape {
		return _inner.metaShape();
	}

	public function selectKindEquivalence(): KindEquivalence {
		return _inner.selectKindEquivalence();
	}

	public function parseFileTypeRefs(source: String): QueryNode {
		return _inner.parseFileTypeRefs(source);
	}

	public function projectBranchAware(tree: QueryNode, source: String): QueryNode {
		return _inner.projectBranchAware(tree, source);
	}

	public function typeRefShape(): TypeRefShape {
		return _inner.typeRefShape();
	}

	public function writeRoundTrip(source: String, ?optsJson: String): Null<String> {
		return _inner.writeRoundTrip(source, optsJson);
	}

	public function layoutSplice(source: String, edits: Array<{ span: Span, text: String }>): Null<String> {
		return _inner.layoutSplice(source, edits);
	}

	public function layoutMetrics(?optsJson: String): Null<LayoutMetrics> {
		return _inner.layoutMetrics(optsJson);
	}

	public function memberGapPolicy(?optsJson: String): Null<MemberGapPolicy> {
		return _inner.memberGapPolicy(optsJson);
	}

	public function writeRoundTripPlain(source: String, ?optsJson: String): Null<String> {
		return _inner.writeRoundTripPlain(source, optsJson);
	}

	public function reconParse(source: String): Bool {
		return _inner.reconParse(source);
	}

	public function typeSyntax(typeSource: String): Null<TypeSyntax> {
		return _inner.typeSyntax(typeSource);
	}

	public function caughtType(source: String, at: Int): Null<QueryNode> {
		return _inner.caughtType(source, at);
	}

	public function namingSupport(): Null<NamingSupport> {
		return _inner.namingSupport();
	}

	public function stringFoldSupport(): Null<StringFoldSupport> {
		return _fold ?? _inner.stringFoldSupport();
	}

	public function maxComplexity(path: String): Null<Int> {
		return _inner.maxComplexity(path);
	}

	public function controlFlowSupport(): Null<ControlFlowSupport> {
		return _inner.controlFlowSupport();
	}

	public function lexicalRegions(source: String): Array<LexRegion> {
		return _inner.lexicalRegions(source);
	}

	public function tokenSpans(source: String, from: Int, to: Int): Array<TokenSpan> {
		return _inner.tokenSpans(source, from, to);
	}

	public function booleanLogicSupport(): Null<BooleanLogicSupport> {
		return _inner.booleanLogicSupport();
	}

	public function knownExtensionMethods(modulePath: String): Null<Array<String>> {
		return _inner.knownExtensionMethods(modulePath);
	}

	public function checkOverrides(path: String): Null<CheckOverrides> {
		return _inner.checkOverrides(path);
	}

	public function ambientImportSources(path: String, pkg: String): AmbientImports {
		return _inner.ambientImportSources(path, pkg);
	}

	public function ambientImportGovernance(path: String): Null<AmbientImportGovernance> {
		return _inner.ambientImportGovernance(path);
	}

	public function ambientImportGovernedFiles(path: String): Null<AmbientImportGovernedFiles> {
		return _inner.ambientImportGovernedFiles(path);
	}

	public function ambientImportSites(path: String, pkg: String): Array<String> {
		return _inner.ambientImportSites(path, pkg);
	}

	public function typedOptionsRewrite(
		source: String, kit: String, reformat: Bool, ?optsJson: String, ?subjects: Array<String>
	): Null<EditResult> {
		return _inner.typedOptionsRewrite(source, kit, reformat, optsJson, subjects);
	}

	public function declaredTypes(source: String): Map<Int, String> {
		return _inner.declaredTypes(source);
	}

	public function returnTypes(source: String): Map<Int, String> {
		return _inner.returnTypes(source);
	}

	public function propertyAccessors(source: String): Map<Int, Bool> {
		return _inner.propertyAccessors(source);
	}

	public function propertyWriteAccessors(source: String): Map<Int, Bool> {
		return _inner.propertyWriteAccessors(source);
	}

	public function accessorClauses(source: String): Map<Int, AccessorClause> {
		return _inner.accessorClauses(source);
	}

	public function declaredTypeSources(source: String): Map<Int, String> {
		return _inner.declaredTypeSources(source);
	}

	public function castTargetSources(source: String): Map<Int, String> {
		return _inner.castTargetSources(source);
	}

	public function typeParamNames(source: String): Map<Int, Array<String>> {
		return _inner.typeParamNames(source);
	}

	public function importMap(source: String, ?path: String): Map<String, String> {
		return _inner.importMap(source, path);
	}

	public function spanTypeInfo(source: String): SpanTypeInfo {
		return _inner.spanTypeInfo(source);
	}

}
