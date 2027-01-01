class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m: String =
			'xxxxxxxxxxxxxx xxx xxxxxxxxxxxxxx, xxxxxxx\nxxx ${foo(a, b)} ${name}, xxxxxxx xxxxxxxxx\n$c ${name} xxxxxxx, xxx ${name} ${name} ';
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
