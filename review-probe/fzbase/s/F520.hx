class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				final m: String = cond
					? 'xx xxxxx xxxxx xxxxxxxxxxxxxx xxxxx\nxxx/xxxxxxxxx/xxxxx, xxx, xxx\nxxxxxxxxx xx, xx\nxxxxxxxxxxxxxx\nxxxxxxxxx '
						+ '$name xx, xxx/xx $c xx xx xxxxxxxxx xxxxx/xxxxxxxxx/xxx xxxxxxxxx '
					: 'other';
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
