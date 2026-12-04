package anyparse.util;

/**
 * The one answer to "which first value does a projection give over a sequence": the descent that tries each element and
 * stops at the first one the projection answers; and to "which elements of a sequence are distinct, first sighting
 * kept": `distinct` and `distinctBy`, which the `prefer-distinct` rule offers for a loop that pushes what its array does
 * not hold yet. `findMap` is marked `@:preferHelper`, so the `prefer-helper` rule finds every inlined copy of its body
 * and offers this call instead. This package imports nothing from `anyparse.*`, and it holds no state.
 */
@:nullSafety(Strict)
final class Arrays {

	/** The first non-null `f(x)` over `xs` in iteration order, or null when `f` answers none; `f` runs no further. */
	@:preferHelper
	public static function findMap<T, R>(xs: Iterable<T>, f: T -> Null<R>): Null<R> {
		for (x in xs) {
			final y: Null<R> = f(x);
			if (y != null) return y;
		}
		return null;
	}

	/**
	 * The elements of `xs` with every repeat dropped, in iteration order, the first sighting of each value kept. A String
	 * or an Int element is looked up in a map of the values seen, so those runs are linear; any other element is compared
	 * with `==` against the earlier distinct ones, as `Array.contains` compares, so a reference type goes by identity.
	 */
	public static function distinct<T>(xs: Iterable<T>): Array<T> {
		return distinctBy(xs, x -> x);
	}

	/**
	 * The elements of `xs` whose `key` no earlier element gave, in iteration order: `distinct` over the keys, keeping the
	 * element. A String or an Int key is looked up in a map, any other key compared with `==` as `distinct` compares.
	 */
	public static function distinctBy<T, K>(xs: Iterable<T>, key: T -> K): Array<T> {
		final strings: Map<String, Bool> = [];
		final ints: Map<Int, Bool> = [];
		final others: Array<K> = [];
		return [ for (x in xs) if (firstSighting(key(x), strings, ints, others)) x ];
	}

	/** Whether `k` is new to the keys seen so far, recording it: String and Int keys in their maps, the rest by `==`. */
	private static function firstSighting<K>(k: K, strings: Map<String, Bool>, ints: Map<Int, Bool>, others: Array<K>): Bool {
		if (Std.isOfType(k, String)) {
			final s: String = cast k;
			if (strings.exists(s)) return false;
			strings[s] = true;
			return true;
		}
		if (Std.isOfType(k, Int)) {
			final i: Int = cast k;
			if (ints.exists(i)) return false;
			ints[i] = true;
			return true;
		}
		if (others.contains(k)) return false;
		others.push(k);
		return true;
	}

}
