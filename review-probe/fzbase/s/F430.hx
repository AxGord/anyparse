class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m: String =
			'xxxxxxxxx $c ${name}, ${foo(a, b)}, xxxxx xxx, xxxxxxxxxxxxxx, xx/xxxxxxxxx ${foo(a, b)}\nxxx\nxxxxxxx, $c ${foo(a, b)}, ';
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
