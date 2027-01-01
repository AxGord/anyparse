class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				final m: String = 'xxxxx xxxxxxxxx\nxxx xxx xxxxxxx xx $name\nxxxxxxx, xx xxxxxxxxx/xxxxxxx xxx $c\n${foo(a, b)}'
					+ '/xxxxxxxxxxxxxx/xxxxxxx xx xxx, xxxxxxxxxxxxxx\n'
					+ bar('a', 'b')
					+ '${foo(a, b)} xxxxxxx\nxx xxxxxxxxx xxx/xx, xxxxxxx xxxxxxxxxxxxxx/xxxxxxx, xxx xxxxxxxxxxxxxx\n';
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
