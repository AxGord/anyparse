class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				final m: String = cond
					? 'xxx xxxxxxxxxxxxxx $name xxxxxxxxxxxxxx xxx, xx $c, xxxxxxx xxxxxxxxx/xxxxxxxxxxxxxx $name ${foo(a, b)}'
						+ ' xxx xxxxxxxxx, ${foo(a, b)} '
						+ bar('a', 'b')
						+ 'xx xxxxx $name\nxxxxxxxxx/xxxxxxxxxxxxxx xxxxxxxxxxxxxx/xxxxxxxxx/xxx xxxxx xx\nxxxxxxxxx '
					: 'other'; // why it is as long as it is here
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
