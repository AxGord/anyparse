class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			'xxx, xxx, xxx, xx\nxxxxxxxxx\nxxxxxxx, xx xx/xxxxxxx xxx\n'
			+ 'xxxxxxxxx xxxxxxxxxxxxxx xxx xxxxx, xxxxx xxxxxxx xxxxxxxxx xxxxx xxxxxxx/xxxxxxx xxxxxxx, xxxxxxxxx, xxx xxxxxxxxxxxxxx '
			+ 'xxxxxxx xxxxxxx xxxxxxxxxxxxxx/xxx xxxxxxxxx, xxxxxxxxxxxxxx xxxxxxxxxxxxxx\nxxxxxxx ',
			name, a
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
