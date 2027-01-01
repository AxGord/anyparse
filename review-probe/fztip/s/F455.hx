class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				final m: String = '${name}xxxxxxxxxxxxxx $name, xxx\nxxx xxxxxxxxxxxxxx xxxxxxxxx, xxxxx/xxx ${foo(a, b)}'
					+ ' xxxxxxxxxxxxxx xx $name xxxxxxxxxxxxxx\nxxx $c\nxxxxx/$name, xxxxxxxxxxxxxx xxxxxxxxx, xxx\nxxxxxxx ';
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
