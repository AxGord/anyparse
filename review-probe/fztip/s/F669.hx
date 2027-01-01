class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			'xxxxxxx xxxxx xxxxxxxxx xxxxxxx xxxxxxxxx\nxxxxxxx xxxxx xx xxxxxxxxxxxxxx xxxxxxxxxxxxxx\n'
			+ 'xxx/xxxxxxx xxxxx, xxxxxxxxxxxxxx/xxxxxxx\nxx\nxxxxxxxxxxxxxx xx xxxxx\nxxxxxxxxx\nxx xxxxx\n'
			+ 'xxxxxxx xxxxxxxxx, xxxxx/xxx xx xxxxxxx xxxxxxxxxxxxxx\nxxx\nxxxxxxxxxxxxxx/',
			name, a
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
