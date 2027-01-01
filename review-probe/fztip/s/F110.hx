class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(x -> {
			a1();
			b1();
		}, name, '$name\nxxxxxxx ${foo(a, b)}, xxxxx $name ${foo(a, b)}/xxxxxxx\nxxxxxxxxx xxxxxxxxxxxxxx xxxxxxxxx\nxxxxx ${foo(a, b)}, '
		+ '$name/$name'); // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
