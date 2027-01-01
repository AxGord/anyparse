class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			name, a,
			'xxx/${name} xxxxxxx, xxxxxxxxxxxxxx/xxxxxxxxx, ${foo(a, b)}/xxxxxxxxx/${foo(a, b)}/$c xxxxxxxxxxxxxx/xxxxxxx\n'
			+ bar('a', 'b')
			+ '${foo(a, b)} xxxxxxxxxxxxxx ${name} xxxxx\nxx xxxxx xxxxxxxxx, $c\nxxxxxxx xxxxxxxxx, xxxxx, '
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
