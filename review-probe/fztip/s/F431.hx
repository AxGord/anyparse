class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			'$name$c/xxx, xxxxx $c, xxxxxxxxx xxxxx\n$name, xxx xx, xxxxxxxxxxxxxx xxxxx\nxxxxxxx xxxxxxx ${foo(a, b)}/$name ', name, a
		); // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
