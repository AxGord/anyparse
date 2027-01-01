class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			[1, 2, 3, 4],
			name,
			'${foo(a, b)} $name ${foo(a, b)} $name xxxxx, ${foo(a, b)}/xxxxxxxxx ${foo(a, b)} ${foo(a, b)}'
			+ ', xxxxxxx xxxxxxx, xxxxxxxxxxxxxx '
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
