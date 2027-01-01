class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			'xxxxxxx xx xx xxx xxxxxxxxx\nxxx xx xxxxxxxxxxxxxx xxxxx xxxxxxx, xx xxxxxxx/xx/xxxxxxxxxxxxxx, xxx/xxx xxx\n'
			+ 'xx xxxxxxx xxxxx xxxxxxxxxxxxxx xxxxxxxxxxxxxx xxxxxxx xxxxx, xxxxxxx\n'
			+ 'xxxxxxx xxxxxxxxxxxxxx xxxxxxxxxxxxxx xxxxxxxxxxxxxx, xxxxxxx/xxxxxxxxx xxxxxxxxx, xxxxxxxxxxxxxx $name'
			+ '/xxxxx/xxx xxxxxxx, xxxxxxx, xxxxxxxxxxxxxx\n$name\nxxxxxxxxxxxxxx\nxxxxx/xx xxxxx\nxxxxxxx/xxxxx xx/xxxxxxx, xxx ',
			name, a
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
