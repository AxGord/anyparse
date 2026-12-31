package anyparse.check.scan;

import anyparse.check.scan.OperandBinder.Located;
import anyparse.query.BoolExprShape;
import anyparse.query.NominalTypes;
import anyparse.query.Refs.RefHit;
import anyparse.query.ShapeVocab;
import anyparse.query.SymbolIndex;
import anyparse.query.TypeSyntax;

/** How the type an element of an array literal has by itself stands to the one expected of it (`ElementFit.of`). */
enum ElementVerdict {

	/**
	 * The expected type, or nothing written expects one. Nothing written names the type of `unnamed`, the element itself or
	 * branches of it: of those only the compiler's facts tell.
	 */
	Fits(unnamed: Array<QueryNode>);

	/** Another type, a type taken from the position, or an expectation that is no array. */
	Other;

}

/** What the position of an array literal expects of its elements. */
private enum ElementExpectation {

	/** Elements of the type `type`. */
	Element(type: Located);

	/** An abstract whose clauses do not say which array it is made from. */
	Unread;

	/** No array. */
	NoArray;

}

/**
 * The one answer to "does an element of this array literal have by itself the type its position gives it", over one file: a
 * literal passes the element type expected of it into its elements, which a value typed alone (the lambda of `map`) never
 * sees. The expected element is the argument of the standard `Array` the position writes, or of the one an abstract written
 * there is made `from`; the element's own type is read as written — a member's, a local function's result — and compared by
 * `WrittenTypeIdentity`.
 */
