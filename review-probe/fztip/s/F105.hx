class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				g(
					'$c xxxxx $name xxxxxxx xxxxx xxxxxxx xxxxxxxxx xxxxxxx/xxx, xxxxx ${foo(a, b)}/xxxxxxxxxxxxxx xx ${foo(a, b)}, $name'
					+ '\nxxxxxxx xxxxx xx xx xxxxxxxxxxxxxx, xxxxxxxxxxxxxx xx, xxxxxxxxxxxxxx xx, xxxxxxx, xxxxx xxxxxxx, xx $c xxx $c\n'
					+ 'xxxxxxxxx $c xx xx, xx xxxxxxxxxxxxxx/$name\n$c/xxx/xxx, xxxxxxx xxx xxxxxxxxxxxxxx xxxxxxxxx, xxxxxxxxx $c xxxxx $c'
					+ ' xx xxxxxxxxxxxxxx\nxxx/xxxxxxxxxxxxxx\nxxxxxxxxx\n',
					name, a
				); // why it is as long as it is here
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
