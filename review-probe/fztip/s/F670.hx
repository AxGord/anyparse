class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				final m: String = '$c $c xxxxx ${foo(a, b)}/xxxxxxxxx xxxxxxxxx/xxxxx $name, xxxxxxxxx, xxxxxxxxxxxxxx xxxxxxxxx\n$name'
					+ ', xxxxxxxxxxxxxx $name';
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
