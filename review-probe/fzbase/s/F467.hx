class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				if (cond)
					out.add(
						'xxxxxxxxxxxxxx xxxxxxxxxxxxxx ${foo(a, b)} xxxxx\nxxxxxxxxxxxxxx $name xx xxxxxxxxxxxxxx xxxxxxx xxxxxxxxx\n'
						+ 'xxxxx, $name xx xx xx xxx, xxxxx xxxxxxxxx/xxxxxxxxx xx xxxxxxxxxxxxxx\n'
						+ bar('a', 'b')
						+ 'xxx xxx, xxxxxxxxx, $name xx\nxxxxxxxxxxxxxx xx/xxx\nxx\nxxx\nxxxxxxxxxxxxxx\nxxxxx/xxxxxxxxxxxxxx/'
					)
				else
					out.add('b');
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
