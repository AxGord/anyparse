class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			[1, 2, 3, 4],
			name,
			'xxx xxx xxxxxxx, xxx, xxxxxxx xxxxx/xx\nxxxxxxx xxxxxxxxx xxx, xxx/xxxxxxxxx/xx xxx xxxxx, xx/xx/xxxxxxxxxxxxxx xxx\n'
			+ 'xxxxxxxxxxxxxx\n$name'
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
