class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				final m: String = cond
					? 'xxxxxxxxxxxxxx xx $name, xxxxxxxxxxxxxx\nxxxxxxxxxxxxxx xxxxx, xxxxxxxxx xxxxxxx ${foo(a, b)}'
						+ '/xxxxxxxxxxxxxx/xxxxx, xxxxx/xxxxxxxxxxxxxx/$name $name'
					: 'other';
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
