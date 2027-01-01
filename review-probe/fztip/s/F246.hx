class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			[1, 2, 3, 4],
			name,
			'xxxxxxxxx $c\nxxxxxxxxxxxxxx, xxxxxxxxxxxxxx $c/xxx xxxxxxxxx ${foo(a, b)} ${foo(a, b)}\n${foo(a, b)} xxxxx, $c'
			+ ' xx/xxxxxxxxxxxxxx $c $c ${foo(a, b)}/$c ${foo(a, b)}, xxxxx xxx $name $c, xxxxxxxxx xxxxxxxxx/xxxxx xx xxxxxxx ${foo(a, b)}'
			+ ' xxx\n$c xxxxxxx $c ${foo(a, b)} '
		); // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
