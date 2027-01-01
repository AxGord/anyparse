class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond)
			out.add(
				'$c xxxxx xxxxxxxxx\nxxxxxxx xxx xxx $name xxxxxxxxx/${foo(a, b)} $name xxxxxxxxxxxxxx\n'
				+ 'xxxxxxxxx xxxxxxx, xxxxxxxxxxxxxx, $name'
			)
		else
			out.add('b');
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
