class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			'${name}xxxxxxx xxxxxxxxxxxxxx\nxx, xxxxxxx xx xxxxxxxxx xx xx/xxxxxxxxx xxxxxxx xxx xxxxxxxxxxxxxx xxx\n'
			+ 'xxxxx xxxxx, xx, xx xx xxx, xxxxxxxxx xx xxxxxxxxx xxxxxxxxx\nxxxxx/xxxxxxxxxxxxxx/xxxxxxxxxxxxxx\n'
			+ 'xxxxxxx xxx xxxxxxxxxxxxxx xxxxxxxxx xx xxxxx/xxxxxxxxxxxxxx xx xx\nxxx xxxxx xxxxxxx xxxxxxx '
			+ 'xxxxxxxxx/xxxxxxxxxxxxxx/xxxxxxxxxxxxxx, xxx\nxx xxxxxxx\nxxxxxxxxx, xxx\nxxxxxxxxx xxxxx/xxxxxxxxxxxxxx\nxxxxxxxxx\n',
			name, a
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
