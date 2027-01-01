class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				throw new Exception(
					'xxxxxxxxx xxxxxxxxx xxx\n${foo(a, b)} xxx $c xxxxxxx/xxxxx/$c/${foo(a, b)} xxx xxxxx/$name xx/xx ${foo(a, b)} $name '
						+ '$name xxxxx/$c\nxxxxxxxxxxxxxx xxxxxxxxxxxxxx, $c xx $name\nxxxxxxxxxxxxxx/${foo(a, b)} $c\nxx xxxxx $c'
						+ '/xxxxxxxxxxxxxx xxxxxxxxxxxxxx, xxx xxx $c $c xxxxxxxxx xx xxx, $name $c/xxxxxxx\n$name/$name\n$name $c'
						+ ', xxx xxxxxxxxx/xxxxxxx\nxxx xxxxx xx, xxxxxxxxx/xxxxxxxxxxxxxx, '
				);
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
