class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond)
			out.add(
				'xxxxxxx, $name\nxxx\nxxxxxxx xxxxxxxxxxxxxx xxx xxxxxxxxxxxxxx xxx/xxx, xxxxxxxxx xxxxxxxxxxxxxx, xxxxx\n${foo(a, b)}'
				+ ', xxxxx, '
			)
		else
			out.add('b');
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
