class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				g(
					name, a,
					'xx/xxxxxxxxx\n$name xxxxxxxxxxxxxx $name ${foo(a, b)} xxxxx/xxxxxxxxxxxxxx, ${foo(a, b)}, $name $c xx\n'
					+ 'xxxxx xxxxxxxxxxxxxx\nxxxxxxxxx, xxx/$c xxxxxxxxx/xx $c xxxxxxx xxxxx/$name $name ${foo(a, b)}'
					+ '/xxx xxxxxxxxx xxxxxxxxx $name $name, $name xx '
				);
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
