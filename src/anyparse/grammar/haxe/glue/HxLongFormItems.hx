package anyparse.grammar.haxe.glue;

using Lambda;

/**
 * The one answer to "how many items of an anonymous-type list are declared in the long form" — the count the
 * `longFormItemCount >= n` wrap condition compares against (`WrapListOptions.longFormItemCount`).
 *
 * An item counts when its field is a `var` or a `final` one (`HxAnonField.VarField` / `FinalField`, optional `?` or not);
 * the short form (`a:Int`, `?a:Int`), a `function`, an `extends` clause and a `#if` group do not, and a metadata or modifier
 * group in front of the field changes nothing.
 *
 * Reached from the writer lowering as the `longFormItemCount` predicate (the inline predField of `HxAstPredLowering.generate`).
 * Untyped for the same reason as `HxTypeParamItems`: the plain and the trivia-synth node types both arrive here, the
 * latter with each Star element in its `{node: …}` wrapper, so the walk goes by constructor and field names.
 */
@:nullSafety(Strict) final class HxLongFormItems {

	/** How many of `elements` are declared in the long form. */
	public static inline function count(elements: Array<Any>): Int {
		return elements.count(isLongForm);
	}

	/** Is the list element `v` — an anonymous-type member, in its trivia wrapper or not — a `var` or a `final` field. */
	private static function isLongForm(v: Null<Any>): Bool {
		if (v == null) return false;
		if (Reflect.isEnumValue(v)) return switch Type.enumConstructor(v) {
			case 'VarField', 'FinalField': true;
			case _: false;
		};
		if (!Reflect.isObject(v) || Std.isOfType(v, String)) return false;
		final node: Null<Any> = Reflect.field(v, 'node');
		return node != null ? isLongForm(node) : isLongForm(Reflect.field(v, 'field'));
	}

}
