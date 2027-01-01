class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		throw new Exception(
			'xxxxx xxxxxxxxx/xxxxxxxxxxxxxx xxx\n$name\nxxx xxx xxxxx\n${foo(a, b)}\nxxxxxxxxx xxxxx, $name'
				+ ' xxxxxxx/xxxxx xxxxxxxxxxxxxx\n'
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
