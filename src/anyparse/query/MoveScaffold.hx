package anyparse.query;

import anyparse.query.Constructs;
import anyparse.query.GrammarPlugin.RefShape;
import anyparse.query.LexicalRegions.LexRegion;
import anyparse.query.MoveMember.MemberGroup;
import anyparse.query.MoveMember.MovePrep;
import anyparse.query.MoveMember.ScaffoldField;
import anyparse.query.MoveMember.ViaResult;
import anyparse.runtime.Span;

using anyparse.util.Strings;
using Lambda;

/**
 * The `--scaffold` / `--via` half of `move-member`: everything that decides HOW a moved
 * instance member's remaining callers reach the destination, and everything that GENERATES the
 * wiring when the answer is "nothing here does yet".
 *
 * Split out of `MoveMember`, and not along a reference seam — there is none. A cluster read puts nearly
 * every member of that file in ONE component, and the purity census that decides a state split is vacuous
 * there (all-static, no instance field), so no graph axis proposes this cut. What the graph cannot see is
 * that these members answer a question the rest never ask: they run only when a move leaves an instance
 * caller behind (`--via`) or when the destination has no constructor to receive the moved state
 * (`--scaffold`). Only four of the edges into them come from outside the family — so the seam is the
 * family's own interface, not a cut through it.
 *
 * The four public entry points are exactly those four edges: `resolveViaField` (which field
 * remaining bare instance callers route through), `resolveScaffoldFields` (the destination
 * fields to mirror, with their source-declared types), `applyDestScaffold` (write them plus a
 * constructor into the destination) and `scaffoldViaField` (declare the via field on the source
 * type and wire it in the source constructor).
 *
 * Reaches back into `MoveMember` for the member-group scans every op in that file shares (`membersOf`,
 * `memberGroupOf`, `constructorGroupOf`, `isAllWhitespace`) — a hub set, not a dependency this split could
 * take with it. The edit accumulator is `ScopeFiles.editsFor`, the line scan `Strings.lineStart`.
 */
@:access(anyparse.query.MoveMember)
@:nullSafety(Strict)
final class MoveScaffold {

	/**
	 * Resolves the source-type instance field of type `destTypeName` that
	 * remaining bare instance callers are rewired through: an explicit
	 * `viaField` is validated, otherwise the unique candidate is picked.
	 */
	public static function resolveViaField(prep: MovePrep, viaField: Null<String>, scaffold: Bool, plugin: GrammarPlugin): ViaResult {
		final provider: Null<TypeInfoProvider> = plugin is TypeInfoProvider ? cast plugin : null;
		final declared: Map<Int, String> = provider != null ? provider.declaredTypes(prep.srcSource) : [];
		final fields: Array<MemberGroup> = [
			for (g in MoveMember.membersOf(prep.srcDecl, prep.srcSource, prep.shape, plugin.lexicalRegions))
				if (MemberKinds.isDataFieldKind(g.member.kind) && !g.modifiers.exists(mod -> mod.kind == 'Static')) g
		];
		if (viaField != null) {
			final g: Null<MemberGroup> = fields.find(f -> f.member.name == viaField);
			if (g == null)
				return scaffold
					? scaffoldViaResult(prep, viaField, plugin.lexicalRegions)
					: VErr('"${prep.srcTypeName}" has no instance field "$viaField" (--via)');
			final gSpan: Null<Span> = g.member.span;
			final declaredType: Null<String> = gSpan != null ? declared[gSpan.from] : null;
			return declaredType != null && declaredType != prep.destTypeName
				? VErr('--via field "$viaField" is declared as "$declaredType", not "${prep.destTypeName}"')
				: VOk(viaField);
		}
		final candidates: Array<String> = [ for (g in fields) {
			final gSpan: Null<Span> = g.member.span;
			final name: Null<String> = g.member.name;
			if (gSpan != null && name != null && declared[gSpan.from] == prep.destTypeName) name;
		} ];
		return switch candidates {
			case [one]: VOk(one);
			case []:
				scaffold
					? scaffoldViaResult(prep, deriveViaName(prep.destTypeName), plugin.lexicalRegions)
					: VErr(
						'caller(s) of the moved instance member(s) remain in "${prep.srcTypeName}" but it has no field of '
						+ 'type "${prep.destTypeName}" to route them through — add one '
						+ '(e.g. `private final _x: ${prep.destTypeName}`), wire it in the constructor, pass --via <field>, or --scaffold'
					);
			case many:
				VErr('multiple fields of type "${prep.destTypeName}" on "${prep.srcTypeName}" (${many.join(', ')}) — pass --via <field>');
		};
	}

