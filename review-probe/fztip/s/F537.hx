class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			name, a,
			'xxxxxxx/xx $name xxxxxxxxxxxxxx xxxxxxxxxxxxxx xxxxx/xxxxx/xxx xx xxxxxxx\n${foo(a, b)}'
			+ ' xx xxx xxxxxxxxxxxxxx xxxxxxx xxxxxxxxxxxxxx '
		); // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
