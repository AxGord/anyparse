class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			name, a,
			'xx ${foo(a, b)} xxx $name xxxxx\n$c xxxxxxxxxxxxxx/xxx xxxxx/xxx ${foo(a, b)}/xx, xxx xxxxxxxxxxxxxx xxx $name xxx $name '
			+ '$name xxxxx\n$name'
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
