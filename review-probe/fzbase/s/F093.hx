class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				g(
					'$name xxx xxxxxxx $name xxxxx, xx xx $c\nxxxxxxx $name $name $name xx, $name, $name xxxxxxx ${foo(a, b)} $c'
					+ ' xx, xxxxxxx xx xxxxxxxxx\n${foo(a, b)}/xxxxx\nxxx, xxxxx xxxxx, '
					+ bar('a', 'b')
					+ 'xx xxxxxxx xx xxxxxxxxx xxxxx xxxxxxxxx xxxxxxxxx xxxxxxx xxxxxxxxx/xxxxxxxxx\n${foo(a, b)}/',
					name, a
				); // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
