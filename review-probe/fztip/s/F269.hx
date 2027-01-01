class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m: String = cond
			? 'xxxxx/xxxxxxx, $name\nxxxxxxxxx\nxxx, $c\nxxxxxxxxx, xxxxxxxxxxxxxx\nxxxxxxxxx $c xxxxxxx xxxxxxxxxxxxxx\n$c $c\n'
				+ '${foo(a, b)} '
				+ bar('a', 'b')
			: 'other';
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
