class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				g(
					'$c/xx/xxxxx/$name xx xx/xxx xxxxxxxxx $c $c/xxxxx $c\n$c/$c, $c, xxxxxxxxxxxxxx xx\nxxxxx xxxxx $c xxx\n${foo(a, b)}'
					+ ' xx/${foo(a, b)}/$name ',
					name, a
				); // why it is as long as it is here
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
