class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				final m: String = cond
					? '$name ${foo(a, b)}/xxx\nxxxxxxxxx xxxxx ${foo(a, b)}/${foo(a, b)} xx $c xxxxxxxxxxxxxx\nxxxxx ${foo(a, b)}, $name'
						+ ' xxxxx/xxxxxxxxx, xxxxx xxxxxxxxx $c xxx xxxxx\nxx $name xxxxxxx $c $c ${foo(a, b)}\nxxxxx/xxx xxxxxxx, $name'
						+ ', xxxxxxx, $name ${foo(a, b)} xxxxx, xxxxxxxxx ${foo(a, b)} xxxxx\nxx xxxxxxxxx xxxxx xxxxxxxxxxxxxx xxxxxxx, '
						+ '${foo(a, b)}, $name xxxxx, ${foo(a, b)} xxxxxxxxxxxxxx $name, $name'
					: 'other';
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
