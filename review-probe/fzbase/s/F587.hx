class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				g(
					'xx xxx xxxxx/xxxxxxx xx\n$c xx xxxxxxx\n$name $name xxx $name/xxxxxxx, xxxxxxxxxxxxxx ${foo(a, b)} $name xxx\n'
					+ 'xx, xxx ${foo(a, b)} $c, $name/xxx, $c xxxxx xxxxx xxxxxxxxx xxxxx xx/$name xx\n$c'
					+ ', xxxxxxx/xxxxx xxxxxxxxxxxxxx, xxxxxxx\nxxx/xxx xx xxxxxxxxxxxxxx xxxxxxx/$c xxx $c, $name $name xxx, xxx xx\n$name'
					+ ' xxxxxxxxxxxxxx xxxxxxxxx $name/xx xxxxxxx\nxxxxxxxxxxxxxx $name xx xxxxxxx/$name',
					name, a
				);
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
