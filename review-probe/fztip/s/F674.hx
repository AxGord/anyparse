class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond)
			out.add(
				'xxxxxxxxx/xxxxxxxxxxxxxx xxxxxxxxx/xxx, xxx\nxxxxxxxxx xxxxxxxxxxxxxx, xxxxx\nxxxxxxx, xx\n$name/xxxxxxx, xxxxxxxxx, '
				+ '$name xxxxxxxxxxxxxx '
			)
		else
			out.add('b');
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
