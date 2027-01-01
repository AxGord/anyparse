class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				if (cond)
					out.add(
						'xx xx xxx xxxxxxxxxxxxxx/xxxxxxxxxxxxxx/xx xx, xxx xxxxxxx xxxxxxxxx xxx xxxxxxxxxxxxxx xxxxxxx xx xx/xxx, '
						+ 'xxxxxxxxx/xxx xxxxx\nxxx/xxxxxxxxx xxxxxxx xxxxxxxxxxxxxx, xxxxxxxxxxxxxx, '
						+ bar('a', 'b')
						+ 'xx xxx xxxxxxxxxxxxxx xxxxx, $c xxxxx $name xxxxxxxxx xx\n$name\nxxx xxxxxxxxx, xxx xxxxxxx\n'
					)
				else
					out.add('b');
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
