class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			name, a,
			'$name\nxxxxxxxxx xxxxxxxxx xxx xxx xxxxxxxxx/${foo(a, b)}/xxxxxxxxxxxxxx $c xxx\nxxx xxx, xxxxx, xxxxxxx\n'
			+ 'xxxxxxxxxxxxxx, xx '
			+ bar('a', 'b')
			+ 'xxxxxxx, xxxxxxx xxx xxx xxxxxxx\nxxxxxxxxxxxxxx xxxxxxxxx/xxxxxxx xxxxxxxxxxxxxx xxxxxxxxx '
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
