package anyparse.check.scan;

import anyparse.query.NominalTypes;
import anyparse.query.SourceText;
import anyparse.query.SymbolIndex;
import anyparse.query.TypeSyntax;

/** What an empty collection literal is at the right of an index write (`IndexWriteLiteral.empty`). */
enum EmptyLiteral {

	/** The collection asked about: the write gives it the type, or it is that collection by itself. */
	Typed;

	/** An array, where the container holds another collection: the write gives it no type. */
	Untyped;

	/** Not known: the container or what it holds is not written, or is of another type than the one asked about. */
	Unproven;

}

/** What a container holds, and whether its index write gives the value written the type of it. */
private typedef Slot = { final held: String; final typesValue: Bool; };

/**
 * The one answer to "does an index write give this collection literal its type". The write into an `Array` types its value
 * against the element; that of a map abstract is an operator the compiler picks by the value's own type (Haxe 4.3.7), so a
 * literal there is what it is by itself. Every other container is unproven.
 */
@:nullSafety(Strict) final class IndexWriteLiteral {

	/** The method of a map an index write stands for. */
	public static final SET_METHOD: String = 'set';

	private final _shape: RefShape;
	private final _typeSyntax: TypeSyntaxReader;
	private final _symbols: () -> Null<SymbolIndex>;

	public function new(plugin: GrammarPlugin, symbols: () -> Null<SymbolIndex>) {
		_shape = plugin.refShape();
		_typeSyntax = plugin.typeSyntax;
		_symbols = symbols;
	}

	/**
	 * What an empty literal assigned to the index access `target` is, where a `typeName` is wanted — or, for a `target` that
	 * is the `set` access of a map, what it is once that call is an index write. `typeOf` is the written type an expression has.
	 */
	public function empty(target: QueryNode, typeName: String, typeOf: (QueryNode) -> Null<String>): EmptyLiteral {
		final slot: Null<Slot> = slotAt(target, typeOf);
		return if (slot == null || NominalTypes.outerNominalOf(slot.held, _typeSyntax) != typeName)
			Unproven
		else if (slot.typesValue || arrayElementOf(slot.held) != null)
			Typed
		else
			Untyped;
	}

	/**
	 * Whether every collection literal `value` ends in stays what it is when `value`, an argument typed against what the map
	 * `container` holds, is written to an index of it instead. `ownType` is the written type an expression has by itself.
	 */
	public function keeps(container: String, value: QueryNode, ownType: (QueryNode) -> Null<String>): Bool {
		final literals: Array<QueryNode> = ElementFit.valuesOf(value, _shape).filter(v -> v.kind == _shape.arrayLiteralKind);
		if (literals.length == 0) return true;
		final written: Null<String> = held(container);
		final element: Null<TypeSyntax> = written == null ? null : arrayElementOf(written);
		return element != null && literals.foreach(literal -> literal.children.foreach(e -> isOfType(ownType(e), element)));
	}

	/** The written type of what the container written as `container` holds, out of a nullable wrapper; null for any other type. */
	public function held(container: String): Null<String> {
		return slotOf(container)?.held;
	}

	private inline function peeled(written: String): String {
		return NominalTypes.memberLookupReceiverSource(written, _shape.nullableWrapperTypeNames ?? [], _typeSyntax);
	}

	/**
	 * The element of the standard array `written` is; null for any other type. The file that writes it is not known here, as a member of
	 * another file may type the container, so any namesake counts.
	 */
	private inline function arrayElementOf(written: String): Null<TypeSyntax> {
		return NominalTypes.arrayElementOf(written, _shape, _symbols(), _typeSyntax, null);
	}

	private function slotOf(container: String): Null<Slot> {
		final written: String = peeled(container);
		final element: Null<TypeSyntax> = arrayElementOf(written);
		if (element != null) return { held: peeled(element.text), typesValue: true };
		return switch _typeSyntax(written)?.shape {
			case Nominal(path, [_, value]) if ((_shape.mapAbstractTypeNames ?? []).contains(SourceText.lastSegment(path))):
				{ held: peeled(value.text), typesValue: false };
			case _: null;
		}
	}

	private function isOfType(own: Null<String>, expected: TypeSyntax): Bool {
		return own != null && _typeSyntax(own)?.spellsAs(expected) == true;
	}

	/** The slot the index access `access` names: a container that is an index access too is what the slot it names holds. */
	private function slotAt(access: QueryNode, typeOf: (QueryNode) -> Null<String>): Null<Slot> {
		final container: QueryNode = access.children[0];
		final written: Null<String> = container.kind == _shape.indexAccessKind ? slotAt(container, typeOf)?.held : typeOf(container);
		return written == null ? null : slotOf(written);
	}

}
