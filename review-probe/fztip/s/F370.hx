class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			[1, 2, 3, 4],
			name,
			'xxxxxxx xxx xxx xxx xxxxxxx, xxxxxxxxx xxxxxxxxx\n${foo(a, b)} xxxxx\nxx $name\nxxxxx $name $c, xxxxxxx, xxxxxxxxxxxxxx/'
			+ '${foo(a, b)} xxxxx $name xx xxxxxxxxx xxxxxxxxx ${foo(a, b)} xx, xxxxxxxxxxxxxx xx $name xxxxxxx, $c $name $c, ${foo(a, b)}'
			+ '/xxxxxxx/'
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
