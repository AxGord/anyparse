class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				throw new Exception(
					'${foo(a, b)}/xxxxxxx ${foo(a, b)} ${foo(a, b)} xxxxxxxxxxxxxx $name $name $c, ${foo(a, b)}/xxxxxxxxxxxxxx $name\n'
						+ 'xxxxxxx xxxxxxxxxxxxxx xxxxx, xxx xxxxxxxxx/xxx, xxxxxxx/xxx\n$name xxxxxxxxxxxxxx, xxxxxxxxxxxxxx\n$name'
						+ ' xxxxxxx/xx xx xxxxxxxxx\nxxxxxxx, '
				);
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
