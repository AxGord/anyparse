class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				final m: String = cond
					? 'xxx xxx xxxxxxxxx/xxx xxxxx xx xx\nxxxxxxxxxxxxxx xxxxx xxx xxxxx xx xxx xxxxx xx xxxxx, xx/xxxxxxxxx xxxxxxx xxx '
						+ 'xxx/xxx\nxxxxxxxxx xxxxxxxxx\nxxxxx xxxxxxxxx\nxxx, xx xxxxxxxxx xx, '
					: 'other';
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
