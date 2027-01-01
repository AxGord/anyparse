class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m: String = 'xxxxxxxxx $c ${foo(a, b)} xxxxxxxxx xxxxxxxxxxxxxx/xxxxxxxxxxxxxx ';
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
