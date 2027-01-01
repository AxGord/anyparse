class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				throw new Exception(
					'xxxxx $name, $name/$c xxxxxxx xxxxx/$name/${foo(a, b)}/xxxxxxxxx xxx ${foo(a, b)}, xx/$name ${foo(a, b)} $name xxx '
						+ '$name\n$c xxx '
						+ bar('a', 'b')
						+ '${foo(a, b)}, xxxxx\nxxx, xxxxx\nxxxxxxxxx, xx xxx, xxxxxxxxxxxxxx xxxxx\nxxxxx xx $name\n'
				);
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
