class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			[1, 2, 3, 4],
			name,
			'${foo(a, b)}\nxxxxxxxxx xxxxx\nxxxxxxxxx/xx xxxxxxxxx/xxx\nxxxxxxxxx $c\nxxxxx xxxxx\n$c xxxxxxx $name ${foo(a, b)}\n$name'
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
