class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			'xxx xxx xxx xxxxxxxxxxxxxx, xxxxxxxxxxxxxx, xxxxxxxxxxxxxx/xxxxxxxxx xxxxxxxxxxxxxx xxxxxxxxx, xxxxx\n'
			+ 'xxx xx xxxxxxx, xxxxxxxxx, xxxxxxxxxxxxxx\nxxxxxxx xxxxx\nxxx\nxxx xxxxx/xxxxxxxxxxxxxx\nxx xxxxx xxxxxxxxxxxxxx\n'
			+ 'xx/xxxxxxxxx xx, xxxxxxxxxxxxxx/xxxxxxxxxxxxxx/xxxxxxx xx\nxxx xxxxxxxxx xxxxxxx/xxxxxxx, xxxxxxxxx xxxxxxxxxxxxxx xxx '
			+ 'xxxxxxxxxxxxxx xxx xxxxx, xxxxxxxxxxxxxx xxxxxxx\nxx xxx xxx xxxxx ',
			name, a
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
