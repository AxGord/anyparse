class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m: String = cond
			? 'xxxxxxxxxxxxxx\nxxx\nxx xxxxx\nxxxxxxx/$c\nxxx xxxxxxx xxxxxxxxx xx\nxxx\n'
				+ 'xx/xxx xxx xxxxxxxxx xxxxxxxxx/xxxxxxxxx xxxxxxx\nxxx\n'
			: 'other';
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
