package anyparse.check.scan;

import anyparse.check.scan.OperandBinder.Located;
import anyparse.query.AbstractCasts;
import anyparse.query.MemberLookup.HostedMembers;
import anyparse.query.Refs.RefHit;
import anyparse.query.SupertypeWalk;
import anyparse.query.SymbolIndex;
import anyparse.query.TypeResolver;

using anyparse.util.Arrays;

/**
 * The type a member is WRITTEN with where it is declared, for the operand binder's expectations: the one answer to "what
 * type does this member write, as this access or this structure reaches it". The owner's type parameters are bound to the
 * arguments the access writes; several declarations of one member, under `#if`, answer where they all write one type, and a
 * member some build may reach elsewhere (`inEveryBuild`) gives an assigned target nothing.
 */
@:nullSafety(Strict) @:access(anyparse.check.scan.OperandBinder) @:access(anyparse.check.scan.OperandCallees) final class MemberSources {

	/**
	 * The type of the member the assignment target `target` names: `recv.m` on a receiver of one declaration, a static off a
	 * type name too, or a bare name the enclosing type inherits. Null for a name this file declares, whose annotation the binder
	 * reads itself, and for a binder of one build (`OperandBinder.settledElse`).
	 */
	public static function ofTarget(binder: OperandBinder, target: QueryNode): Null<Located> {
		final name: Null<String> = target.name;
		if (name == null || binder._settled != null) return null;
		final at: Null<Span> = target.span;
		if (binder._identKinds.contains(target.kind)) {
			final above: Null<HostedMembers> = at == null ? null : inherited(binder, name, at);
			return above == null ? null : writtenBy(binder, above, []);
		}
		final receiver: QueryNode = target.children[0];
		final declaredType: Null<Located> = switch binder.receiverDecls(receiver) {
			case [owner]:
				final declared: Null<HostedMembers> = binder.declarationOf(owner, name);
				declared == null ? null : writtenBy(binder, declared, OperandCallees.ownerBindings(binder, receiver, owner, declared.host));
			case _: null;
		}
		if (declaredType != null || receiver.name != binder._shape.selfReferenceText) return declaredType;
		final file: Null<FileInfo> = binder._index.fileInfo(binder._entry.file);
		return at == null || file == null ? null : ofOwnBranch(binder, at, file, name);
	}

	/**
	 * The type of the field `name` of the structure the typedef `outer` names declares; null for any other type, and for a binder
	 * of one build (`OperandBinder.settledElse`), which may have taken `outer` off a callee the others do not reach.
	 */
	public static function ofStructure(binder: OperandBinder, outer: Located, name: String): Null<Located> {
		return binder._settled != null
			? null
			: switch binder.locatedTier(outer) {
				case Bound([decl]) if (decl.type.isAnonStruct):
					final args: Array<String> = binder._index.typeSyntax(outer.text)?.argumentTexts() ?? [];
					final params: Array<String> = decl.type.typeParamNames;
					final bindings: Map<String, Located> = [ for (i => arg in args) params[i] => WrittenTypeIdentity.partOf(outer, arg) ];
					writtenBy(binder, { members: decl.type.members.filter(m -> m.name == name), host: decl }, bindings);
				case _: null;
			}
	}

	/**
	 * The member the bare `name` read at `span` reaches by inheritance, through an implicit `this` — 4.3.7 resolves a bare name to
	 * a field of the class before an import or a module-level value —, where it is declared. Null for a name the file binds or a
	 * `case` capture may bind, and for a supertype's static, which is not in scope bare.
	 */
	public static function inherited(binder: OperandBinder, name: String, span: Span): Null<HostedMembers> {
		final hit: Null<RefHit> = TypeResolver.resolveBindingHit(name, span, binder._entry.tree, binder._shape);
		if (OperandBinder.bindsHere(hit) || binder.capturedBetween(name, span, null)) return null;
		final owner: Null<ResolvedType> = binder.enclosingDeclaration(span);
		final declared: Null<HostedMembers> = owner == null ? null : binder.declarationOf(owner, name);
		return declared == null || declared.members.exists(m -> m.isStatic) ? null : declared;
	}

	/**
	 * `declared`, where `owner` declares or inherits `name`, when every build reaches it there. Null where an `#if` branch of a
	 * type on the way declares no `name`: the index keeps the supertypes of one branch only, and the others may reach another
	 * member.
	 */
	public static function inEveryBuild(
		binder: OperandBinder, owner: ResolvedType, declared: HostedMembers, name: String
	): Null<HostedMembers> {
		final varies: (ResolvedType) -> Bool = r ->
			r.type.branches.length > 1 && r.type.branches.exists(b -> !AbstractCasts.membersOf(r, b).exists(m -> m.name == name));
		final differs: Bool = declared.host.type == owner.type
			? varies(owner)
			: SupertypeWalk.closureAny(binder._index.refs, [owner], true, varies);
		return differs ? null : declared;
	}

	/**
	 * The type the member `declared` holds is written with, where its host declares it: the one text all its declarations write, under
	 * `#if` or not. Null where two of them differ and where one is written with no type.
	 */
	private static function writtenBy(binder: OperandBinder, declared: HostedMembers, bindings: Map<String, Located>): Null<Located> {
		final file: FileInfo = declared.host.file;
		return switch declared.members.map(m -> m.typeSource).distinct() {
			case [written] if (written != null): {
				text: written,
				at: declared.members[0].declFrom,
				host: file.file == binder._entry.file ? null : { file: file, params: declared.host.type.typeParamNames },
				bindings: bindings
			};
			case _: null;
		}
	}

	/**
	 * The type of the field `name` as the `#if` branch of a type of `file` holding `at`, an assignment to `this.<name>`, declares it
	 * itself: the branch the index does not keep has no other reading. None in an abstract, where `this` is the underlying value.
	 */
	private static function ofOwnBranch(binder: OperandBinder, at: Span, file: FileInfo, name: String): Null<Located> {
		for (type in file.types) for (branch in type.branches) if (branch.span.from <= at.from && at.to <= branch.span.to) {
			if ((binder._shape.underlyingThisTypeKinds ?? []).contains(branch.kind)) return null;
			final host: ResolvedType = { file: file, type: type };
			return writtenBy(binder, { members: AbstractCasts.membersOf(host, branch).filter(m -> m.name == name), host: host }, []);
		}
		return null;
	}

}
