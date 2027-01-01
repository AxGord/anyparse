class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(x -> {
			a1();
			b1();
		}, name, 'xxxxx xxxxxxxxxxxxxx\nxxxxx xx, ${name} $c, xxxxxxxxx\nxxxxxxxxx ${name} xx\n$c ${name} xxx ${foo(a, b)}/xx, xxxxxxx\n'
		+ bar('a', 'b'));
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
