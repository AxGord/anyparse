class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				g(
					'xxxxxxxxx xx\nxxxxx/xx xx xxxxxxx\nxxxxxxx\n'
					+ 'xxxxx xxxxxxxxxxxxxx, xxxxxxxxx, xx/xxxxx xxxxxxxxx xxx xx xxx/xxxxxxxxxxxxxx '
					+ bar('a', 'b')
					+ 'xxx xxxxxxx\nxxxxxxxxxxxxxx xxxxxxxxxxxxxx/xxxxxxx, xxxxxxxxxxxxxx xxxxx xxxxxxxxxxxxxx xxxxxxxxx, ',
					name, a
				);
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
