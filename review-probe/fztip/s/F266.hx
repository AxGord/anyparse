class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		throw new Exception(
			'xxxxxxx xx xxxxx xxxxxxx xxxxx/xxxxxxxxxxxxxx xxxxxxx\nxxx xxxxxxxxxxxxxx xx/xxxxxxxxxxxxxx\n'
				+ 'xxxxx xxx xxxxxxxxx, xxxxxxxxxxxxxx/xxxxxxxxxxxxxx, xxxxxxxxx xxxxxxx xxx, xx, xx\nxxxxxxx xxxxxxxxx\n'
				+ 'xxxxxxx/xxxxxxxxxxxxxx xxx\nxxxxxxxxx\nxxx/xxxxxxx xxxxx xxxxxxx '
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
