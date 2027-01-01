class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		throw new Exception(
			'xxxxxxx\nxxxxxxxxxxxxxx/xx xx xxxxx\nxxxxxxxxx\n'
				+ 'xxxxxxxxx, xxxxx, xxxxxxxxx xxxxxxxxxxxxxx xxxxxxxxx, xxxxx, xxxxxxxxx xxxxxxxxxxxxxx\nxxxxxxxxx $name'
		); // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
