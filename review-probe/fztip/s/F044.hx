class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			[1, 2, 3, 4],
			name,
			'xxxxx xxxxxxx/xxx xxxxxxxxx xx/xxxxxxxxxxxxxx xxxxxxx xxx xx xx xxx, xx/xxxxxxxxxxxxxx xxxxx\n'
			+ 'xxxxxxxxxxxxxx xx, xxxxxxxxxxxxxx\nxxx, xxxxxxxxx xxxxxxxxxxxxxx xxxxx xx xxxxxxxxx xxx\nxxxxxxxxxxxxxx\n'
			+ 'xx, xxxxxxx xxx/xxx\nxxxxxxxxxxxxxx xxxxx xxx, xxxxxxxxx xxxxx\nxxxxxxx, xxxxx\nxxxxxxxxxxxxxx\n'
			+ 'xxxxxxx xxxxxxx xxxxxxx xxxxxxxxxxxxxx xxxxxxxxx xxxxxxxxxxxxxx xxx\nxxxxxxxxx/xxxxxxxxxxxxxx xxxxxxxxx xxxxxxx, '
		); // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
