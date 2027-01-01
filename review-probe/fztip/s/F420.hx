class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			[1, 2, 3, 4],
			name,
			'xx $name, xxxxxxxxx\nxxxxx xxxxxxxxx ${foo(a, b)}\nxxxxxxxxx, xxxxxxx xxx\nxxxxxxx/xxxxxxxxxxxxxx\n'
			+ 'xxxxxxx xxxxxxxxxxxxxx xxxxxxxxx $c $name xxxxxxx, xxxxxxxxxxxxxx, xxx xxx xxxxxxx ${foo(a, b)}, xxxxx, xx $c\n$name'
			+ ' xxxxxxxxx xxx ${foo(a, b)}/xxxxxxxxx $c\n'
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
