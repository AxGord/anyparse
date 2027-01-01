class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				final m = [
					name => 'xxxxxxx xx/xxx xx\nxx xxxxxxxxx xxxxx, xxxxxxxxxxxxxx xxxxxxx\nxx xxxxx xxx xx xxxxxxx/xx $c\n'
						+ 'xxx xxxxxxx, xx, '
						+ bar('a', 'b')
						+ 'xx xxxxx\nxxxxxxx ${foo(a, b)} $c xxxxxxx/xxx xxxxxxx $name xxxxx xxxxxxxxx xx/xxxxxxxxxxxxxx, '
				];
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
