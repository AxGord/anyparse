class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		throw new Exception(
			'xxxxxxx\nxxx xxxxxxx xxxxxxxxx xxxxxxx xx, xxxxxxxxxxxxxx xxx, xxx xxxxxxxxxxxxxx\n'
				+ 'xxxxxxx xx xx xxxxxxx, xxxxx, xxxxxxxxxxxxxx xxxxxxxxxxxxxx xx/xxxxxxxxxxxxxx xxxxx xxxxx xxxxxxx, $name'
		); // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
