class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond)
			out.add(
				'xxxxxxxxxxxxxx ${foo(a, b)} xxxxxxxxxxxxxx\nxx\n${foo(a, b)} $c/xxxxx\nxxxxx, xxxxxxxxx xxxxxxx xxxxxxxxx $c\n'
				+ 'xxxxxxx xx xxx xxxxx\nxx xx xxxxx xxxxxxx, xxxxxxx/$name\n'
				+ 'xxxxxxxxxxxxxx xxxxx xxxxxxxxx/xxxxxxxxxxxxxx xxxxxxx, xxxxxxxxxxxxxx/$name, xxxxxxx $c\n'
			)
		else
			out.add('b'); // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
