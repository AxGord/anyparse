class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				final m: String = cond
					? '$c\nxxxxx $name/$c/${foo(a, b)}\nxxxxxxxxxxxxxx, xx xxx xxxxxxx xxxxxxxxxxxxxx\nxxx/xxxxxxxxxxxxxx\n${foo(a, b)}'
						+ '/xxxxx\nxxxxxxxxx\n$c, $c $name xxxxx, xxx xx/xxxxx ${foo(a, b)} '
					: 'other'; // why it is as long as it is here
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
