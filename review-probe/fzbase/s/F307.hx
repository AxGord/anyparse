class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				if (cond)
					out.add(
						'xxx/xxxxxxxxx xxxxx xxxxxxxxx xxxxx xxxxxxxxxxxxxx/xxxxxxx, xxxxxxxxxxxxxx xxx/xxxxxxxxx\nxxxxx xxx\nxxxxx\n'
						+ 'xxxxxxxxxxxxxx xxxxxxxxx xxxxxxxxx xxxxxxxxxxxxxx xxx xxxxxxx xxxxxxx xx xx\nxxxxxxx xxxxxxx, xxxxxxxxxxxxxx, '
						+ 'xxxxxxx xxxxxxxxx\nxxxxx xxxxxxxxxxxxxx xxx xxxxxxxxx/xx\nxxx xxx, xxxxxxxxxxxxxx xxxxxxxxxxxxxx, '
						+ 'xxxxxxxxx/xxxxxxxxxxxxxx\nxxx/xxxxxxxxx xxxxxxx\nxxxxx\nxxxxxxxxxxxxxx, xxxxxxxxx\nxxxxxxx, $name'
					)
				else
					out.add('b');
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
