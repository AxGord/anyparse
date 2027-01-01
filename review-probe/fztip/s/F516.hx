class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m: String = cond
			? '$c xxx xxx xxxxxxxxxxxxxx\nxxxxxxx\nxxx $c xxxxxxx ${foo(a, b)} xx $name/xxxxxxx xx ${foo(a, b)}\nxxx\n$name'
				+ ' xxxxxxxxxxxxxx\n'
			: 'other';
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
