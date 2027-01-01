class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				throw new Exception(
					'xxxxx\nxxx, xxxxxxxxxxxxxx\nxxxxx\nxxxxxxxxx/xxxxxxxxxxxxxx ${foo(a, b)} $c\n${foo(a, b)}'
						+ '/xxxxxxxxxxxxxx xxxxx xxx xxxxxxx, xxx xxxxxxxxxxxxxx xxx/xx xxxxxxx ${foo(a, b)} xx xxx xxx xx/$name xxxxxxxxx '
						+ '$c xxxxxxxxxxxxxx xx xxx xxxxxxxxx/xxxxxxx xxxxx xxxxxxx\n'
				);
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
