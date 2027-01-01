class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m: String = 'xx xxxxxxxxxxxxxx xxxxxxxxx, ${foo(a, b)} xxxxxxxxxxxxxx/${name}, '; // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
