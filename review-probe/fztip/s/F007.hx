class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				final m = [
					name => 'xxxxxxxxxxxxxx/xxxxxxxxx/xx/xxxxxxxxxxxxxx\nxxxxxxxxxxxxxx $name $name xxxxxxx/xx\n$name, xxxxxxx $name/$name'
						+ ', xx\nxxxxxxxxxxxxxx\nxx/${foo(a, b)}\nxxx\nxxxxxxx xx xxxxx/$name'
				];
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
