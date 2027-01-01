class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond)
			out.add(
				'$name, $name, xxxxxxxxxxxxxx/xxxxxxx ${foo(a, b)} $name/xxxxx ${foo(a, b)}'
				+ '/xxxxxxxxxxxxxx/xxxxxxxxxxxxxx xxxxxxxxxxxxxx\n'
			)
		else
			out.add('b'); // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