	/**
	 * Resolves the verbatim declared type of each named source field via
	 * `TypeInfoProvider.declaredTypeSources`. Returns an error when a field
	 * has no explicit nominal annotation to mirror onto the destination.
	 */
	public static function resolveScaffoldFields(
		prep: MovePrep, names: Array<String>, plugin: GrammarPlugin
	): { error: Null<String>, fields: Array<ScaffoldField> } {
		final provider: Null<TypeInfoProvider> = plugin is TypeInfoProvider ? cast plugin : null;
		if (provider == null) return { error: 'cannot --scaffold: the grammar does not expose declared field types', fields: [] };
		final typeSources: Map<Int, String> = provider.declaredTypeSources(prep.srcSource);
		final members: Array<MemberGroup> = MoveMember.membersOf(prep.srcDecl, prep.srcSource, prep.shape, plugin.lexicalRegions);
		final fields: Array<ScaffoldField> = [];
		for (name in names) {
			final g: Null<MemberGroup> = members.find(mm -> mm.member.name == name);
			final gSpan: Null<Span> = g?.member.span;
			final type: Null<String> = gSpan != null ? typeSources[gSpan.from] : null;
			if (type == null)
				return {
					error: 'cannot --scaffold field "$name": its type on "${prep.srcTypeName}" is not an explicit nominal annotation',
					fields: []
				};
			final typeNN: String = type;
			fields.push({ name: name, type: typeNN });
		}
		return { error: null, fields: fields };
	}

	/**
	 * Emits the mirrored final fields + constructor onto the destination.
	 * With no destination constructor the block is returned to prepend to
	 * the moved-member insert; with a trivial `new() {}` the block replaces
	 * it in place; a real constructor is refused.
	 */
	public static function applyDestScaffold(
		prep: MovePrep, fields: Array<ScaffoldField>, editsByFile: Map<String, Array<{ span: Span, text: String }>>, plugin: GrammarPlugin
	): { error: Null<String>, prependBlock: String } {
		final block: Null<String> = scaffoldDestBlock(fields, prep.shape, plugin.constructs());
		if (block == null)
			return {
				error: 'the grammar builds no fields and constructor to scaffold onto "${prep.destTypeName}" — refusing (nothing written)',
				prependBlock: ''
			};
		final ctor: Null<MemberGroup> = MoveMember.constructorGroupOf(prep.destDecl, prep.destSource, prep.shape, plugin.lexicalRegions);
		if (ctor == null) return { error: null, prependBlock: block };
		if (!isTrivialCtor(prep.destSource, ctor))
			return {
				error: '"${prep.destTypeName}" already has a constructor — --scaffold targets an empty destination '
					+ '(a bare `new() {}` or no constructor)',
				prependBlock: ''
			};
		final from: Int = prep.destSource.lineStart(ctor.groupSpan.from);
		ScopeFiles.editsFor(editsByFile, prep.destFile).push({ span: new Span(from, ctor.groupSpan.to), text: block });
		return { error: null, prependBlock: '' };
	}

