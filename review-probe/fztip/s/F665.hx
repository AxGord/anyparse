class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				final m: String = '${name}xxxxxxxxx xxxxx xxxxxxxxxxxxxx xxx xxxxx xxxxxxxxxxxxxx xxxxxxxxx xxxxxxx xxxxxxx xxxxx, '
					+ 'xxxxxxxxx, $c\nxxxxxxxxx\n${foo(a, b)}, xxxxxxxxx, xx xxxxx xxxxx, xxx/xxxxxxxxx/$name/xxxxxxx xxx xxx xx xxxxxxxxx '
					+ '$c xxx $name/${foo(a, b)}, xxxxx xxxxxxx xx xxxxxxx ';
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
