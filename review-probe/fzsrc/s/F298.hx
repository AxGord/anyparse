class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				g('${name} ${foo(a, b)} xxx\nxx, ${foo(a, b)}/${name} xxx xxxxxxx\n', name, a);
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
