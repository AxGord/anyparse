package anyparse.grammar.haxe.query;

import anyparse.check.Check.FixEdit;
import anyparse.grammar.haxe.query.HaxeSwitchNodes.CaseArm;
import anyparse.grammar.haxe.query.HaxeSwitchNodes.CaseBodyEnd;
import anyparse.grammar.haxe.trivia.Pairs.Converters;
import anyparse.grammar.haxe.trivia.Pairs.HxAnonMemberT;
import anyparse.grammar.haxe.trivia.Pairs.HxClassMemberT;
import anyparse.grammar.haxe.trivia.Pairs.HxDeclT;
import anyparse.grammar.haxe.trivia.Pairs.HxExprT;
import anyparse.grammar.haxe.trivia.Pairs.HxFnBodyT;
import anyparse.grammar.haxe.trivia.Pairs.HxHeritageClauseT;
import anyparse.grammar.haxe.trivia.Pairs.HxMemberDeclT;
import anyparse.grammar.haxe.trivia.Pairs.HxStatementT;
import anyparse.grammar.haxe.trivia.Pairs.HxTypeT;
import anyparse.query.CondDirectives;
import anyparse.query.Constructs;
import anyparse.query.ControlFlow.ControlFlowSupport;
import anyparse.query.GrammarPlugin;
import anyparse.query.LexicalRegions.LexRegion;
import anyparse.query.ListLayout;
import anyparse.query.MemberKinds;
import anyparse.query.SourceComments;
import anyparse.query.StatementEnd;
import anyparse.query.TypeSyntax;
import anyparse.runtime.ParseError;
import anyparse.runtime.Trivial;
import anyparse.util.Compare;
import haxe.Exception;

using StringTools;
using Lambda;

/**
 * The Haxe `Constructs`: every construct is built of its parts as typed nodes (`HaxeNodes`) and spelled by the generated
 * writer's per-type entries, so no Haxe syntax is spelled in this class. Each result is parsed back (`HaxeParseBack`) and
 * refused unless it reads as exactly the construct asked for.
 */
