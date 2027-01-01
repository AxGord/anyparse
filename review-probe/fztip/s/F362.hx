class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			[1, 2, 3, 4],
			name,
			'${name} xxxxxxx ${name} ${foo(a, b)} ${name}\n${name}, ${name} xxxxxxx $c, xxxxxxxxxxxxxx\n${foo(a, b)}\n$c ${name}/${foo(a, b)} '
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
