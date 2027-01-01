class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			'${foo(a, b)} xxx ${foo(a, b)} ${foo(a, b)}\nxxxxx\nxxxxxxx\n$name', name, a
		); // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
