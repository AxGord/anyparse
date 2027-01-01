class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				g(
					name, a,
					'${name}xx/xxx, xxxxxxxxxxxxxx/${foo(a, b)} xxxxxxx/${foo(a, b)}/xxx/xxxxx xxxxx, $name\n$c xxxxxxx/xxxxxxxxxxxxxx '
					+ '$name\nxxx $name\n$c xxxxxxxxx/$name xxxxxxxxx $name/xxxxxxxxxxxxxx xxxxx, $c/xxx xxxxxxxxxxxxxx $name'
					+ ' xxxxxxxxxxxxxx xxxxxxxxxxxxxx, xxxxx xxxxxxxxx ${foo(a, b)}/xxxxxxxxx xxxxxxxxxxxxxx, xxxxx xx, $c'
					+ ', xxxxxxxxxxxxxx xxxxxxx xxxxxxx $name xxxxxxxxxxxxxx xxxxxxxxxxxxxx\nxx/xxx $c\n'
				);
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