	/**
	 * Adds the via field to the source type and wires
	 * `<via> = new <Dest>(<fields>);` into its constructor where `viaWiringOffset` says. Refuses
	 * when the source type has no constructor to wire into.
	 */
	public static function scaffoldViaField(
		prep: MovePrep, viaName: String, fields: Array<ScaffoldField>, editsByFile: Map<String, Array<{ span: Span, text: String }>>,
		plugin: GrammarPlugin
	): Null<String> {
		final ctor: Null<MemberGroup> = MoveMember.constructorGroupOf(prep.srcDecl, prep.srcSource, prep.shape, plugin.lexicalRegions);
		if (ctor == null) return 'cannot --scaffold via field "$viaName": "${prep.srcTypeName}" has no constructor to wire it in';
		final build: Null<Constructs> = plugin.constructs();
		final parts: Null<{ field: Built, wiring: Built }> = build == null ? null : viaParts(build, viaName, prep.destTypeName, fields);
		if (parts == null) return 'the grammar builds no via field "$viaName" and its wiring — refusing (nothing written)';
		final fieldFrom: Int = prep.srcSource.lineStart(ctor.groupSpan.from);
		ScopeFiles.editsFor(editsByFile, prep.srcFile).push({ span: new Span(fieldFrom, fieldFrom), text: '\t${parts.field.text}\n\n' });
		final at: Null<Int> = viaWiringOffset(prep, ctor.member, fields);
		if (at == null) return 'cannot --scaffold via field "$viaName": could not locate the "${prep.srcTypeName}" constructor body';
		ScopeFiles.editsFor(editsByFile, prep.srcFile).push({ span: new Span(at, at), text: '\n\t\t${parts.wiring.text}' });
		return null;
	}

	/** The value named `name`, as the grammar reads it. */
	private static inline function nameOf(build: Constructs, name: String): Null<Built> {
		return build.copied(name, new Span(0, name.length), Expression);
	}

	private static inline function deriveViaName(destTypeName: String): String {
		return destTypeName == '' ? '_via' : '_${destTypeName.charAt(0).toLowerCase()}${destTypeName.substr(1)}';
	}

	private static inline function paramNameOf(fieldName: String): String {
		return fieldName.startsWith('_') ? fieldName.substr(1) : fieldName;
	}


	/**
	 * The via field `viaName` of the type `destTypeName` and the statement that gives it a new one made of `fields`, built by the
	 * grammar; null when it builds either not.
	 */
	private static function viaParts(
		build: Constructs, viaName: String, destTypeName: String, fields: Array<ScaffoldField>
	): Null<{ field: Built, wiring: Built }> {
		final destType: Null<Built> = build.typeRef(destTypeName);
		final via: Null<Built> = nameOf(build, viaName);
		final args: Array<Built> = [];
		for (f in fields) {
			final arg: Null<Built> = nameOf(build, f.name);
			if (arg == null) return null;
			args.push(arg);
		}
		if (destType == null || via == null) return null;
		final field: Null<Built> = build.member([Private], Constant, viaName, destType, null);
		final created: Null<Built> = build.instantiation(destType, args);
		final wiring: Null<Built> = created == null ? null : build.assignment(via, created);
		return field == null || wiring == null ? null : { field: field, wiring: wiring };
	}

	/**
	 * A `new() {}` with no parameters and an empty body — the auto-emitted
	 * constructor of a fresh `hxq new` class, safe for `--scaffold` to
	 * replace with a real one.
	 */
	private static function isTrivialCtor(source: String, group: MemberGroup): Bool {
		final hasParam: Bool = group.member.children.exists(c -> c.kind == 'Required' || c.kind == 'Optional');
		if (hasParam) return false;
		final body: Null<QueryNode> = group.member.children.find(c -> c.kind == 'BlockBody');
		if (body == null || body.children.length > 0) return false;
		final bodySpan: Null<Span> = body.span;
		// No parameters, no statement children, and nothing but whitespace
		// between the braces — a comment is trivia (not a child) and must
		// not be silently clobbered.
		return bodySpan != null && MoveMember.isAllWhitespace(source.substring(bodySpan.from + 1, bodySpan.to - 1));
	}

