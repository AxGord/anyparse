class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				final m: String = '${foo(a, b)}, xx, xxxxxxxxxxxxxx xxxxx/xxxxx ${name} ${foo(a, b)} ' + name;
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
