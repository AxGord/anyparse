class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			name, a,
			'xxxxxxxxx xx xx xxx xxxxxxxxxxxxxx xxxxxxxxxxxxxx xxxxxxxxx/xxxxx xxxxxxxxxxxxxx xxxxxxxxx, xxxxxxxxxxxxxx\nxxxxx/xx $name\n'
			+ 'xxxxxxxxx xxx xxxxxxxxx/xxxxxxxxx xxxxxxxxxxxxxx, xxx, '
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
