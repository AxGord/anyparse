class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			name, a,
			'xxxxxxxxx\nxxxxxxx, xx\nxxxxxxxxx xxxxxxxxx/xx\nxx/xx xx, xxxxxxxxxxxxxx\nxxxxxxxxx xxxxxxxxx $c\nxx $c\nxxxxx xxxxxxxxx\nxx/'
			+ name
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
