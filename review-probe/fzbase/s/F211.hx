class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		throw new Exception(
			'xx\nxxxxxxxxx xxxxxxxxxxxxxx xxxxxxxxx xxxxxxxxx xx\nxxxxxxx\n'
				+ 'xx xxxxxxxxx xxxxxxxxx/xxxxxxx xxx xxxxxxxxx xxxxx xxxxxxxxx xx xxxxxxx\nxxxxx/xxxxxxx, xxxxxxxxx xxx xxxxxxx xxxxxxxxx '
				+ 'xxxxxxx xxxxx xxxxxxxxxxxxxx\nxxxxxxxxx xxx\nxxxxxxxxx xxxxx xxx xxxxx, xxxxxxxxxxxxxx\n'
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
