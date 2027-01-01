class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				final m: String = '$c ${foo(a, b)} ${foo(a, b)} ${foo(a, b)} xxx\nxxx $name xxxxx\n$name $c/xxx $c xxxxxxx ${foo(a, b)} '
					+ '$name xxxxxxxxxxxxxx $c, $c\nxxxxx $c\nxxxxx xxxxx ${foo(a, b)} ${foo(a, b)} ${foo(a, b)} xx xx/$c $name $c/$name'
					+ ', xxxxxxxxx xxxxxxxxxxxxxx xxx xxxxxxxxx $name';
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
