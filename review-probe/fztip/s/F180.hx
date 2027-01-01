class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m = [
			name => 'xxxxx xxxxxxx xx xxxxxxx xxxxxxx/xxxxxxxxx xxxxx xxxxx xxxxxxxxxxxxxx xxxxx\nxx/xxxxxxx xxx xx xx, xxxxxxxxx xx '
				+ bar('a', 'b')
				+ 'xxxxxxxxx xx ${name} xxxxxxxxx xxxxxxxxx/xxxxx ${name}, xxxxxxxxxxxxxx/xxxxxxx xxxxxxxxxxxxxx '
		]; // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
