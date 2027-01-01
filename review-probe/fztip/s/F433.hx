class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				if (cond)
					out.add(
						'xxxxxxxxx xx xxxxxxxxx xxx xxxxxxx xxxxxxxxxxxxxx, xxxxxxxxxxxxxx xxxxxxx xx/xxxxxxx xxxxxxxxxxxxxx/xxx\n'
						+ 'xxxxxxxxxxxxxx '
						+ bar('a', 'b')
						+ 'xx\n${foo(a, b)}/xxxxxxx\n$name xxxxxxx/xxxxxxx, xxxxxxx xxxxxxxxx, xxxxx xxxxxxx xxxxx/'
					)
				else
					out.add('b');
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
