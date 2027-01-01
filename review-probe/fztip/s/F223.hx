class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				throw new Exception(
					'xxxxxxx, xxx xxxxxxx/xxxxxxxxx xx xx xxx\nxxx xxxxx xxxxxxxxxxxxxx/xx xxxxxxxxxxxxxx/xx xxxxxxxxx xxxxxxxxxxxxxx '
						+ 'xxx\nxxxxxxxxxxxxxx xxxxxxx xx\nxxxxxxx, xxxxxxx, xxx xxxxxxxxxxxxxx/'
						+ bar('a', 'b')
						+ '$c/xxxxx\nxxxxx, xxxxxxx xxx xx xxxxxxx xxxxxxxxxxxxxx xx xxxxxxxxx/xxxxx\n$name xx xx xxxxx\n'
				); // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
