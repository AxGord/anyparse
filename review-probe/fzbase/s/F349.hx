class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m: String = cond
			? 'xxxxxxx, xxxxxxx xxxxxxxxx, xx/xx/xx\nxxxxx xx\nxx, xxxxx, xxxxxxxxx/xxxxxxx xxxxxxxxx xxx, $name/xxxxxxxxxxxxxx $name'
				+ ' xxxxxxx, xxx xxxxxxxxx/xxxxxxxxx xxxxxxxxxxxxxx/xxxxxxxxx xxxxxxxxx xx xxxxxxx\nxxx xxxxxxxxx\nxx, xxxxx\n${foo(a, b)} '
				+ '$name xxxxxxxxxxxxxx $name'
			: 'other'; // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
