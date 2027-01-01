package anyparse.check.scan;

import anyparse.check.scan.OperandBinder.Located;
import anyparse.query.LoopBinders;
import anyparse.query.MemberLookup;
import anyparse.query.NominalTypes;
import anyparse.query.StdResolver;
import anyparse.query.SymbolIndex;
import anyparse.query.TypeNameBinding.Tier;

/**
 * What the binder of a loop binds to, for the operand binder (`OperandBinder`, its `loopElement` arc): the key or the
 * element of a container whose type is written where it is declared, the integer of an interval. Which part of the container's
 * type a binder is, `LoopBinders` answers; here the container must also be PROVEN the std's, since a namesake iterates as it
 * likes.
 */
@:nullSafety(Strict) @:access(anyparse.check.scan.OperandBinder) final class OperandLoops {

	/**
	 * The type of the loop binder at `from`. Over an interval of two built-in operands, which no overload can give another
	 * type, the integer type; over a std container (`SymbolIndex.denotesStdType`) — a binding this file annotates, or a member
	 * read or call whose declaration writes its type (`memberTypeOf`) — the key or the element the container writes, bound where
	 * it is written. Null for every other iterable, `Unknown` for a std container whose binder type is not known.
	 */
	public static function binderTier(from: Int, binder: OperandBinder): Null<Tier> {
		final binding: Null<LoopBinding> = LoopBinders.bindingAt(binder._entry.tree, from, binder._shape);
		if (binding == null) return null;
		final iterable: QueryNode = binding.iterable;
		if (iterable.kind == binder._shape.intervalKind) return intervalTier(iterable, from, binder);
		final container: Null<Located> = binder.annotationOf(binder.hitOf(iterable)?.bindingSpan?.from) ?? memberTypeOf(iterable, binder);
		final path: Null<String> = container == null ? null : NominalTypes.outerPathOf(container.text, [], binder._index.typeSyntax);
		if (container == null || path == null) return null;
		if (!binder._index.denotesStdType(path, container.host?.file.file ?? binder._entry.file)) return null;
		final written: Null<String> = LoopBinders.typeSource(container.text, binding.isKey, binder._shape, binder._index.typeSyntax);
		return written == null ? Unknown : binder.locatedTier(OperandBinder.EXPECTATION.part(container, written, binder));
	}

	/** The integer type a loop over `interval` binds at `from`; null unless both its operands are built-in values. */
	private static function intervalTier(interval: QueryNode, from: Int, binder: OperandBinder): Null<Tier> {
		return interval.children.foreach(isBuiltinValue.bind(_, binder))
			? binder.writtenTier(binder._shape.coreValueTypes?.integer, from) : null;
	}

	/** Whether `node` is a literal, or an operand whose type is a built-in of the std, which overloads nothing. */
	private static function isBuiltinValue(node: QueryNode, binder: OperandBinder): Bool {
		return (binder._shape.literalTypeNames?.exists(node.kind) ?? false) || switch binder.tierOf(node) {
			case Free: true;
			case Bound(decls): decls.foreach(d -> binder._builtins.contains(d.type.name) && StdResolver.isStdFile(d.file.file));
			case Unknown: false;
		};
	}

	/**
	 * The type `node` — a member read or a method call — is written with where its one declaration stands: the member as the
	 * receiver's one declaration declares it, or the resolver a read of an undeclared field calls (`FieldResolver`). Null
	 * for any other expression, and where the declaration is not proven or writes no type.
	 */
	private static function memberTypeOf(node: QueryNode, binder: OperandBinder): Null<Located> {
		final call: Bool = node.kind == binder._shape.callKind;
		final access: QueryNode = call ? node.children[0] : node;
		final name: Null<String> = access.name;
		if (name == null || access.kind != binder._shape.fieldAccessKind) return null;
		final owners: Array<ResolvedType> = binder.receiverDecls(access.children[0]) ?? [];
		if (owners.length != 1) return null;
		final owner: ResolvedType = owners[0];
		final resolver: Null<MemberInfo> = binder._index.typing.members.declarationLacksMember(owner, name)
			? FieldResolver.of(owner, name, binder._entry.file, binder._shape, binder._index) : null;
		final found: Null<HostedMembers> = resolver == null ? binder.declarationOf(owner, name) : { members: [resolver], host: owner };
		if (found == null || found.members.length != 1) return null;
		final member: MemberInfo = found.members[0];
		final written: Null<String> = call || resolver != null ? member.returnSource : member.typeSource;
		return written == null || !OperandBinder.typedByItsReturn(member)
			? null
			: {
				text: written,
				at: member.declFrom,
				host: { file: found.host.file, params: found.host.type.typeParamNames.concat(member.typeParamNames) }
			};
	}

}
