class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				final m = [
					name => 'xxxxxxx xxxxxxxxxxxxxx/$c xxxxx xxxxxxxxxxxxxx/$name\nxxxxxxxxxxxxxx $name xxxxxxx xxxxxxxxx\n${foo(a, b)}'
						+ ' xxxxxxxxx\n${foo(a, b)}/xxx ${foo(a, b)}/xxxxxxxxx xx\nxxxxxxxxxxxxxx xxx\nxxxxxxxxxxxxxx xxxxx\n$name'
						+ ', xxxxxxxxx xxx $name\nxx $name, $name/'
				];
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
