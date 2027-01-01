class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(x -> {
			a1();
			b1();
		}, name, 'xxxxxxx, $name ${foo(a, b)}\nxxxxxxxxx\nxxx\nxxxxx $c $c xxxxx\nxxxxxxx\n$c ${foo(a, b)}, ${foo(a, b)}'
		+ ' xxxxxxx/xxxxxxxxx, $name\n$name, $c xxx xxxxx $name\nxx $name $name ');
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
