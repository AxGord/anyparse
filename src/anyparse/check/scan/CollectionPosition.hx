package anyparse.check.scan;

import anyparse.check.scan.OperandBinder.Located;
import anyparse.check.scan.OperandBinder.WrittenHost;
import anyparse.query.ExpectedTypes;
import anyparse.query.NominalTypes;
import anyparse.query.SymbolIndex;
import anyparse.query.TypeSyntax;

/** What the position of an empty collection construction makes of `[]` written there instead (`CollectionPosition.of`). */
enum LiteralPosition {

	/** The same collection, of the same type arguments. */
	Gives;

	/**
	 * Not known to be it: the position expects `type`. `erases` where that type says nothing of its value (a dynamic one, a
	 * type parameter): `[]` compiles there and is an array of nothing known.
	 */
	Expects(type: String, erases: Bool);

	/** An array: the position is the value of an index write whose container gives it no type. */
	IndexWrite;

	/** The collection, but the call is a map's `set`, and the index write it is to be spelled as would give `[]` no type. */
	SetCall;

	/** Not known: nothing written that is read says what the position expects. */
	Silent;

}

/**
 * The one answer to "does `[]` written in place of this empty collection construction stay that collection", over one file:
 * the type expected there (`OperandBinder.expectedTypeOf`) is the standard collection by its written name, its arguments the
 * ones the construction writes. An abstract or an alias over the collection is another type here. An index write is asked of
 * its container (`IndexWriteLiteral`).
 */
@:nullSafety(Strict) @:access(anyparse.check.scan.OperandBinder) final class CollectionPosition {

	private final _binder: OperandBinder;
	private final _identity: WrittenTypeIdentity;
	private final _indexWrites: IndexWriteLiteral;
	private final _typeOf: (QueryNode) -> Null<String>;

	private function new(binder: OperandBinder, indexWrites: IndexWriteLiteral, typeOf: (QueryNode) -> Null<String>) {
		_binder = binder;
		_identity = WrittenTypeIdentity.of(binder);
		_indexWrites = indexWrites;
		_typeOf = typeOf;
	}

	/** What `[]` is where the argument-less construction `node` of the collection `typeName` stands. */
	public function of(node: QueryNode, typeName: String): LiteralPosition {
		final lineage: Null<Lineage> = ExpectedTypes.lineageOf(_binder._entry.tree, node);
		if (lineage == null) return Silent;
		final level: Int = _binder._expectation.levelAroundOperators(lineage, []);
		final holder: QueryNode = lineage.nodes[level];
		final container: QueryNode = holder.children[0];
		if (
			holder.kind == _binder._shape.assignKind && container.kind == _binder._shape.indexAccessKind
		) return switch _indexWrites.empty(container, typeName, _typeOf) {
			case Typed: Gives;
			case Untyped: IndexWrite;
			case Unproven: Silent;
		}
		final set: Bool = container.kind == _binder._shape.fieldAccessKind && container.name == IndexWriteLiteral.SET_METHOD;
		return set && _indexWrites.empty(container, typeName, _typeOf) == Untyped ? SetCall : expected(node, typeName);
	}

	/** The verdict of the type written for the position of `node`, a nullable wrapper around it peeled. */
	private function expected(node: QueryNode, typeName: String): LiteralPosition {
		final found: Null<Located> = _binder.expectedTypeOf(node);
		if (found == null) return Silent;
		final bound: Located = WrittenTypeIdentity.boundOf(found);
		final text: String = NominalTypes.unwrapNullable(bound.text.trim(), _binder._wrappers, _binder._index.typeSyntax);
		final type: Located = WrittenTypeIdentity.partOf(bound, text);
		return switch _binder._index.typeSyntax(text)?.shape {
			case Nominal(path, args) if (path == typeName && isStandard(path, type) && takesArguments(node, type, args)): Gives;
			case Nominal(path, []) if (erases(path, type)):
				// an array of nothing known is what both spellings are by themselves
				node.typeArgCount == 0 && (_binder._shape.arrayTypeNames ?? []).contains(typeName) ? Gives : Expects(text, true);
			case _: Expects(text, false);
		}
	}

	/** Whether no project type may be what `path` names where `written` is written. */
	private function isStandard(path: String, written: Located): Bool {
		return !NominalTypes.shadowedByNonStdType(_binder._index, path, written.host?.file.file ?? _binder._entry.file);
	}

	/** Whether the type arguments `node` writes are `args`, the ones of `expected`; a construction writing none takes them. */
	private function takesArguments(node: QueryNode, expected: Located, args: Array<TypeSyntax>): Bool {
		for (i => own in node.children.slice(0, node.typeArgCount)) {
			final at: Null<Span> = own.span;
			final arg: Null<TypeSyntax> = args[i];
			if (at == null || arg == null) return false;
			final written: Located = { text: _binder._entry.source.substring(at.from, at.to), at: at.from };
			if (!_identity.same(written, WrittenTypeIdentity.partOf(expected, arg.text))) return false;
		}
		return true;
	}

	/** Whether the type `path` names where `written` is written says nothing of its value: a dynamic type or a type parameter. */
	private function erases(path: String, written: Located): Bool {
		final shape: RefShape = _binder._shape;
		final host: Null<WrittenHost> = written.host;
		final isParam: Bool = host == null ? _binder._declared.typeParamOwnerAt(path, written.at) != null : host.params.contains(path);
		return isParam || path == shape.rawDynamicTypeName || path == shape.topTypeName;
	}

	/** The positions of `file`, read as `source` and `tree`; null when the grammar carries no type information. */
	public static function forFile(
		plugin: GrammarPlugin, file: String, source: String, tree: QueryNode, index: SymbolIndex
	): Null<CollectionPosition> {
		final binder: Null<OperandBinder> = OperandBinder.forFile(plugin, file, source, tree, index, true);
		return binder == null
			? null
			: new CollectionPosition(
				binder, new IndexWriteLiteral(plugin, () -> index), LoopScan.lazyPathTypes(source, plugin, tree, file, () -> index)
			);
	}

}
