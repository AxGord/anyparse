package anyparse.check.scan;

import anyparse.query.SymbolIndex;

/**
 * The one answer to "which member does the read `recv.name` call, when the abstract of `recv` declares no `name`": its
 * `@:op(a.b)` read resolver.
 */
@:nullSafety(Strict) final class FieldResolver {

	/**
	 * The resolver a read of `name` in the file `from` calls on the abstract `owner`, whose closure provably declares no
	 * `name`. 4.3.7 binds a static extension of that name FIRST (`r.foo` under `using Ext` is the extension even beside a
	 * resolver), so every `using` the file sees, its own and the ambient chain's, must provably declare no static `name`. The
	 * resolver is the one taking the name alone: one taking a value too answers a write. Null for every other owner: not an
	 * abstract, built by a macro, under a `#if`, declaring several read resolvers, or bringing extensions of its own or
	 * forwarding its underlying type (`MemberLookup.declarationFreeOfExtensionTypes`).
	 */
	public static function of(owner: ResolvedType, name: String, from: String, shape: RefShape, index: SymbolIndex): Null<MemberInfo> {
		final t: TypeDeclInfo = owner.type;
		final fieldKind: Null<String> = shape.fieldAccessKind;
		final fi: Null<FileInfo> = index.fileInfo(from);
		final resolvers: Array<MemberInfo> = fieldKind == null
			? [] : t.members.filter(m -> m.operatorOverloads.contains(fieldKind) && m.paramTypeSources.length == 1);
		return fi == null || resolvers.length != 1
			|| !(shape.underlyingThisTypeKinds ?? []).contains(t.kind)
			|| t.hasBuild || t.guarded
			|| !index.typing.members.declarationFreeOfExtensionTypes(owner)
			|| index.typing.extensions.maySupply(fi, name)
			? null : resolvers[0];
	}

}
