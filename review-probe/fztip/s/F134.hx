class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m: String = 'xxxxx xxx xxxxxxxxx xxxxxxx\nxxxxxxxxx/xxxxxxx xxxxxxxxx\nxxx xxx\nxxxxxxxxx xxxxx, xxxxx xxxxx, xxx\n'
			+ 'xxxxxxxxx\nxxxxx xx xxxxxxxxx xxxxx xxxxxxx, xx, xxxxxxxxx\nxxx xxxxxxxxx xx\nxxxxx, xxxxxxxxxxxxxx\n'
			+ 'xxxxxxxxxxxxxx, xxxxxxx\nxxxxxxxxx, xx xxx xx/xx xxxxx xxxxxxxxx\n'
			+ bar('a', 'b'); // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
