class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				final m: String =
					'${name}, xxxxxxxxx/xx/xxxxxxxxx ${name} xxx xx xxx ${name} ${foo(a, b)} xx/xxxxxxxxxxxxxx xxxxxxxxx/xxxxxxxxx\n';
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
