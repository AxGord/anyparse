class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m: String = cond
			? 'xxxxx, xxxxxxxxx xxxxx $c xxxxxxxxxxxxxx xxxxxxx, xxxxxxx xxx xx xxx\nxx xxxxxxxxx/xxx xxxxx xxxxxxxxx xxxxxxxxxxxxxx $c'
				+ '/xx\n$name/xxxxxxxxx xxxxxxxxx\nxxx $name/xxxxx xxxxxxxxxxxxxx\n'
			: 'other';
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
