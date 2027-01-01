class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				throw new Exception('$c xxxxxxx $c\nxxxxxxxxx ${foo(a, b)} ${foo(a, b)}\nxx\n${name} ');
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
