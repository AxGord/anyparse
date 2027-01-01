class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			'xxxxxxxxxxxxxx\n${name}/${foo(a, b)}\nxxxxxxxxx\nxxxxx xxxxxxx/xxxxxxxxx, xxx, xxxxxxx\nxxx xxxxxxxxxxxxxx xxx xxxxxxxxxxxxxx/',
			name, a
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
