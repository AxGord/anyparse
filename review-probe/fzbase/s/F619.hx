class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			[1, 2, 3, 4],
			name,
			'xxxxxxxxxxxxxx xx\nxx xxxxxxx\nxxxxx xx\n'
			+ 'xxxxxxxxxxxxxx xxxxxxx, xxxxxxxxxxxxxx xxxxxxx/xxxxxxxxx xxxxx xxxxxxxxx xxxxx/xxx xxxxxxxxx\nxx xxxxxxx\n'
			+ 'xxxxxxxxx xxx xxxxxxx xxx xx xxxxx\nxxxxxxxxxxxxxx xxxxxxxxx/xxxxxxxxx xxxxxxxxx xxxxxxx/xxxxxxxxx\nxxxxxxxxxxxxxx '
		); // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
