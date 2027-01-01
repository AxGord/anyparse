class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		throw new Exception(
			'xxxxxxx xxxxxxxxxxxxxx xx xx xxxxxxxxxxxxxx\nxxxxxxxxx/xxxxx xx\n'
				+ 'xxxxxxx xx xxxxxxxxx, xxxxxxxxx xxxxxxxxx xxxxx, xxxxx, xxxxxxx xxxxxxxxx xxx, xxxxxxx xxxxxxxxx xxx xxxxxxx xxxxxxx/'
				+ name
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
