class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				g(
					name, a,
					'xxx xx\nxxx/xxxxx xxxxxxxxx xxxxxxxxx xxxxxxxxx xxxxxxxxx xxxxx xxxxxxx xxxxxxx xxx xxxxxxxxxxxxxx xxxxx\nxx, xxx\n'
					+ 'xxxxxxx/xxxxxxx, xxxxx xxxxx\n'
					+ bar('a', 'b')
					+ 'xx xxxxxxxxx/$name xx ${foo(a, b)} xxxxxxxxxxxxxx $name, $name, xx/xx\nxxxxxxx xxxxxxx\n'
				); // why it is as long as it is here
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
