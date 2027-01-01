class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(x -> {
			a1();
			b1();
		}, name, 'xxxxxxx xxxxxxx xxxxx/xxxxxxxxxxxxxx ${foo(a, b)}/xx xxxxxxxxxxxxxx ' + bar('a', 'b'));
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
