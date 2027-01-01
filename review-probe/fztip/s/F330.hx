class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(x -> {
			a1();
			b1();
		}, name, 'xx $c ${name} ${name} $c, xxxxxxx ${foo(a, b)} ${foo(a, b)} ${name}, xxx xxxxxxxxx/xxx, xxx xxxxxxx\nxxxxxxx xxxxxxxxxxxxxx\n');
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
