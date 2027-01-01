class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m: String = 'xxxxxxx ${foo(a, b)}/${foo(a, b)} xxxxx xxxxxxx\nxxxxxxx\nxxxxxxxxxxxxxx ${foo(a, b)}, xxxxx\nxxxxx\n$c xxxxx ';
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
