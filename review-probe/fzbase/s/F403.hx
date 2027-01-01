class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m: String =
			'xxxxx xxx xx\nxxxxxxxxx xxx/${foo(a, b)} xxxxx xxxxxxxxx xxxxxxxxxxxxxx/xx xxxxxxxxx\nxx, xxxxx ${foo(a, b)} xx '; // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
