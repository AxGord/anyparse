class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				final m = [
					name => '${name}xx xxxxxxx\nxxxxxxx xxxxxxx ${foo(a, b)} ${foo(a, b)}, $name, $name xxxxxxx xxxxx xxxxxxxxx\n'
						+ 'xx, xxxxx, xxx xxxxxxx xxxxxxx xx xxxxxxx/xx xxxxx xxxxx, xxxxx ${foo(a, b)}'
						+ ' xxxxxxx/xxxxx xxxxxxx, xx/xxx, xxxxxxx xxxxxxx $name $c xxxxxxxxx, xxx xx $name $name '
				];
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
