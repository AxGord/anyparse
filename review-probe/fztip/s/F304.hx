class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				final m = [
					name => 'xxxxxxxxxxxxxx xxxxxxxxx xx\nxxxxxxx, $name\n$name/xxxxxxxxx ${foo(a, b)}\nxxxxxxxxxxxxxx xxxxxxx xx\n'
						+ 'xxxxxxxxxxxxxx $name, '
				];
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
