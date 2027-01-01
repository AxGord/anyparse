class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				items.push({
					name: name,
					doc: '$name xxxxxxxxx xxx xxxxxxxxxxxxxx $name\nxxxxxxxxx/xx\nxxxxxxxxxxxxxx xxxxxxxxxxxxxx xxxxxxxxx, $c'
					+ ' xxx xxxxx xxx, $name xxxxxxxxxxxxxx, xx xxxxxxxxxxxxxx xxxxxxxxxxxxxx\nxxx $c, xxxxxxxxxxxxxx ${foo(a, b)}'
					+ ' xxxxxxxxx xxxxxxx xxxxxxx xxxxxxxxxxxxxx xx, xxxxx ',
					type: macro : Int
				});
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
