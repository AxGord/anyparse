class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m: String = cond ? '${foo(a, b)}/xxxxx ${foo(a, b)} xxxxxxxxx xxxxxxxxxxxxxx/xxx ' + bar('a', 'b') : 'other';
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