@:nullSafety(Strict) final class HaxeConstructs implements Constructs {

	/** The children an `if` that has its else projects with: the condition, the then-branch and the else-branch. */
	private static inline final IF_ELSE_CHILDREN: Int = 3;

	/** What stands between the parts of a run that do not open on a layout of their own. */
	private static final LINE_BREAK: String = '\n';

	/** The name a probe member carries, read off the text the grammar spells for it. */
	private static final PROBE_NAME: String = '_v';

	/** The name a lambda is written with in place of its body, which is spliced in as the source wrote it. */
	private static final PLACEHOLDER: String = '_body';

	/** What stands between two modifier words. */
	private static final GAP: String = ' ';

	/** What sets a class's members apart from each other and from its braces. */
	private static final BLANK_LINE: String = '\n\n';

	/** The metadata that keeps a property's own storage while accessors read and write it. */
	private static final STORAGE_MARKER: String = '@:isVar';

	/** The accessor words of a property read and written through methods. */
	private static final ACCESSORS: Array<String> = ['get', 'set'];

	/** The name a setter takes its new value by. */
	private static final SETTER_VALUE: String = 'value';

	/** The name a setter takes its new value by when the property itself is named `SETTER_VALUE`, which would shadow it. */
	private static final SETTER_FRESH_VALUE: String = 'newValue';

	/** The metadata that lets a declaration reach the private members of the type it names. */
	private static final ACCESS_META: String = '@:access';

	private final _plugin: GrammarPlugin;
	private final _parseBack: HaxeParseBack;

	public function new(plugin: GrammarPlugin) {
		_plugin = plugin;
		_parseBack = new HaxeParseBack(plugin);
	}

	public function copied(source: String, span: Span, kind: ConstructKind): Null<Built> {
		return _parseBack.whole(source.substring(span.from, span.to), kind);
	}

	public function substituted(source: String, span: Span, part: Span, by: Built, kind: ConstructKind): Null<Built> {
		return part.from < span.from || part.to > span.to
			? null : _parseBack.whole(source.substring(span.from, part.from) + by.text + source.substring(part.to, span.to), kind);
	}

	public function typeRef(spelled: String): Null<Built> {
		return _parseBack.whole(spelled, TypeExpr);
	}

	public function functionType(params: Array<Built>, result: Built): Null<Built> {
		if (result.kind != TypeExpr || !params.foreach(param -> param.kind == TypeExpr)) return null;
		final typed: Array<HxTypeT> = [];
		for (param in params) {
			final node: Null<HxTypeT> = HaxeNodes.typeOf(param.text);
			if (node == null) return null;
			typed.push(node);
		}
		final ret: Null<HxTypeT> = HaxeNodes.typeOf(result.text);
		return ret == null
			? null : _parseBack.whole(HaxeModuleTriviaWriter.writeHxTypeNode(HaxeNodes.functionTypeOf(typed, ret)), TypeExpr);
	}

	public function qualified(owner: Built, name: String): Null<Built> {
		final node: Null<HxExprT> = owner.kind == TypeExpr || owner.kind == Expression ? HaxeNodes.valueOf(owner.text) : null;
		return node == null ? null : expressed(HaxeNodes.fieldExpr(node, name), HaxeParseBackKinds.FIELD_ACCESS);
	}

	public function reference(name: String): Null<Built> {
		final node: Null<HxExprT> = isName(name) ? HaxeNodes.valueOf(name) : null;
		return node == null ? null : expressed(node, HaxeParseBackKinds.NAME);
	}

	public function call(callee: Built, args: Array<Built>): Null<Built> {
		final operand: Null<HxExprT> = expression(callee);
		final nodes: Null<Array<HxExprT>> = expressions(args);
		return operand == null || nodes == null ? null : expressed(HaxeNodes.callExpr(operand, nodes), HaxeParseBackKinds.CALL);
	}

	public function lambda(params: Array<String>, body: Built): Null<Built> {
		final hole: Null<HxExprT> = body.kind == Expression ? HaxeNodes.valueOf(PLACEHOLDER) : null;
		if (hole == null) return null;
		final listedNode: Null<HxExprT> = HaxeNodes.lambdaExpr(params, hole);
		final listed: Null<Built> = listedNode == null ? null : lambdaWith(listedNode, body);
		// A lone parameter goes bare only where it is a bare name: a typed `x: T` needs the parentheses.
		final name: Null<HxExprT> = params.length == 1 && isName(params[0]) ? HaxeNodes.valueOf(params[0]) : null;
		final bare: Null<Built> = name == null ? null : lambdaWith(HaxeNodes.nameLambdaExpr(name, hole), body);
		return params.length != 1 ? listed : bare ?? listed;
	}

	public function returning(value: Built): Null<Built> {
		final expr: Null<HxExprT> = value.kind == Expression ? HaxeNodes.valueOf(value.text) : null;
		return expr == null
			? null
			: _parseBack.rooted(
				HaxeModuleTriviaWriter.writeHxStatementNode(HaxeNodes.returnStmt(expr)), Statement, HaxeParseBackKinds.RETURN
			);
	}

	public function returningNothing(): Null<Built> {
		return statement(HaxeNodes.voidReturnStmt(), HaxeParseBackKinds.VOID_RETURN);
	}

	public function continuing(): Null<Built> {
		return statement(HaxeNodes.continueStmt(), HaxeParseBackKinds.CONTINUE);
	}

	public function guard(condition: Built, exit: Built): Null<Built> {
		final node: Null<HxStatementT> = statementOf(exit);
		final exits: Null<Array<QueryNode>> = node == null ? null : _parseBack.slot(exit.text, Statement);
		final flow: Null<ControlFlowSupport> = _plugin.controlFlowSupport();
		final leaves: Bool = exits != null && exits.length == 1 && flow != null && flow.isTerminal(exits[0]);
		return node != null && leaves ? conditionalOf(condition, node) : null;
	}

	public function conditional(condition: Built, body: Built): Null<Built> {
		final node: Null<HxStatementT> = statementOf(body);
		return node == null ? null : conditionalOf(condition, node);
	}

	public function conditionalOpening(condition: Built): Null<String> {
		final hole: Null<Built> = _parseBack.rooted(PROBE_NAME, Expression, HaxeParseBackKinds.NAME);
		final body: Null<Built> = hole == null ? null : evaluating(hole);
		final probe: Null<Built> = body == null ? null : conditional(condition, body);
		if (probe == null) return null;
		// `conditional` has read the probe back as one conditional, whose children are its condition and its body
		final whole: Null<QueryNode> = _parseBack.slot(probe.text, Statement)?.shift();
		return whole == null ? null : piece(probe.text, whole, whole.span?.from, whole.children[1].span?.from);
	}

	public function alternative(condition: Built, body: Built, otherwise: Built): Null<Built> {
		final thenNode: Null<HxStatementT> = statementOf(body);
		final elseNode: Null<HxStatementT> = statementOf(otherwise);
		final built: Null<Built> = thenNode == null || elseNode == null ? null : conditionalOf(condition, thenNode, elseNode);
		return built != null && keepsElse(built) ? built : null;
	}

	public function assignment(target: Built, value: Built): Null<Built> {
		return assigned(target, null, value, HaxeParseBackKinds.ASSIGN);
	}

	public function compoundAssignment(target: Built, op: Arithmetic, value: Built): Null<Built> {
		return assigned(target, op, value, HaxeParseBackKinds.COMPOUND_ASSIGN);
	}

	public function local(kind: MemberKind, name: String, type: Null<Built>, value: Null<Built>): Null<Built> {
		final constant: Bool = switch kind {
			case Constant: true;
			case Variable: false;
			case Method(_): return null;
		};
		final typeNode: Null<HxTypeT> = type == null || type.kind != TypeExpr ? null : HaxeNodes.typeOf(type.text);
		if (type != null && typeNode == null) return null;
		final init: Null<HxExprT> = value == null ? null : expression(value);
		return value != null && init == null
			? null
			: statement(
				HaxeNodes.localDecl(constant, name, typeNode, init),
				constant ? HaxeParseBackKinds.LOCAL_CONSTANT : HaxeParseBackKinds.LOCAL_VARIABLE
			);
	}

	public function forEach(binder: String, iterable: Built, body: Built): Null<Built> {
		return looped(binder, null, iterable, body);
	}

	public function forEachPair(key: String, value: String, iterable: Built, body: Built): Null<Built> {
		return isName(value) ? looped(key, value, iterable, body) : null;
	}

	public function block(parts: Array<Built>): Null<Built> {
		final runs: Array<HxStatementT> = [];
		for (part in parts) {
			final run: Null<HxStatementT> = runOf(part);
			if (run == null) return null;
			runs.push(run);
		}
		final node: Null<HxStatementT> = HaxeNodes.blockOf(runs);
		return node == null ? null : statement(node, HaxeParseBackKinds.BLOCK);
	}

	public function sequence(parts: Array<Built>): Null<Built> {
		var count: Int = 0;
		for (part in parts) {
			final statements: Null<Int> = isStatement(part) ? HaxeNodes.countOf(part.text) : null;
			if (statements == null) return null;
			count += statements;
		}
		final glued: StringBuf = new StringBuf();
		for (i => part in parts) {
			if (i > 0 && !part.text.isSpace(0)) glued.add(LINE_BREAK);
			glued.add(part.text);
		}
		final text: String = glued.toString();
		return parts.length > 0 && HaxeNodes.countOf(text) == count ? new Built(text, Statements) : null;
	}

	public function range(from: Built, to: Built): Null<Built> {
		final low: Null<HxExprT> = expression(from);
		final high: Null<HxExprT> = expression(to);
		return low == null || high == null ? null : expressed(HaxeNodes.intervalExpr(low, high), HaxeParseBackKinds.INTERVAL);
	}

	public function arrayOf(items: Array<Built>): Null<Built> {
		final nodes: Null<Array<HxExprT>> = expressions(items);
		return nodes == null ? null : expressed(HaxeNodes.arrayExpr(nodes), HaxeParseBackKinds.ARRAY);
	}

	public function boolean(value: Bool): Null<Built> {
		return expressed(HaxeNodes.boolExpr(value), HaxeParseBackKinds.BOOLEAN);
	}

	public function importOf(path: String): Null<Built> {
		final decl: Null<HxDeclT> = HaxeNodes.importOf(path);
		return decl == null ? null : declaration(decl, HaxeParseBackKinds.IMPORT);
	}

	public function usingOf(path: String): Null<Built> {
		final decl: Null<HxDeclT> = HaxeNodes.usingOf(path);
		return decl == null ? null : declaration(decl, HaxeParseBackKinds.USING);
	}

	/**
	 * The package clause, the run of imports and the documented declarations stand apart by a blank line, each import on a
	 * line of its own; the doc is spelled by `SourceComments`.
	 */
	public function module(path: String, imports: Array<Built>, doc: Null<String>, declarations: Array<Built>): Null<Built> {
		if (
			declarations.length == 0
			|| imports.exists(part -> part.kind != Import)
			|| declarations.exists(part -> part.kind != TypeDeclaration)
		)
			return null;
		final clause: Null<HxDeclT> = path == '' ? null : HaxeNodes.packageOf(path);
		if (path != '' && clause == null) return null;
		final documented: String = (doc == null ? '' : SourceComments.docComment(doc) + LINE_BREAK)
			+ declarations.map(part -> part.text).join(BLANK_LINE);
		final sections: Array<String> = [
			clause == null ? '' : HaxeModuleTriviaWriter.writeHxDeclNode(clause),
			imports.map(part -> part.text).join(LINE_BREAK),
			documented
		];
		return moduleOf(
			sections.filter(section -> section != '').join(BLANK_LINE) + LINE_BREAK,
			(clause == null ? 0 : 1) + imports.length + declarations.length
		);
	}

	public function annotation(name: String, args: Array<Built>): Null<Built> {
		final values: Null<Array<HxExprT>> = expressions(args);
		return values == null
			? null
			: _parseBack.rooted(
				HaxeModuleTriviaWriter.writeHxMetadataNode(HaxeNodes.annotation(name, values)), Annotation,
				HaxeParseBackKinds.ANNOTATION_KINDS
			);
	}

	public function modifiers(set: Array<Modifier>): Null<Built> {
		final text: String = set.map(word).join(GAP);
		final nodes: Null<Array<QueryNode>> = _parseBack.slot(text, ModifierSet);
		return nodes != null && set.length > 0 && nodes.length == set.length && nodes.foreach(_parseBack.isModifier)
			? new Built(text, ModifierSet) : null;
	}

	public function withModifier(head: DeclarationHead, modifier: Modifier): Null<FixEdit> {
		final spelled: Null<Built> = modifiers([modifier]);
		final shape: RefShape = _plugin.refShape();
		final order: Array<String> = shape.modifierOrderKinds ?? [];
		final kind: String = kindOf(modifier);
		final rank: Int = order.indexOf(kind);
		if (spelled == null || rank < 0) return null;
		final carried: Array<QueryNode> = head.modifiers.filter(_parseBack.isModifier);
		if (carried.exists(node -> node.kind == kind)) return null;
		final visibility: Array<String> = shape.visibilityModifierKinds ?? [];
		final other: Null<Span> = visibility.contains(kind) ? carried.find(node -> visibility.contains(node.kind))?.span : null;
		if (other != null) return { span: other, text: spelled.text };
		var after: Int = -1;
		var first: Int = head.start;
		for (node in carried) {
			final span: Null<Span> = node.span;
			if (span == null) continue;
			if (span.from < first) first = span.from;
			final carriedRank: Int = order.indexOf(node.kind);
			if (carriedRank >= 0 && carriedRank <= rank && span.to > after) after = span.to;
		}
		return after >= 0
			? { span: new Span(after, after), text: GAP + spelled.text }
			: { span: new Span(first, first), text: spelled.text + GAP };
	}

	public function asConstant(source: String, start: Int): Null<FixEdit> {
		final variable: Null<String> = keywordOf(Variable);
		final constant: Null<String> = keywordOf(Constant);
		return variable != null && constant != null && source.substr(start, variable.length) == variable
			? { span: new Span(start, start + variable.length), text: constant }
			: null;
	}

	public function member(set: Array<Modifier>, kind: MemberKind, name: String, type: Null<Built>, value: Null<Built>): Null<Built> {
		if (type != null && type.kind != TypeExpr) return null;
		final typeNode: Null<HxTypeT> = type == null ? null : HaxeNodes.typeOf(type.text);
		if (type != null && typeNode == null) return null;
		final node: Null<HxClassMemberT> = switch kind {
			case Constant, Variable:
				if (value != null && value.kind != Expression) return null;
				final init: Null<HxExprT> = value == null ? null : HaxeNodes.valueOf(value.text);
				if (value != null && init == null) return null;
				kind == Constant ? HaxeNodes.constant(name, typeNode, init) : HaxeNodes.variable(name, typeNode, init);
			case Method(params): methodOf(name, params, typeNode, value);
		};
		if (node == null) return null;
		final kinds: Array<String> = switch kind {
			case Constant: HaxeParseBackKinds.CONSTANT;
			case Variable: HaxeParseBackKinds.VARIABLE;
			case Method(_): HaxeParseBackKinds.METHOD;
		};
		return _parseBack.declared(HaxeModuleTriviaWriter.writeHxMemberDeclNode(HaxeNodes.memberDecl(set, node)), kinds, set.length);
	}

	public function arrayLike(source: String, array: QueryNode, items: Array<Built>): Null<Built> {
		if (items.exists(item -> item.kind != Expression)) return null;
		final text: Null<String> = ListLayout.relaid(
			source, array, items.map(item -> item.text), writtenSeparator(items.length > 0 ? items[0] : null)
		);
		return text == null ? null : _parseBack.rooted(text, Expression, HaxeParseBackKinds.ARRAY);
	}

	public function heritage(relation: Heritage, type: Built): Null<Built> {
		final typeNode: Null<HxTypeT> = type.kind == TypeExpr ? HaxeNodes.typeOf(type.text) : null;
		if (typeNode == null) return null;
		final kinds: Array<String> = relation == Extends ? HaxeParseBackKinds.EXTENDS : HaxeParseBackKinds.IMPLEMENTS;
		return _parseBack.rooted(
			HaxeModuleTriviaWriter.writeHxHeritageClauseNode(HaxeNodes.heritage(relation, typeNode)), HeritageClause, kinds
		);
	}

	public function signatureOf(member: Built): Null<Built> {
		final node: Null<HxMemberDeclT> = member.kind == Member ? HaxeNodes.memberOf(member.text) : null;
		final bare: Null<HxMemberDeclT> = node == null ? null : HaxeNodes.bodiless(node);
		return bare == null
			? null
			: _parseBack.declared(HaxeModuleTriviaWriter.writeHxMemberDeclNode(bare), HaxeParseBackKinds.METHOD, bare.modifiers.length);
	}

	/**
	 * The type is written by the grammar around a probe member, which the members then stand in for as their sources wrote
	 * them; a class opens and closes on a blank line, as its members stand apart.
	 */
	public function typeDeclaration(kind: TypeKind, name: String, members: Array<Built>): Null<Built> {
		return members.length == 0 ? null : declaredType({
			kind: kind,
			name: name,
			annotations: [],
			sealed: false,
			heritage: []
		}, members);
	}

	/**
	 * A type's members are put in place of the placeholder its node is built holding: a class's, an enumeration's and a
	 * wrapper's set apart by a blank line, an interface's one per line. An alias states its fields as nodes, so the writer
	 * separates them.
	 */
	public function declaredType(header: TypeHeader, members: Array<Built>): Null<Built> {
		if (!isName(header.name) || header.annotations.exists(part -> part.kind != Annotation)) return null;
		final related: Null<Array<HxTypeT>> = typesOf(header.heritage.map(inherited -> inherited.type));
		if (related == null) return null;
		final clauses: Array<HxHeritageClauseT> = [ for (i => type in related) HaxeNodes.heritage(header.heritage[i].relation, type) ];
		final written: Null<String> = switch header.kind {
			case AliasType:
				header.sealed || header.heritage.exists(inherited -> inherited.relation != Extends)
					? null : aliasOf(header.name, related, members);
			case EnumType if (related.length == 0 && !header.sealed):
				filled(
					HaxeModuleTriviaWriter.writeHxDeclNode(HaxeDeclarationNodes.enumDecl(header.name)), HaxeParseBackKinds.PROBE_CASE,
					[Case, Cases], members, true
				);
			case WrapperType(underlying, from, to) if (related.length == 0 && !header.sealed):
				final wrapped: Null<Array<HxTypeT>> = typesOf([underlying].concat(from).concat(to));
				wrapped == null
					? null
					: filled(
						HaxeModuleTriviaWriter.writeHxDeclNode(HaxeDeclarationNodes.wrapperDecl(
							header.name, wrapped[0], wrapped.slice(1, 1 + from.length), wrapped.slice(1 + from.length)
						)),
						HaxeParseBackKinds.VARIABLE, [Member, Members], members, true
					);
			case ClassType, InterfaceType:
				final decl: Null<HxDeclT> = HaxeDeclarationNodes.typeDecl(header.kind, header.name, clauses, header.sealed);
				decl == null
					? null
					: filled(
						HaxeModuleTriviaWriter.writeHxDeclNode(decl), HaxeParseBackKinds.VARIABLE, [Member, Members],
						members, header.kind.match(ClassType)
					);
			case _: null;
		};
		if (written == null) return null;
		final text: String = header.annotations.map(part -> part.text + LINE_BREAK).join('') + written;
		final nodes: Null<Array<QueryNode>> = _parseBack.slot(text, TypeDeclaration);
		final last: Int = header.annotations.length;
		return nodes != null && nodes.length == last + 1
			&& rootsOf(header).contains(nodes[last].kind)
			&& nodes.slice(0, last).foreach(node -> MemberKinds.META_KINDS.contains(node.kind))
			? new Built(text, TypeDeclaration) : null;
	}

	public function parameter(name: String, type: Built): Null<Built> {
		final typeNode: Null<HxTypeT> = type.kind == TypeExpr ? HaxeNodes.typeOf(type.text) : null;
		if (typeNode == null) return null;
		final probe: HxClassMemberT = HaxeNodes.method(PROBE_NAME, [{ name: name, type: typeNode }], null, HaxeNodes.noBody());
		final written: String = HaxeModuleTriviaWriter.writeHxMemberDeclNode(HaxeNodes.memberDecl([], probe));
		final span: Null<Span> = _parseBack.namedSpan(written, Member, name, HaxeParseBackKinds.PARAMETER);
		return span == null
			? null : _parseBack.rooted(written.substring(span.from, span.to), ParameterDeclaration, HaxeParseBackKinds.PARAMETER);
	}

	public function structureType(name: String, fields: Array<Parameter>): Null<Built> {
		final typed: Null<Array<{ name: String, type: HxTypeT }>> = isName(name) ? typedFields(fields) : null;
		return typed == null
			? null
			: _parseBack.rooted(
				HaxeModuleTriviaWriter.writeHxDeclNode(HaxeNodes.structureTypedef(name, typed)), TypeDeclaration, HaxeParseBackKinds.TYPEDEF
			);
	}

	/** The field is written as the one field of a structure, and cut out of it. */
	public function structureField(name: String, type: Built, optional: Bool): Null<Built> {
		final fieldType: Null<HxTypeT> = type.kind == TypeExpr && isName(name) ? HaxeNodes.typeOf(type.text) : null;
		final decl: Null<HxDeclT> = fieldType == null ? null : HaxeDeclarationNodes.aliasDecl(PROBE_NAME, [], [
			HaxeDeclarationNodes.bare(HaxeDeclarationNodes.structureMember(name, fieldType, optional))
		], false);
		final field: Null<String> = decl == null ? null : fieldsOf(HaxeModuleTriviaWriter.writeHxDeclNode(decl));
		return field == null ? null : _parseBack.whole(field, StructureField);
	}

	public function structureLiteral(fields: Array<FieldValue>): Null<Built> {
		final valued: Array<{ name: String, value: HxExprT }> = [];
		for (field in fields) {
			final value: Null<HxExprT> = field.value.kind == Expression && isName(field.name) ? HaxeNodes.valueOf(field.value.text) : null;
			if (value == null) return null;
			valued.push({ name: field.name, value: value });
		}
		return expressed(HaxeNodes.structureLiteral(valued), HaxeParseBackKinds.STRUCTURE_LITERAL);
	}

	public function property(member: Built): Null<Built> {
		final prefixes: Array<String> = _plugin.refShape().accessorMethodPrefixes ?? [];
		final node: Null<HxMemberDeclT> = member.kind == Member || member.kind == Members ? HaxeNodes.memberOf(member.text) : null;
		final stored: Null<{ property: HxMemberDeclT, name: String, type: HxTypeT }> = node == null || prefixes.length != ACCESSORS.length
			? null : HaxeNodes.asProperty(node, STORAGE_MARKER, ACCESSORS);
		if (stored == null) return null;
		final name: String = stored.name;
		final param: String = name == SETTER_VALUE ? SETTER_FRESH_VALUE : SETTER_VALUE;
		final target: Null<HxExprT> = HaxeNodes.valueOf(name);
		final given: Null<HxExprT> = HaxeNodes.valueOf(param);
		final getter: Null<String> = accessorOf(prefixes[0] + name, [], stored.type, HaxeNodes.valueOf(name), HaxeParseBackKinds.NAME);
		final setter: Null<String> = target == null || given == null
			? null
			: accessorOf(
				prefixes[1] + name, [{ name: param, type: stored.type }],
				stored.type, HaxeNodes.assignExpr(target, null, given), HaxeParseBackKinds.ASSIGN
			);
		return getter == null || setter == null
			? null
			: _parseBack.whole([HaxeModuleTriviaWriter.writeHxMemberDeclNode(stored.property), getter, setter].join(BLANK_LINE), Members);
	}

	public function instantiation(type: Built, args: Array<Built>): Null<Built> {
		final nodes: Null<Array<HxExprT>> = expressions(args);
		final read: Null<HxTypeT> = type.kind == TypeExpr && nodes != null ? HaxeNodes.typeOf(type.text) : null;
		final created: Null<HxExprT> = read == null || nodes == null
			? null
			: switch read {
				case Named(ref): HaxeNodes.newExpr(ref.name, [ for (arg in ref.params ?? []) arg.type ], nodes);
				case _: null;
			};
		return created == null ? null : expressed(created, HaxeParseBackKinds.INSTANTIATION);
	}

	public function qualifying(owner: Built, name: String, at: Int): Null<FixEdit> {
		final reference: Null<Built> = qualified(owner, name);
		// The member's name closes the access it is reached by, so what stands before it is the qualifier.
		return reference == null || !reference.text.endsWith(name)
			? null : { span: new Span(at, at), text: reference.text.substring(0, reference.text.length - name.length) };
	}

	public function interpolated(value: Built): Null<Built> {
		final node: Null<HxExprT> = expression(value);
		if (node == null) return null;
		final written: String = HaxeModuleTriviaWriter.writeHxExprNode(
			isName(value.text) ? HaxeNodes.splicedNameExpr(value.text) : HaxeNodes.splicedExpr(node)
		);
		final string: Null<Array<QueryNode>> = _parseBack.slot(written, Expression);
		final splice: Null<QueryNode> = string == null || string.length != 1 || string[0].children.length != 1
			? null : string[0].children[0];
		final part: Null<String> = string == null || splice == null ? null : piece(written, string[0], splice.span?.from, splice.span?.to);
		return part == null ? null : _parseBack.rooted(part, Interpolation, HaxeParseBackKinds.SPLICES);
	}

	public function privateAccess(type: Built): Null<Built> {
		final path: Null<HxExprT> = type.kind == TypeExpr ? HaxeNodes.valueOf(type.text) : null;
		return path == null
			? null
			: _parseBack.rooted(
				HaxeModuleTriviaWriter.writeHxMetadataNode(HaxeNodes.annotation(ACCESS_META, [path])), Annotation,
				HaxeParseBackKinds.ANNOTATED
			);
	}

	public function withParameter(before: Null<Int>, open: Int, name: String, type: Built): Null<FixEdit> {
		final declared: Null<Built> = parameter(name, type);
		final typeNode: Null<HxTypeT> = HaxeNodes.typeOf(type.text);
		if (declared == null || typeNode == null) return null;
		if (before == null && open < 0) return null;
		// A probe declaring the parameter twice, its type set off as a parameter list is written in source: what stands from
		// the first to the second is the parameter with the separator.
		final param: { name: String, type: HxTypeT } = { name: name, type: typeNode };
		final written: String = HaxeModuleTriviaWriter.writeHxMemberDeclNode(
			HaxeNodes.memberDecl([], HaxeNodes.method(PROBE_NAME, [param, param], null, HaxeNodes.noBody())), HaxeNodes.spacedHints()
		);
		final nodes: Null<Array<QueryNode>> = _parseBack.slot(written, Member);
		final params: Array<QueryNode> = nodes == null || nodes.length != 1
			? [] : nodes[0].children.filter(child -> HaxeParseBackKinds.PARAMETER.contains(child.kind));
		final text: Null<String> = nodes == null || params.length != 2
			? null : piece(written, nodes[0], params[0].span?.from, before == null ? params[0].span?.to : params[1].span?.from);
		final at: Int = before ?? open;
		return text == null ? null : { span: new Span(at, at), text: text };
	}

	public function callFrame(callee: Built): Null<CallFrame> {
		final hole: Null<Built> = _parseBack.rooted(PROBE_NAME, Expression, HaxeParseBackKinds.NAME);
		final probe: Null<Built> = hole == null ? null : call(callee, [hole, hole]);
		if (probe == null) return null;
		final nodes: Null<Array<QueryNode>> = _parseBack.slot(probe.text, Expression);
		if (nodes == null || nodes.length != 1) return null;
		final whole: QueryNode = nodes[0];
		if (whole.children.length != 3) return null;
		final first: QueryNode = whole.children[1];
		final second: QueryNode = whole.children[2];
		final opening: Null<String> = piece(probe.text, whole, whole.span?.from, first.span?.from);
		final separator: Null<String> = piece(probe.text, whole, first.span?.to, second.span?.from);
		return opening == null || separator == null ? null : { opening: opening, separator: separator };
	}

	public function coalesced(value: Built, fallback: Built): Null<Built> {
		final left: Null<HxExprT> = expression(value);
		final right: Null<HxExprT> = expression(fallback);
		return left == null || right == null
			? null : expressed(HaxeOperatorNodes.nullCoalesceExpr(left, right), HaxeParseBackKinds.NULL_COALESCE);
	}

	public function equality(left: Built, right: Built, equal: Bool): Null<Built> {
		return operated(
			[left, right],
			equal ? HaxeParseBackKinds.EQUAL_KINDS : HaxeParseBackKinds.UNEQUAL_KINDS,
			nodes -> HaxeOperatorNodes.equalityExpr(nodes[0], nodes[1], equal)
		);
	}

	public function nullTest(value: Built, isNull: Bool): Null<Built> {
		return operated(
			[value],
			isNull ? HaxeParseBackKinds.EQUAL_KINDS : HaxeParseBackKinds.UNEQUAL_KINDS,
			nodes -> HaxeOperatorNodes.nullTestExpr(nodes[0], isNull)
		);
	}

	public function logical(junction: Logical, left: Built, right: Built): Null<Built> {
		return operated(
			[left, right],
			junction == Conjunction ? HaxeParseBackKinds.AND_KINDS : HaxeParseBackKinds.OR_KINDS,
			nodes -> HaxeOperatorNodes.logicalExpr(junction, nodes[0], nodes[1])
		);
	}

	public function choice(condition: Built, chosen: Built, otherwise: Built): Null<Built> {
		return operated(
			[condition, chosen, otherwise],
			HaxeParseBackKinds.CHOICE_KINDS, nodes -> HaxeOperatorNodes.ternaryExpr(nodes[0], nodes[1], nodes[2])
		);
	}

	public function listMatch(subject: Built, binders: Array<String>, matched: Built, otherwise: Built): Null<Built> {
		final wildcard: Null<String> = _plugin.refShape().wildcardPatternName;
		final nodes: Null<Array<HxExprT>> = expressions([subject, matched, otherwise]);
		final named: Bool = binders.length > 0
			&& !binders.exists(binder -> !isName(binder) || binder == wildcard || binders.indexOf(binder) != binders.lastIndexOf(binder));
		return wildcard == null || nodes == null || !named
			? null : expressed(HaxeSwitchNodes.listMatchExpr(nodes[0], binders, nodes[1], nodes[2]), ['SwitchExprBare', 'SwitchExpr']);
	}

	public function integer(value: Int): Null<Built> {
		return expressed(HaxeOperatorNodes.intExpr(value), HaxeParseBackKinds.INTEGER_KINDS);
	}

	public function capture(binder: String, pattern: Built): Null<Built> {
		final matched: Null<HxExprT> = expression(pattern);
		final name: Null<HxExprT> = isName(binder) ? HaxeNodes.valueOf(binder) : null;
		return matched == null || name == null ? null : expressed(HaxeNodes.assignExpr(name, null, matched), HaxeParseBackKinds.ASSIGN);
	}

	public function listSeparator(): Null<String> {
		return writtenSeparator(_parseBack.rooted(PROBE_NAME, Expression, HaxeParseBackKinds.NAME));
	}

	public function parenthesized(inner: Built): Null<Built> {
		final probe: Null<HxExprT> = inner.kind == Expression ? HaxeNodes.valueOf(PROBE_NAME) : null;
		final grouping: Null<String> = _plugin.refShape().parenKind;
		if (probe == null || grouping == null) return null;
		final written: String = HaxeModuleTriviaWriter.writeHxExprNode(HaxeNodes.parenExpr(probe));
		// What the parentheses hold is the probe name, so `inner` takes its place as written.
		final held: Null<Span> = _parseBack.nameSpan(written, Expression, PROBE_NAME);
		return held == null
			? null : _parseBack.rooted(written.substring(0, held.from) + inner.text + written.substring(held.to), Expression, [grouping]);
	}

	public function plainAccess(access: QueryNode): Null<FixEdit> {
		final own: Array<Span> = access.kind == _plugin.refShape().nullSafeAccessKind ? access.tokenSpans() : [];
		final probe: Null<Built> = own.length == 0 ? null : reference(PROBE_NAME);
		final plain: Null<Built> = probe == null ? null : qualified(probe, PROBE_NAME);
		// The operator is the first token an access carries itself, the member's name standing after it.
		final plainOperator: Null<String> = plain == null ? null : _parseBack.opening(plain.text, Expression);
		return plainOperator == null ? null : { span: own[0], text: plainOperator };
	}

	public function withVariableType(at: Int, type: Built): Null<FixEdit> {
		final probe: Null<Built> = type.kind == TypeExpr ? typeRef(PROBE_NAME) : null;
		final declared: Null<Built> = probe == null ? null : local(Variable, PROBE_NAME, probe, null);
		final nodes: Null<Array<QueryNode>> = declared == null ? null : _parseBack.slot(declared.text, Statement);
		final typed: Null<Span> = nodes == null || nodes.length != 1 ? null : nodes[0].type?.span;
		return declared == null || nodes == null || typed == null
			? null : HaxeAscription.edit(this, declared.text, Statement, nodes[0], nodes[0], typed, type, at);
	}

	public function withTypeArgument(open: Int, type: Built): Null<FixEdit> {
		final probe: Null<HxTypeT> = type.kind == TypeExpr ? HaxeNodes.typeOf(PROBE_NAME) : null;
		final named: Null<HxTypeT> = probe == null ? null : HaxeNodes.namedTypeOf(PROBE_NAME, [probe, probe]);
		final written: Null<String> = named == null ? null : HaxeModuleTriviaWriter.writeHxTypeNode(named);
		final read: Null<TypeSyntax> = written == null ? null : _plugin.typeSyntax(written);
		final args: Array<TypeSyntax> = switch read == null ? Other : read.shape {
			case Nominal(_, args): args;
			case _: [];
		};
		final opening: Int = read == null ? -1 : read.argumentsOpen();
		if (written == null || args.length != 2 || opening < 0) return null;
		// The first argument stands after the opening token and the second after the separator, so `type` takes the first's
		// place as written and the opening token, the first and the separator are the edit.
		final first: Span = args[0].span;
		final whole: Span = new Span(0, written.length);
		return substituted(written, whole, first, type, TypeExpr) == null
			? null
			: {
				span: new Span(open, open + first.from - opening),
				text: written.substring(opening, first.from) + type.text + written.substring(first.to, args[1].span.from)
			};
	}

	public function withParameterType(at: Int, type: Built): Null<FixEdit> {
		final probe: Null<HxTypeT> = type.kind == TypeExpr ? HaxeNodes.typeOf(PROBE_NAME) : null;
		final written: Null<String> = probe == null
			? null
			: HaxeModuleTriviaWriter.writeHxMemberDeclNode(
				HaxeNodes.memberDecl([], HaxeNodes.method(PROBE_NAME, [{ name: PROBE_NAME, type: probe }], null, HaxeNodes.noBody()))
			);
		final nodes: Null<Array<QueryNode>> = written == null ? null : _parseBack.slot(written, Member);
		final param: Null<QueryNode> = nodes == null || nodes.length != 1
			? null : nodes[0].children.find(child -> HaxeParseBackKinds.PARAMETER.contains(child.kind));
		final typed: Null<Span> = param?.type?.span;
		return written == null || nodes == null || param == null || typed == null
			? null : HaxeAscription.edit(this, written, Member, nodes[0], param, typed, type, at);
	}

	public function withReturnType(at: Int, type: Built): Null<FixEdit> {
		final probe: Null<HxTypeT> = type.kind == TypeExpr ? HaxeNodes.typeOf(PROBE_NAME) : null;
		final written: Null<String> = probe == null
			? null
			: HaxeModuleTriviaWriter.writeHxMemberDeclNode(
				HaxeNodes.memberDecl([], HaxeNodes.method(PROBE_NAME, [], probe, HaxeNodes.noBody()))
			);
		final nodes: Null<Array<QueryNode>> = written == null ? null : _parseBack.slot(written, Member);
		final annotations: Array<String> = _plugin.refShape().typeAnnotationKinds ?? [];
		// The method's result is its one child of the grammar's type kinds: the probe declares no parameter to stand among them.
		final result: Null<QueryNode> = nodes == null || nodes.length != 1
			? null : nodes[0].children.find(child -> annotations.contains(child.kind));
		final typed: Null<Span> = result?.span;
		return written == null || nodes == null || typed == null
			? null : HaxeAscription.edit(this, written, Member, nodes[0], nodes[0], typed, type, at);
	}

	public function nullable(type: Built): Null<Built> {
		final inner: Null<HxTypeT> = type.kind == TypeExpr ? HaxeNodes.typeOf(type.text) : null;
		return inner == null
			? null : _parseBack.whole(HaxeModuleTriviaWriter.writeHxTypeNode(HaxeDeclarationNodes.nullableOf(inner)), TypeExpr);
	}

	public function evaluating(value: Built): Null<Built> {
		final expr: Null<HxExprT> = expression(value);
		return expr == null ? null : _parseBack.whole(HaxeModuleTriviaWriter.writeHxStatementNode(HaxeNodes.exprStmt(expr)), Statement);
	}

	public function absent(): Null<Built> {
		final kind: Null<String> = _plugin.refShape().nullLiteralKind;
		return kind == null ? null : expressed(HaxeOperatorNodes.nullExpr(), [kind]);
	}

	public function appliedType(type: Built, args: Array<Built>): Null<Built> {
		final params: Null<Array<HxTypeT>> = type.kind == TypeExpr && args.length > 0 ? typesOf(args) : null;
		final applied: Null<HxTypeT> = params == null ? null : HaxeNodes.namedTypeOf(type.text, params);
		return applied == null ? null : _parseBack.whole(HaxeModuleTriviaWriter.writeHxTypeNode(applied), TypeExpr);
	}

	public function anonymousStructure(fields: Array<Parameter>): Null<Built> {
		final typed: Null<Array<{ name: String, type: HxTypeT }>> = typedFields(fields);
		return typed == null ? null : _parseBack.whole(HaxeModuleTriviaWriter.writeHxTypeNode(HaxeNodes.structureOf(typed)), TypeExpr);
	}

	public function catchHead(name: String, type: Built): Null<Built> {
		final typeNode: Null<HxTypeT> = type.kind == TypeExpr ? HaxeNodes.typeOf(type.text) : null;
		final catchKind: Null<String> = _plugin.refShape().catchClauseKind;
		final clause: Null<HxStatementT> = typeNode == null || catchKind == null || !isName(name)
			? null : HaxeCatchNodes.catchStmt(name, typeNode);
		if (clause == null || catchKind == null) return null;
		final written: String = HaxeModuleTriviaWriter.writeHxStatementNode(clause);
		final heads: HaxeCatchHead = new HaxeCatchHead(_plugin, _parseBack);
		final head: Null<String> = heads.of(written);
		return head == null ? null : heads.built(head);
	}

	public function uncheckedCast(operand: Built): Null<Built> {
		final probe: Null<HxExprT> = operand.kind == Expression ? HaxeNodes.valueOf(PROBE_NAME) : null;
		final castKind: Null<String> = _plugin.refShape().uncheckedCastKind;
		if (probe == null || castKind == null) return null;
		final written: String = HaxeModuleTriviaWriter.writeHxExprNode(HaxeOperatorNodes.castExpr(probe));
		// What the cast holds is the probe name, so `operand` takes its place as written.
		final held: Null<Span> = _parseBack.nameSpan(written, Expression, PROBE_NAME);
		return held == null
			? null : _parseBack.rooted(written.substring(0, held.from) + operand.text + written.substring(held.to), Expression, [castKind]);
	}

	public function withInitialValue(at: Int, value: Built): Null<FixEdit> {
		final type: Null<Built> = typeRef(PROBE_NAME);
		final held: Null<Built> = reference(PROBE_NAME);
		final declared: Null<Built> = type == null || held == null ? null : member([], Variable, PROBE_NAME, type, held);
		if (declared == null) return null;
		final nodes: Null<Array<QueryNode>> = _parseBack.slot(declared.text, Member);
		return nodes == null || nodes.length != 1 ? null : HaxeAscription.valued(this, declared.text, nodes[0], nodes[0], value, at);
	}

	public function withDefaultValue(at: Int, value: Built): Null<FixEdit> {
		final type: Null<HxTypeT> = HaxeNodes.typeOf(PROBE_NAME);
		final held: Null<HxExprT> = HaxeNodes.valueOf(PROBE_NAME);
		final written: Null<String> = type == null || held == null
			? null
			: HaxeModuleTriviaWriter.writeHxMemberDeclNode(HaxeNodes.memberDecl(
				[],
				HaxeDeclarationNodes.defaulted(
					HaxeNodes.method(PROBE_NAME, [{ name: PROBE_NAME, type: type }], null, HaxeNodes.noBody()), held
				)
			));
		final nodes: Null<Array<QueryNode>> = written == null ? null : _parseBack.slot(written, Member);
		final param: Null<QueryNode> = nodes == null || nodes.length != 1
			? null : nodes[0].children.find(child -> HaxeParseBackKinds.PARAMETER.contains(child.kind));
		return written == null || nodes == null || param == null ? null : HaxeAscription.valued(this, written, nodes[0], param, value, at);
	}

	public function bypassingAccessor(at: Int): Null<FixEdit> {
		final target: Null<HxExprT> = HaxeNodes.valueOf(PROBE_NAME);
		final source: Null<HxExprT> = HaxeNodes.valueOf(PROBE_NAME);
		final written: Null<Built> = target == null || source == null
			? null
			: statement(
				HaxeNodes.exprStmt(HaxeOperatorNodes.bypassingExpr(HaxeNodes.assignExpr(target, null, source))),
				HaxeParseBackKinds.EXPRESSION_STATEMENT
			);
		if (written == null) return null;
		final nodes: Null<Array<QueryNode>> = _parseBack.slot(written.text, Statement);
		if (nodes == null || nodes.length != 1) return null;
		final marked: Null<QueryNode> = nodes[0].children.length == 1 ? nodes[0].children[0] : null;
		final annotated: Array<String> = _plugin.refShape().prefixAnnotationKinds ?? [];
		if (marked == null || !annotated.contains(marked.kind) || marked.children.length != 2) return null;
		final mark: QueryNode = marked.children[0];
		final assigned: QueryNode = marked.children[1];
		// What leads the assignment in is the annotation and the gap the writer leaves after it.
		final text: Null<String> = HaxeParseBackKinds.ANNOTATION_KINDS.contains(mark.kind)
			&& HaxeParseBackKinds.ASSIGN.contains(assigned.kind)
			? piece(written.text, nodes[0], mark.span?.from, assigned.span?.from) : null;
		return text == null ? null : { span: new Span(at, at), text: text };
	}

	public function assigningTo(target: Built, head: Span): Null<FixEdit> {
		final held: Null<Built> = reference(PROBE_NAME);
		final assigned: Null<Built> = held == null ? null : assignment(target, held);
		if (assigned == null) return null;
		final nodes: Null<Array<QueryNode>> = _parseBack.slot(assigned.text, Statement);
		if (nodes == null || nodes.length != 1) return null;
		final written: Null<QueryNode> = nodes[0].children.length == 1 ? nodes[0].children[0] : null;
		final value: Null<QueryNode> = written == null || written.children.length != 2 ? null : written.children[1];
		// The statement's text ahead of the assigned value is what makes the value assigned to `target`.
		final text: Null<String> = value == null ? null : piece(assigned.text, nodes[0], nodes[0].span?.from, value.span?.from);
		return text == null ? null : { span: head, text: text };
	}

	public function selfMember(name: String): Null<Built> {
		final self: Null<String> = _plugin.refShape().selfReferenceText;
		final receiver: Null<Built> = self == null ? null : copied(self, new Span(0, self.length), Expression);
		return receiver == null ? null : qualified(receiver, name);
	}

	public function withStructureFields(source: String, structure: QueryNode, fields: Array<Parameter>): Null<FixEdit> {
		final last: Null<QueryNode> = HaxeParseBackKinds.STRUCTURE.contains(structure.kind)
			? structure.children[structure.children.length - 1] : null;
		final at: Null<Span> = last?.span;
		// The structure's own last field closes the probe, so the new fields are stated the way it states its fields; its span
		// may run on over the layout before the closing.
		final own: Null<Trivial<HxAnonMemberT>> = at == null
			? null : HaxeDeclarationNodes.structureFieldOf(source.substring(at.from, at.to).rtrim());
		if (own == null || fields.length == 0) return null;
		final members: Array<Trivial<HxAnonMemberT>> = [];
		for (field in fields) {
			final type: Null<HxTypeT> = field.type.kind == TypeExpr && isName(field.name) ? HaxeNodes.typeOf(field.type.text) : null;
			if (type == null) return null;
			members.push(HaxeDeclarationNodes.bare(HaxeDeclarationNodes.structureMember(field.name, type, false)));
		}
		final decl: Null<HxDeclT> = HaxeDeclarationNodes.aliasDecl(PROBE_NAME, [], members.concat([own]), false);
		final written: Null<String> = decl == null ? null : HaxeModuleTriviaWriter.writeHxDeclNode(decl);
		final nodes: Null<Array<QueryNode>> = written == null ? null : _parseBack.slot(written, TypeDeclaration);
		final base: Null<Int> = nodes != null && nodes.length == 1 ? nodes[0].span?.from : null;
		final probe: Null<QueryNode> = nodes != null && nodes.length == 1
			? nodes[0].children.find(child -> HaxeParseBackKinds.STRUCTURE.contains(child.kind))
			: null;
		return written == null || base == null || probe == null
			? null : ListLayout.appendedFrom(source, structure, written, base, probe, fields.length);
	}

	/**
	 * Each field is copied as the source wrote it; the words around it are read off a declared field the writer spelled. A node
	 * that is no structure of short fields gives a text that does not parse back.
	 */
	public function withDeclaredFields(source: String, structure: QueryNode, constants: Array<String>): Null<FixEdit> {
		final fields: Array<QueryNode> = structure.children.filter(child -> !MemberKinds.META_KINDS.contains(child.kind));
		final start: Span = fields[0]?.span ?? return null;
		final separators: Array<Span> = structure.tokenSpans();
		final open: Span = separators.shift() ?? return null;
		final close: Span = separators.pop() ?? return null;
		final constant: String = keywordOf(Constant) ?? return null;
		final variable: String = keywordOf(Variable) ?? return null;
		final terminator: String = fieldTerminator() ?? return null;
		final text: StringBuf = new StringBuf();
		var at: Int = start.from;
		for (field in fields) {
			final span: Span = field.span ?? return null;
			final stated: String = codeOf(source, span);
			final keyword: String = constants.contains(field.name ?? '') ? constant : variable;
			text.add(without(source, new Span(at, span.from), separators) + keyword + GAP + stated + terminator);
			at = span.from + stated.length;
		}
		text.add(without(source, new Span(at, close.from), separators));
		final edit: FixEdit = { span: new Span(start.from, close.from), text: text.toString() };
		final whole: String = source.substring(open.from, start.from) + edit.text + source.substring(close.from, close.to);
		return _parseBack.whole(whole, TypeExpr) == null ? null : edit;
	}

	public function withFieldValues(source: String, literal: QueryNode, fields: Array<FieldValue>): Null<FixEdit> {
		if (!HaxeParseBackKinds.STRUCTURE_LITERAL.contains(literal.kind) || fields.length == 0) return null;
		// The fields written twice over: the probe then shows the separator the grammar writes between two.
		final probe: Null<Built> = structureLiteral(fields.concat(fields));
		final nodes: Null<Array<QueryNode>> = probe == null ? null : _parseBack.slot(probe.text, Expression);
		final root: Null<QueryNode> = nodes != null && nodes.length == 1 ? nodes[0] : null;
		final base: Null<Int> = root?.span?.from;
		return probe == null || root == null || base == null
			? null : ListLayout.appendedFrom(source, literal, probe.text, base, root, fields.length);
	}

	public function matching(subject: Built, arms: Array<MatchArm>, otherwise: Null<Built>, ?beside: Array<Built>): Null<Built> {
		if (arms.length == 0 || arms.exists(arm -> arm.patterns.length == 0)) return null;
		final valued: Bool = arms[0].body.kind == Expression;
		if (valued && otherwise == null) return null;
		final on: HxExprT = expression(subject) ?? return null;
		final named: Array<Built> = beside ?? [];
		final wildcard: CaseArm = caseArm(named, otherwise, valued, true) ?? return null;
		final cases: Array<CaseArm> =
			[ for (arm in arms) caseArm(arm.patterns, arm.body, valued, false) ?? return null ].concat([wildcard]);
		final parts: Array<Built> = arms.flatMap(arm -> arm.patterns.concat([arm.body]))
			.concat(named)
			.concat(otherwise == null ? [subject] : [otherwise, subject]);
		return keepingComments(
			valued
				? expressed(HaxeSwitchNodes.switchExpr(on, cases), HaxeParseBackKinds.VALUE_SWITCH)
				: statement(HaxeSwitchNodes.switchStmt(on, cases), HaxeParseBackKinds.SWITCH),
			parts
		);
	}

	/** The accessor method `name` taking `params` and answering `result`, read back as one of `kinds`, in its body. */
	private function accessorOf(
		name: String, params: Array<{ name: String, type: HxTypeT }>, type: HxTypeT, result: Null<HxExprT>, kinds: Array<String>
	): Null<String> {
		final value: Null<Built> = result == null ? null : expressed(result, kinds);
		final exit: Null<Built> = value == null ? null : returning(value);
		final body: Null<Built> = exit == null ? null : block([exit]);
		final bodyNode: Null<HxFnBodyT> = body == null ? null : HaxeNodes.bodyOf(body.text);
		return bodyNode == null
			? null : HaxeModuleTriviaWriter.writeHxMemberDeclNode(HaxeNodes.memberDecl([], HaxeNodes.method(name, params, type, bodyNode)));
	}

	/** The method `name` taking `params` and answering `result` with `body`, a statement, or with none when `body` is null. */
	private function methodOf(name: String, params: Array<Parameter>, result: Null<HxTypeT>, body: Null<Built>): Null<HxClassMemberT> {
		if (body != null && body.kind != Statement) return null;
		final typed: Array<{ name: String, type: HxTypeT }> = [];
		for (param in params) {
			final paramType: Null<HxTypeT> = param.type.kind == TypeExpr ? HaxeNodes.typeOf(param.type.text) : null;
			if (paramType == null) return null;
			typed.push({ name: param.name, type: paramType });
		}
		final bodyNode: Null<HxFnBodyT> = body == null ? HaxeNodes.noBody() : HaxeNodes.bodyOf(body.text);
		return bodyNode == null ? null : HaxeNodes.method(name, typed, result, bodyNode);
	}

	/**
	 * Whether the else of the `if` `built` is the `if`'s own, read back from the grammar: an else that binds to an `if` at the tail
	 * of the then-branch, however deep, leaves the outer `if` without its else child.
	 */
	private function keepsElse(built: Built): Bool {
		final read: Null<Array<QueryNode>> = _parseBack.slot(built.text, Statement);
		return read != null && read.length == 1 && read[0].children.length == IF_ELSE_CHILDREN;
	}

	/** The `if` running `body` when `condition`, an expression, holds; `otherwise`, when given, is its else branch. */
	private function conditionalOf(condition: Built, body: HxStatementT, ?otherwise: HxStatementT): Null<Built> {
		final cond: Null<HxExprT> = expression(condition);
		return cond == null ? null : statement(HaxeNodes.ifStmt(cond, body, otherwise), HaxeParseBackKinds.IF);
	}

	/** The statement assigning `value` to `target`, combined by `op` when given, when it parses back to an assignment of `kinds`. */
	private function assigned(target: Built, op: Null<Arithmetic>, value: Built, kinds: Array<String>): Null<Built> {
		final left: Null<HxExprT> = expression(target);
		final right: Null<HxExprT> = expression(value);
		if (left == null || right == null) return null;
		final text: String = HaxeModuleTriviaWriter.writeHxStatementNode(HaxeNodes.exprStmt(HaxeNodes.assignExpr(left, op, right)));
		final nodes: Null<Array<QueryNode>> = _parseBack.slot(text, Statement);
		return nodes != null && nodes.length == 1
			&& HaxeParseBackKinds.EXPRESSION_STATEMENT.contains(nodes[0].kind)
			&& nodes[0].children.length == 1
			&& kinds.contains(nodes[0].children[0].kind)
			? new Built(text, Statement) : null;
	}

	/** The loop over `iterable` binding `binder`, and `valueBinder` when given, running `body`. */
	private function looped(binder: String, valueBinder: Null<String>, iterable: Built, body: Built): Null<Built> {
		final over: Null<HxExprT> = expression(iterable);
		final node: Null<HxStatementT> = statementOf(body);
		return over == null || node == null || !isName(binder)
			? null : statement(HaxeNodes.forStmt(binder, valueBinder, over, node), HaxeParseBackKinds.FOR);
	}

	/** Whether `text` is one name the grammar reads as such, so a binder cannot carry code of its own. */
	private function isName(text: String): Bool {
		return _parseBack.rooted(text, Expression, HaxeParseBackKinds.NAME) != null;
	}

	/** The word that opens a member of `kind`, as the grammar spells it before the name. */
	private function keywordOf(kind: MemberKind): Null<String> {
		final probe: Null<String> = member([], kind, PROBE_NAME, null, null)?.text;
		return probe == null ? null : _parseBack.opening(probe, Member);
	}

	/** `node` written alone as a declaration, when it parses back to one node of `kinds`. */
	private function declaration(node: HxDeclT, kinds: Array<String>): Null<Built> {
		return _parseBack.rooted(HaxeModuleTriviaWriter.writeHxDeclNode(node), Import, kinds);
	}

	/** `node` written alone as a statement, when it parses back to one node of `kinds`. */
	private function statement(node: HxStatementT, kinds: Array<String>): Null<Built> {
		return _parseBack.rooted(HaxeModuleTriviaWriter.writeHxStatementNode(node), Statement, kinds);
	}

	/** `node` written alone as an expression, when it parses back to one node of `kinds`. */
	private function expressed(node: HxExprT, kinds: Array<String>): Null<Built> {
		return _parseBack.rooted(HaxeModuleTriviaWriter.writeHxExprNode(node), Expression, kinds);
	}

	/**
	 * The operator node `build` makes of `operands`, read back as one of `kinds` whose leading operands are the ones given,
	 * in order: each bare, or parenthesized where bare it would regroup with its neighbour; the fewest parentheses win.
	 */
	private function operated(operands: Array<Built>, kinds: Array<String>, build: Array<HxExprT> -> HxExprT): Null<Built> {
		final nodes: Null<Array<HxExprT>> = expressions(operands);
		final grouping: Null<String> = _plugin.refShape().parenKind;
		if (nodes == null || grouping == null) return null;
		final roots: Array<Null<String>> = [ for (operand in operands) rootKind(operand.text) ];
		final masks: Array<Int> = [ for (mask in 0...1 << nodes.length) mask ];
		masks.sort((a, b) -> Compare.compareInt(wrappedCount(a), wrappedCount(b)));
		for (mask in masks) {
			final text: String = HaxeModuleTriviaWriter.writeHxExprNode(
				build([ for (i => node in nodes) isWrapped(mask, i) ? HaxeNodes.parenExpr(node) : node ])
			);
			final read: Null<Array<QueryNode>> = _parseBack.slot(text, Expression);
			final root: Null<QueryNode> = read != null && read.length == 1 ? read[0] : null;
			if (root != null && kinds.contains(root.kind) && keepsOperands(root, roots, mask, grouping))
				return _parseBack.rooted(text, Expression, kinds);
		}
		return null;
	}

	/** The kind of the one expression `text` reads as; null when it reads as none. */
	private function rootKind(text: String): Null<String> {
		final read: Null<Array<QueryNode>> = _parseBack.slot(text, Expression);
		return read != null && read.length == 1 ? read[0].kind : null;
	}

	/**
	 * `node`, a lambda whose body is the placeholder, written alone with the copied `body` in the placeholder's place: a body
	 * is a fragment of the source and keeps the layout it was written with.
	 */
	private function lambdaWith(node: HxExprT, body: Built): Null<Built> {
		final written: String = HaxeModuleTriviaWriter.writeHxExprNode(node, HaxeNodes.spacedHints());
		final hole: Null<Span> = _parseBack.nameSpan(written, Expression, PLACEHOLDER);
		final spliced: Null<Built> = hole == null ? null : substituted(written, new Span(0, written.length), hole, body, Expression);
		return spliced == null ? null : _parseBack.rooted(spliced.text, Expression, HaxeParseBackKinds.LAMBDA);
	}

	/** The separator the grammar writes between two array elements: the one it puts between two copies of `item`; null for no item. */
	private function writtenSeparator(item: Null<Built>): Null<String> {
		final pair: Null<Built> = item == null ? null : arrayOf([item, item]);
		return pair == null ? null : _parseBack.inner(pair.text, Expression);
	}

	/**
	 * `written` with the placeholder of `probe` named `PROBE_NAME` replaced by `members`, each of one of `accepted`: set apart
	 * by a blank line when `spaced`, one per line otherwise.
	 */
	private function filled(
		written: String, probe: Array<String>, accepted: Array<ConstructKind>, members: Array<Built>, spaced: Bool
	): Null<String> {
		if (members.exists(part -> !accepted.contains(part.kind))) return null;
		final hole: Null<Span> = _parseBack.namedSpan(written, TypeDeclaration, HaxeDeclarationNodes.PROBE_NAME, probe);
		if (hole == null) return null;
		final texts: Array<String> = members.map(part -> part.text);
		final run: String = spaced && texts.length > 0 ? LINE_BREAK + texts.join(BLANK_LINE) + LINE_BREAK : texts.join(LINE_BREAK);
		return written.substring(0, hole.from) + run + written.substring(hole.to);
	}

	/** The alias `name` extending each of `extensions` and holding `fields`, each a `StructureField`, written; null when one is not. */
	private function aliasOf(name: String, extensions: Array<HxTypeT>, fields: Array<Built>): Null<String> {
		final nodes: Array<Trivial<HxAnonMemberT>> = [];
		for (field in fields) {
			final node: Null<Trivial<HxAnonMemberT>> = field.kind == StructureField
				? HaxeDeclarationNodes.structureFieldOf(field.text) : null;
			if (node == null) return null;
			nodes.push(node);
		}
		final decl: Null<HxDeclT> = HaxeDeclarationNodes.aliasDecl(name, extensions, nodes, true);
		return decl == null ? null : HaxeModuleTriviaWriter.writeHxDeclNode(decl);
	}

	/**
	 * `text` as a file holding `parts` package clauses, imports and type declarations beside the annotations those carry, when
	 * it parses to exactly that many: a doc that closes its comment early adds a part.
	 */
	private function moduleOf(text: String, parts: Int): Null<Built> {
		final tree: Null<QueryNode> = try _plugin.parseFile(text) catch (exception: ParseError) null catch (exception: Exception) null;
		return tree != null && tree.children.count(child -> !MemberKinds.META_KINDS.contains(child.kind)) == parts
			? new Built(text, Module) : null;
	}

	/** The text of the fields of the one structure declaration `text` parses to, from the first to the last; null when it holds none. */
	private function fieldsOf(text: String): Null<String> {
		final nodes: Null<Array<QueryNode>> = _parseBack.slot(text, TypeDeclaration);
		final structure: Null<QueryNode> = nodes != null && nodes.length == 1
			? nodes[0].children.find(child -> HaxeParseBackKinds.STRUCTURE.contains(child.kind))
			: null;
		final fields: Array<QueryNode> = structure?.children ?? [];
		final first: Null<Span> = fields.length == 0 ? null : fields[0].span;
		final last: Null<Span> = fields.length == 0 ? null : fields[fields.length - 1].span;
		return first == null || last == null ? null : text.substring(first.from, last.to);
	}

	/**
	 * The token that ends a structure field stated as a declaration, read off one the writer spelled; null when it ends on none.
	 */
	private function fieldTerminator(): Null<String> {
		final type: HxTypeT = HaxeNodes.typeOf(PROBE_NAME) ?? return null;
		final field: HxAnonMemberT = HaxeDeclarationNodes.asDeclaration(HaxeDeclarationNodes.structureMember(PROBE_NAME, type, false));
		final decl: HxDeclT = HaxeDeclarationNodes.aliasDecl(PROBE_NAME, [], [HaxeDeclarationNodes.bare(field)], false) ?? return null;
		final written: String = fieldsOf(HaxeModuleTriviaWriter.writeHxDeclNode(decl)) ?? return null;
		return _parseBack.closing(written, StructureField);
	}

	/** The case of `patterns` holding `part`: a value when `valued`, else a statement or a run of them, none when it is null. */
	private function caseArm(patterns: Array<Built>, part: Null<Built>, valued: Bool, closing: Bool): Null<CaseArm> {
		final matched: Array<HxExprT> = expressions(patterns) ?? return null;
		final body: Array<Trivial<HxStatementT>> = part == null ? [] : caseBody(part, valued) ?? return null;
		return { patterns: matched, body: body, closing: closing };
	}

	/** `built` when it carries every comment of the `parts` it was built of; null when the grammar holds one nowhere. */
	private function keepingComments(built: Null<Built>, parts: Array<Built>): Null<Built> {
		inline function commentsIn(part: Built): Int return SourceComments.collectCommentTokens(_plugin.lexicalRegions(part.text)).length;
		return built != null && commentsIn(built) == parts.fold((part, sum) -> sum + commentsIn(part), 0) ? built : null;
	}

	/** The statements a case holding `part` is written of; a value is one statement of its own. */
	private function caseBody(part: Built, valued: Bool): Null<Array<Trivial<HxStatementT>>> {
		if (!valued) return isStatement(part) ? HaxeSwitchNodes.caseBodyOf(part.text, caseBodyEnd(part.text) ?? return null) : null;
		final value: HxExprT = expression(part) ?? return null;
		return [HaxeDeclarationNodes.bare(HaxeNodes.exprStmt(value))];
	}

	/**
	 * The text of `span`, a node of `source`, without the layout and the comments its end runs on over.
	 */
	private function codeOf(source: String, span: Span): String {
		final text: String = source.substring(span.from, span.to);
		final comments: Array<CommentTok> = SourceComments.collectCommentTokens(_plugin.lexicalRegions(text));
		return text.substring(0, SourceComments.trimTrivia(text, new Span(0, text.length), comments).to);
	}

	/**
	 * Where `text`, the body of a case, has the terminator of its end; null when it ends in a region the grammar holds as raw
	 * text and only some branches of it end their statement, so neither a terminator after the region nor none suits them all.
	 */
	private function caseBodyEnd(text: String): Null<CaseBodyEnd> {
		if (new StatementEnd(text, _plugin).closes(new Span(0, text.length))) return Terminated;
		// A line comment closing the text would swallow the end of the host the regions are read in.
		final code: String = codeOf(text, new Span(0, text.length));
		final regions: Array<LexRegion> = _plugin.lexicalRegions(code);
		final directives: Array<CondDirective> = CondDirectives.scan(code, _plugin.refShape(), () -> regions);
		final comments: Array<CommentTok> = SourceComments.collectCommentTokens(regions);
		var end: CaseBodyEnd = Open;
		for (region in _parseBack.rawRegions(code, Statements) ?? return null) {
			final rest: Span = SourceComments.trimTrivia(code, new Span(region.to, code.length), comments);
			// Code after the region is what the terminator closes.
			if (rest.from < rest.to && CondDirectives.startingAt(directives, rest.from) == null) continue;
			final ended: Array<Bool> = branchEnds(code, directives, region) ?? return null;
			if (!ended.contains(true)) continue;
			if (ended.contains(false)) return null;
			end = InBranches;
		}
		return end;
	}

	/**
	 * Whether each branch of the conditional-compilation `region` of `text` ends its own statement, the empty branch an absent
	 * `#else` stands for not; a branch whose code ends in a nested region gives the answers of that region's branches instead of
	 * its own. Null when the directives in it are not those of one region.
	 */
	private function branchEnds(text: String, directives: Array<CondDirective>, region: Span): Null<Array<Bool>> {
		final shape: RefShape = _plugin.refShape();
		final opener: Null<String> = shape.conditionalIfKeyword;
		final closer: Null<String> = shape.conditionalEndKeyword;
		if (opener == null || closer == null) return null;
		// A region may start at the code before its opening directive or inside it, at the condition.
		final opening: CondDirective = directives.find(directive -> directive.span.to > region.from) ?? return null;
		final elses: Array<String> = shape.conditionalElseKeywords ?? [];
		final own: Array<CondDirective> = CondDirectives.ownDirectives(
			directives, new Span(opening.span.from, region.to), opener, elses, closer
		)
			?? return null;
		final closing: StatementEnd = new StatementEnd(text, _plugin);
		final ends: Array<Bool> = [ for (i in 1...own.length) {
			final code: Span = new Span(own[i - 1].span.to, own[i].span.from);
			final end: Int = code.from + codeOf(text, code).length;
			final inner: Array<CondDirective> = CondDirectives.startingIn(directives, code.from, code.to);
			final last: Null<OwnRegion> = CondDirectives.ownRegions(inner, opener, elses, closer)
				.find(nested -> nested.directives[nested.directives.length - 1].span.to == end);
			final read: Null<Array<Bool>> = last == null
				? [closing.closes(new Span(code.from, end))]
				: branchEnds(text, directives, new Span(last.directives[0].span.from, end));
			for (ended in read ?? return null) ended;
		} ];
		final fallback: Null<String> = CondDirectives.bareBranchKeyword(shape);
		return own.exists(directive -> directive.keyword == fallback) ? ends : ends.concat([false]);
	}

	/** The names and type nodes of `fields`, or null when a type is no type reference or a name is no identifier. */
	private function typedFields(fields: Array<Parameter>): Null<Array<{ name: String, type: HxTypeT }>> {
		final typed: Array<{ name: String, type: HxTypeT }> = [];
		for (field in fields) {
			final fieldType: Null<HxTypeT> = field.type.kind == TypeExpr && isName(field.name) ? HaxeNodes.typeOf(field.type.text) : null;
			if (fieldType == null) return null;
			typed.push({ name: field.name, type: fieldType });
		}
		return typed;
	}

	private static inline function isStatement(part: Built): Bool {
		return part.kind == Statement || part.kind == Statements;
	}

	/** Whether `mask` parenthesizes the operand at `i`. */
	private static inline function isWrapped(mask: Int, i: Int): Bool {
		return (mask & (1 << i)) != 0;
	}

	/** The text of `span` in `source` without the `tokens` standing in it. */
	private static function without(source: String, span: Span, tokens: Array<Span>): String {
		final text: StringBuf = new StringBuf();
		var at: Int = span.from;
		for (token in tokens) if (token.from >= span.from && token.to <= span.to) {
			text.add(source.substring(at, token.from));
			at = token.to;
		}
		text.add(source.substring(at, span.to));
		return text.toString();
	}

	/** The text of `written` from `from` to `to`, offsets of its parse, whose node `first` starts at its first character. */
	private static function piece(written: String, first: QueryNode, from: Null<Int>, to: Null<Int>): Null<String> {
		final base: Int = first.span?.from ?? -1;
		final start: Int = from ?? -1;
		final end: Int = to ?? -1;
		return base < 0 || start < base || end < start ? null : written.substring(start - base, end - base);
	}

	/** The expression `part` holds as a typed node; null when it is no expression. */
	private static function expression(part: Built): Null<HxExprT> {
		return part.kind == Expression ? HaxeNodes.valueOf(part.text) : null;
	}

	/** The one statement `part` holds as a typed node; null when it is no statement. */
	private static function statementOf(part: Built): Null<HxStatementT> {
		return part.kind == Statement ? HaxeNodes.statementOf(part.text) : null;
	}

	/** The block whose interior is `part`, a statement or a run of them; null when it is neither. */
	private static function runOf(part: Built): Null<HxStatementT> {
		return isStatement(part) ? HaxeNodes.runOf(part.text.ltrim()) : null;
	}

	/** `modifier` as the grammar spells it. */
	private static function word(modifier: Modifier): String {
		return
			HaxeModuleTriviaWriter.writeHxMemberModifierNode(Converters.rawToPaired_HxMemberModifier(HaxeNodes.memberModifier(modifier)));
	}

	/** The node kind the grammar projects `modifier` as. */
	private static function kindOf(modifier: Modifier): String {
		return switch modifier {
			case Public: 'Public';
			case Private: 'Private';
			case Static: 'Static';
			case Inline: 'Inline';
			case Override: 'Override';
		};
	}

	/** The expressions `parts` hold as typed nodes, in order; null when one is no expression. */
	private static function expressions(parts: Array<Built>): Null<Array<HxExprT>> {
		final nodes: Array<HxExprT> = [];
		for (part in parts) {
			final node: Null<HxExprT> = expression(part);
			if (node == null) return null;
			nodes.push(node);
		}
		return nodes;
	}

	/** Whether `root`'s leading operands read as `roots`, in order, the ones `mask` parenthesizes as `grouping`. */
	private static function keepsOperands(root: QueryNode, roots: Array<Null<String>>, mask: Int, grouping: String): Bool {
		if (root.children.length < roots.length) return false;
		for (i => kind in roots) if (root.children[i].kind != (isWrapped(mask, i) ? grouping : kind)) return false;
		return true;
	}

	/** How many operands `mask` parenthesizes. */
	private static function wrappedCount(mask: Int): Int {
		var count: Int = 0;
		var rest: Int = mask;
		while (rest != 0) {
			count += rest & 1;
			rest >>= 1;
		}
		return count;
	}

	/** Each of `parts` as the type it references; null when one is no type reference. */
	private static function typesOf(parts: Array<Built>): Null<Array<HxTypeT>> {
		final types: Array<HxTypeT> = [];
		for (part in parts) {
			final type: Null<HxTypeT> = part.kind == TypeExpr ? HaxeNodes.typeOf(part.text) : null;
			if (type == null) return null;
			types.push(type);
		}
		return types;
	}

	/** The node kinds a declaration of `header` parses to. */
	private static function rootsOf(header: TypeHeader): Array<String> {
		return switch header.kind {
			case ClassType: header.sealed ? HaxeParseBackKinds.SEALED_CLASS : HaxeParseBackKinds.CLASS;
			case InterfaceType: HaxeParseBackKinds.INTERFACE;
			case EnumType: HaxeParseBackKinds.ENUMERATION;
			case AliasType: HaxeParseBackKinds.TYPEDEF;
			case WrapperType(_, _, _): HaxeParseBackKinds.WRAPPER;
		};
	}

}
