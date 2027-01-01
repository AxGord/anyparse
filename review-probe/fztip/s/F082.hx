class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(x -> {
			a1();
			b1();
		}, name, 'xxxxxxxxx, $name, ${foo(a, b)}\n$c $c, xxx, ${foo(a, b)}, $name xxxxxxxxxxxxxx, $name, ${foo(a, b)}'
		+ ' xxxxxxxxxxxxxx xxxxxxxxx ${foo(a, b)}/'); // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
