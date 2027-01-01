class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			'xxx xxxxxxx xxxxxxxxx/xxxxx, xxxxxxx/xxxxxxxxx xxx xxxxxxxxx xx xxx xxxxxxx xxxxxxxxxxxxxx xxxxxxx xx xxxxx xxx xx xxxxx '
			+ 'xxxxxxxxx xxxxxxxxxxxxxx, xxxxxxx\nxxxxxxxxxxxxxx xxxxxxxxxxxxxx $name',
			name, a
		); // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