@:nullSafety(Strict) @:access(anyparse.check.scan.OperandBinder) final class ElementFit {

	private final _binder: OperandBinder;
	private final _identity: WrittenTypeIdentity;
	private final _nominal: (QueryNode) -> Null<String>;
	private final _source: (QueryNode) -> Null<String>;
	private final _arrayNames: Array<String>;
	private final _conditionalKinds: Array<String>;
	private final _operandKinds: Array<String>;

	private function new(binder: OperandBinder, nominal: (QueryNode) -> Null<String>, source: (QueryNode) -> Null<String>) {
		final shape: RefShape = binder._shape;
		_binder = binder;
		_identity = WrittenTypeIdentity.of(binder);
		_nominal = nominal;
		_source = source;
		_arrayNames = shape.arrayTypeNames ?? [];
		_conditionalKinds = [ for (k in [shape.ternaryKind].concat(shape.ifExpressionKinds ?? [])) if (k != null) k ];
		_operandKinds = [
			for (k in [
				shape.identKind,
				shape.callKind,
				shape.fieldAccessKind,
				shape.indexAccessKind,
				shape.newExprKind
			]) if (k != null) k
		];
	}

	/**
	 * How the type of `element`, an element of the array literal `literal`, stands to the one expected where `literal` is
	 * written: a conditional fits as the worst of its branches does, each typed alone.
	 */
	public function of(literal: QueryNode, element: QueryNode): ElementVerdict {
		final expected: Null<Located> = _binder.expectedTypeOf(literal);
		if (expected == null) return Fits([]);
		final parts: Array<QueryNode> = partsOf(element);
		return switch elementOf(expected) {
			case NoArray: Other;
			case Unread: Fits(parts);
			case Element(type):
				final unnamed: Array<QueryNode> = [];
				for (part in parts) switch against(part, type) {
					case Fits(values):
						for (value in values) unnamed.push(value);
					case Other:
						return Other;
				}
				Fits(unnamed);
		}
	}

	/** The element an array literal takes from the type `written`, a nullable wrapper around it peeled. */
	private function elementOf(written: Located): ElementExpectation {
		final bound: Located = WrittenTypeIdentity.boundOf(written);
		final peeled: String = NominalTypes.unwrapNullable(bound.text.trim(), _binder._wrappers, _binder._index.typeSyntax);
		final type: Located = WrittenTypeIdentity.partOf(bound, peeled);
		final element: Null<Located> = arrayElementOf(type);
		return if (element != null) Element(element) else switch _binder.locatedTier(type) {
			case Bound([decl]): abstractElementOf(decl, type);
			case _: NoArray;
		}
	}

	/** The argument of the standard `Array` that `written` is, where `written` is; null for any other type. */
	private function arrayElementOf(written: Located): Null<Located> {
		final writer: String = written.host?.file.file ?? _binder._file;
		return switch _binder._index.typeSyntax(written.text)?.shape {
			case Nominal(path, [element]) if (
				_arrayNames.contains(path) && !NominalTypes.shadowedByNonStdType(_binder._index, path, writer)
			):
				WrittenTypeIdentity.partOf(written, element.text);
			case _: null;
		}
	}

	/**
	 * The element an array literal takes from `written`, naming the declaration `decl`: that of the array the one such `from`
	 * clause of an abstract writes, its type parameters bound to the arguments of `written`. Haxe 4.3.7 passes no element on
	 * where several clauses write an array.
	 */
	private function abstractElementOf(decl: ResolvedType, written: Located): ElementExpectation {
		final clauses: Null<Array<CastClauses>> = _binder._index.typing.casts.clausesOf(decl);
		if (clauses == null) return NoArray;
		final params: Array<String> = decl.type.typeParamNames;
		final args: Array<String> = _binder._index.typeSyntax(written.text)?.argumentTexts() ?? [];
		if (clauses.length != 1 || args.length != params.length) return Unread;
		final bindings: Map<String, Located> = [ for (i => name in params) name => WrittenTypeIdentity.partOf(written, args[i]) ];
		final elements: Array<Null<Located>> = [
			for (from in clauses[0].from)
				arrayElementOf({
					text: from.trim(),
					at: decl.type.span.from,
					host: decl.file.file == _binder._file ? null : { file: decl.file, params: params },
					bindings: bindings
				})
		];
		return switch elements.filter(e -> e != null) {
			case [element] if (element != null): Element(element);
			case _: Unread;
		}
	}

	/** The values `value` ends in: the branches of a conditional, through parentheses, else itself. */
	private function partsOf(value: QueryNode): Array<QueryNode> {
		final bare: QueryNode = BoolExprShape.unwrapParens(value, _binder._shape.parenKind);
		return _conditionalKinds.contains(bare.kind) ? bare.children.slice(1).flatMap(partsOf) : [bare];
	}

	/** How the type `value`, no conditional, has by itself stands to `expected`. */
	private function against(value: QueryNode, expected: Located): ElementVerdict {
		final name: Null<String> = _nominal(value);
		final own: Null<Located> = ownTypeOf(value);
		return switch _binder._index.typeSyntax(WrittenTypeIdentity.boundOf(expected).text.trim())?.shape {
			case _ if (own != null): _identity.same(own, expected) ? Fits([]) : Other;
			case Nominal(path, []) if (path == name): Fits([]);
			case Nominal(path, _) if (name != null && path != name): Other;
			case _: _operandKinds.contains(value.kind) ? Fits([value]) : Other;
		}
	}

	/** The type `value` is written with, where that is written: a call of a local function has the one the function writes. */
	private function ownTypeOf(value: QueryNode): Null<Located> {
		final span: Null<Span> = value.span;
		final written: Null<String> = _source(value);
		if (span != null && written != null) return { text: written, at: span.from };
		if (value.kind != _binder._shape.callKind) return null;
		final callee: Null<RefHit> = _binder.hitOf(value.children[0]);
		final fn: Null<QueryNode> = callee?.bindingNode;
		return fn == null || !ShapeVocab.localFunctionScopeKinds(_binder._shape).contains(fn.kind) ? null : _binder.returnOf(fn);
	}

	/** The fit over `file`, read as `source` and `tree`; null when the grammar carries no type information. */
	public static function forFile(
		plugin: GrammarPlugin, file: String, source: String, tree: QueryNode, index: SymbolIndex
	): Null<ElementFit> {
		final binder: Null<OperandBinder> = OperandBinder.forFile(plugin, file, source, tree, index);
		final nominal: Null<(QueryNode) -> Null<String>> = CheckScan.typeNominalResolver(source, plugin, tree, file, index);
		final written: Null<(QueryNode) -> Null<String>> = CheckScan.typeSourceResolver(source, plugin, tree, file, index);
		return binder == null || nominal == null || written == null ? null : new ElementFit(binder, nominal, written);
	}

}
