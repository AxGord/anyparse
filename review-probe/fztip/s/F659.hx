class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			[1, 2, 3, 4],
			name,
			'xxxxxxxxx/xxxxxxx, xxxxxxx xx/xxxxx xxxxx xx xx xx, xx, xx, xxxxxxxxx xxxxxxxxx xxxxx\n'
			+ 'xxxxx xxx xxxxxxx/xx xxxxxxxxxxxxxx xxxxxxx xxxxxxxxxxxxxx/xxxxxxx xxx xxxxx xxx xxxxxxxxxxxxxx\n'
			+ 'xxxxxxx xxxxxxx, xxxxxxx/xxxxxxxxx xx xx xxx xxxxxxxxx xxxxx, xxxxx xx/xxxxx $name'
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
