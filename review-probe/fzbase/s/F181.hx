class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				if (cond)
					out.add(
						'xxxxxxxxxxxxxx xxxxxxx/xxxxxxxxx xxxxx xxx, xxxxx xxxxxxx xxxxx/xxxxxxxxx xxxxxxxxxxxxxx/xxx/xx xxxxxxxxxxxxxx, '
						+ 'xxxxxxxxx xx xxxxxxxxx, xxxxxxxxxxxxxx, xxxxx xxxxxxxxxxxxxx\nxxxxxxx $name'
					)
				else
					out.add('b');
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
