class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		throw new Exception(
			'xxxxxxx xxxxxxx xxx xxxxxxxxx, xxx, xxxxxxxxxxxxxx xxxxxxx xxxxxxxxxxxxxx xx\n'
				+ 'xxx, xxxxxxx/xxxxx xxxxx xxxxxxxxxxxxxx xxxxxxxxx, '
				+ bar('a', 'b')
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
