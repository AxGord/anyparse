class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				final m: String = cond
					? '${foo(a, b)}, xxx/$name/xxxxxxxxxxxxxx\nxxxxxxxxxxxxxx xx xxxxxxxxxxxxxx/${foo(a, b)} xxx $c ${foo(a, b)} $name'
						+ ', xxxxx $name/xxxxxxxxxxxxxx/$name\nxxxxx $name $c xxxxx $name '
						+ bar('a', 'b')
					: 'other';
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
