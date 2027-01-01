class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		throw new Exception(
			'xxx xxxxxxxxx xxxxxxx\nxxxxx xx xx xxxxxxxxxxxxxx xxxxxxxxxxxxxx '
				+ bar('a', 'b')
				+ 'xxx, xxxxxxxxx/${name} xxxxxxx xx xx/xx, $c/xxxxxxx/xxxxxxxxx xxxxxxx, xx xxx xxxxxxx xxxxxxxxx '
		); // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
