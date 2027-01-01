class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m: String = cond
			? 'xxxxxxx xx/xx xxxxxxxxx xxxxxxxxx\nxxxxxxxxx\nxxxxxxx xxxxxxxxx/' + bar('a', 'b')
			: 'other'; // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
