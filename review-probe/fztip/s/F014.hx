class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				final m = [
					name => '$c ${foo(a, b)}\nxxxxxxxxxxxxxx $name $name\nxxxxxxx/${foo(a, b)} xxx $name/xxxxx/xxx, ${foo(a, b)}/$c'
						+ ' xxxxxxxxx xxxxxxx/$name $name xxxxxxxxx $name xx xxx xxxxxxxxxxxxxx $name xxxxxxxxx\n${foo(a, b)}'
						+ ', xxxxxxxxxxxxxx/$name/${foo(a, b)} xxxxx xxx '
						+ bar('a', 'b')
				];
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
