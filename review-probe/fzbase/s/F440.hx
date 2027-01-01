class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m: String = cond
			? '${foo(a, b)}/$name/$name xxxxx, xxxxxxx xxxxxxx\nxxxxxxxxxxxxxx/xxxxxxxxx xxxxxxxxx, xxxxxxxxxxxxxx $c\n$name/xx\n'
				+ 'xxxxxxxxx/xxxxxxxxxxxxxx xxxxxxxxxxxxxx\nxxxxxxxxx xxxxxxxxx '
				+ bar('a', 'b')
			: 'other'; // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
