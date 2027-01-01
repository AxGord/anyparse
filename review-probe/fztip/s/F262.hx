class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				g(
					'xxxxxxx xxx xxxxxxx xx xxxxx $name xxxxxxxxx xxxxx $name $c xxxxxxx\n$c xxxxxxx $c, xxxxxxxxxxxxxx xxx xxxxxxxxx\n'
					+ 'xxxxxxx, xxx ${foo(a, b)} xxxxxxxxxxxxxx\n${foo(a, b)}/xxxxxxx/xxxxxxxxx\nxxxxxxx, $c'
					+ ' xxxxxxxxx/xxxxxxxxx, xxxxxxxxx, xxxxx, xxxxxxxxx xxxxxxx/${foo(a, b)}, $name/xxxxxxx $c'
					+ ' xxxxx xxxxxxx xxxxxxxxx, xx/$name\nxx, xxx\n$name, $name ${foo(a, b)} xxxxxxxxxxxxxx/xx, ${foo(a, b)}\n',
					name, a
				);
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
