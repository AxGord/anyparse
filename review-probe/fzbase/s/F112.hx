class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			'xxx xxx, xxx xx, xxxxxxx/xx/xxxxxxxxx/xx, xx xxxxx/xxxxxxxxx xxxxxxxxxxxxxx/xxxxx xxxxxxxxxxxxxx/xx xxxxxxxxxxxxxx xxxxxxx '
			+ 'xx xxxxxxxxxxxxxx, $name',
			name, a
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