	/**
	 * The private constant field of each of `fields` plus a constructor assigning each from a parameter of its own, built by the
	 * grammar and ready to splice into an empty destination; null when the grammar builds any part not.
	 */
	private static function scaffoldDestBlock(fields: Array<ScaffoldField>, shape: RefShape, build: Null<Constructs>): Null<String> {
		final ctorName: Null<String> = shape.constructorName;
		final self: Null<String> = shape.selfReferenceText;
		if (build == null || ctorName == null) return null;
		final declared: Array<String> = [];
		final params: Array<Parameter> = [];
		final assigns: Array<Built> = [];
		for (f in fields) {
			final type: Null<Built> = build.typeRef(f.type);
			if (type == null) return null;
			final field: Null<Built> = build.member([Private], Constant, f.name, type, null);
			final p: String = paramNameOf(f.name);
			// A parameter spelled as its field shadows it, so the field is reached through the instance itself.
			final owner: Null<Built> = p != f.name || self == null ? null : nameOf(build, self);
			final shadowed: Null<Built> = owner == null ? null : build.qualified(owner, f.name);
			final target: Null<Built> = p != f.name ? nameOf(build, f.name) : shadowed;
			final value: Null<Built> = nameOf(build, p);
			final assigned: Null<Built> = target == null || value == null ? null : build.assignment(target, value);
			if (field == null || assigned == null) return null;
			declared.push('\t${field.text}');
			params.push({ name: p, type: (type: Built) });
			assigns.push(assigned);
		}
		final body: Null<Built> = build.block(assigns);
		final ctor: Null<Built> = body == null ? null : build.member([Public], Method(params), ctorName, null, body);
		return ctor == null ? null : '${declared.join('\n')}\n\n\t${ctor.text.replace('\n', '\n\t')}';
	}

	/**
	 * Wraps a scaffold via name in a `VScaffold`, refusing when the name
	 * already collides with a source member (a duplicate field or an
	 * ambiguous reference would otherwise be generated silently).
	 */
	private static function scaffoldViaResult(prep: MovePrep, name: String, lexicalRegions: (String) -> Array<LexRegion>): ViaResult {
		return MoveMember.memberGroupOf(prep.srcDecl, name, prep.srcSource, prep.shape, lexicalRegions) != null
			? VErr(
				'cannot --scaffold via field "$name": "${prep.srcTypeName}" already declares a member with that name '
				+ '— pass a different --via'
			)
			: VScaffold(name);
	}

	/**
	 * Where the via assignment goes in the source constructor `ctorMember`: right after the last top-level statement that
	 * writes one of `fields` — the destination's constructor reads them — and after a `super(…)` call, else at the top of
	 * the body; null when the body is not found. Not at the end: under `@:nullSafety(Strict)` a constructor may use a method
	 * (`_hand = { run: run }`, a call) only once every field is initialized, so an assignment appended after such a
	 * statement no longer compiles ("Cannot use method run until all instance fields are initialized"), and without null
	 * safety a method the constructor calls would meet the via field still null. A constructor that compiles under Strict
	 * has written every field before its first method use, so the statement after the last write is before it.
	 */
	private static function viaWiringOffset(prep: MovePrep, ctorMember: QueryNode, fields: Array<ScaffoldField>): Null<Int> {
		final body: Null<QueryNode> = ctorMember.children.find(c -> c.kind == 'BlockBody');
		final bodySpan: Null<Span> = body?.span;
		if (body == null || bodySpan == null) return null;
		final names: Array<String> = fields.map(f -> f.name);
		final shape: RefShape = prep.shape;
		function writes(node: QueryNode): Bool {
			final target: Null<QueryNode> = node.children[0];
			if (shape.writeParentKinds.contains(node.kind) && target != null) {
				final field: Null<QueryNode> = target.kind == shape.fieldAccessKind && target.children[0]?.name == 'this' ? target : null;
				if ((target.kind == shape.identKind || field != null) && names.contains(target.name ?? '')) return true;
			}
			return node.children.exists(writes);
		}
		function superCall(node: QueryNode): Bool {
			return node.children.exists(c ->
				c.children.length > 0 && c.children[0].kind == shape.identKind && c.children[0].name == 'super'
			);
		}
		var at: Int = bodySpan.from + 1;
		for (stmt in body.children) {
			final span: Null<Span> = stmt.span;
			if (span != null && (writes(stmt) || superCall(stmt))) at = span.to;
		}
		return at;
	}

}
