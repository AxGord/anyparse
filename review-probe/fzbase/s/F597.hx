class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				g(
					name, a,
					'${name}xx xxxxxxxxxxxxxx xxxxxxx/xx/xxx xxxxx, xxxxxxxxx, $c, xxxxxxxxx xxxxx, xx xxxxxxx, xxx xxxxx, xxxxx\n'
					+ 'xx xxxxx xxxxxxxxxxxxxx xxx xxxxx xxxxxxxxxxxxxx xxxxxxxxxxxxxx xxxxxxx xxxxxxx, $c'
					+ ' xxxxx xxxxx/xx/xxxxxxx, xxxxxxx xxxxxxx, xxxxx xxxxxxxxxxxxxx, ${foo(a, b)} '
				); // why it is as long as it is here
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
