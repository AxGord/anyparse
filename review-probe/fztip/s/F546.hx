class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				final m: String = '${foo(a, b)}, xxxxx/xxxxxxxxx, $c ${foo(a, b)}, xx\n${foo(a, b)} $name xxxxxxxxxxxxxx\n$name\n'
					+ 'xxxxxxxxxxxxxx xxxxx ${foo(a, b)} $c, xxxxxxxxx xx $name, $name\n$name\n$name/xx ${foo(a, b)} xxxxxxx, $name'
					+ ' xxxxxxxxx xx xxx ${foo(a, b)} $name xxxxx/$c\nxxx xxxxxxxxx $name xxxxxxxxx $c, ${foo(a, b)}'
					+ ' xxxxx xx xxxxx xxxxxxxxxxxxxx $name $name/xxx $c/xx\nxxxxxxx\n$c\n$name $name ';
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
