class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				final m: String = 'xxx xxxxx xxxxxxxxx xxx, $c xxxxx\nxxxxx xx $name\n$name $name, ${foo(a, b)}'
					+ ' xx xxxxxxxxx xxx xxx, xxxxxxxxx/xxxxxxxxxxxxxx xxxxxxxxx/'
					+ bar('a', 'b');
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
