class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		throw new Exception(
			'xx xxxxxxx xxxxxxxxx/xxxxxxxxxxxxxx xxxxxxxxxxxxxx/xxxxxxx xxxxx xx xxxxxxxxx xxxxxxxxx/xxx/xxxxxxxxx xxxxxxxxx, xxxxxxxxx '
				+ 'xxxxxxxxxxxxxx xxxxxxxxxxxxxx, '
				+ bar('a', 'b')
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
