class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			name, a,
			'${foo(a, b)} xx, xxxxxxxxxxxxxx $name/xxxxxxxxx xxxxxxx/${foo(a, b)}/xx, xxxxx/$name xxx $name'
			+ ' xxxxxxxxxxxxxx/xxxxxxx/xxxxx\nxx xxxxxxxxxxxxxx/$name\n$name ${foo(a, b)}, '
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
