class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				throw new Exception(
					'xx ${name} xxxxx ${foo(a, b)} xxxxxxxxx ${foo(a, b)} xxx, xx/xxxxx ${name} $c, xxxxx, xxxxxxxxxxxxxx xxxxxxx ${name}\n'
				);
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
