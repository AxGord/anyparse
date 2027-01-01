class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			[1, 2, 3, 4],
			name,
			'xx/xxxxxxxxx xxxxxxxxxxxxxx, xx xxxxxxx xxx\nxxxxxxxxx xxxxx xxx xxx, xxxxxxxxxxxxxx xxxxx xxxxxxx xx, xxxxxxxxxxxxxx '
			+ 'xxxxxxxxxxxxxx $name xx xxxxx xxxxx xxxxx, xxxxx xxxxxxx xxxxx '
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
