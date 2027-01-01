class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				if (cond)
					out.add(
						'${foo(a, b)} xxxxxxx/xxxxx xxxxxxx xxxxxxxxxxxxxx\nxxxxx xxxxx\nxx $name xxxxx/xxxxxxxxx xxxxxxx ${foo(a, b)}\n'
						+ 'xxx xxxxxxxxxxxxxx, $c xxx xxxxxxxxxxxxxx, xxxxx/xx/xxxxxxx xxxxxxxxxxxxxx/'
					)
				else
					out.add('b');
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
