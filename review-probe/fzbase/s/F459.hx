class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			name, a,
			'${name}xxxxxxxxx, xxxxxxxxxxxxxx ${foo(a, b)}\n$name/xxxxx, $name ${foo(a, b)} xxxxx/xxxxxxx ${foo(a, b)}, xxxxx $name'
			+ '/xxxxxxxxxxxxxx\nxxxxxxxxxxxxxx, ${foo(a, b)}, xxxxx/xxxxxxxxxxxxxx\n'
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
