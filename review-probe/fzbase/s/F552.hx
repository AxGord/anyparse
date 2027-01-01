class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			'${name}xxx xxxxxxx\nxxxxxxxxxxxxxx, xxxxxxx\nxxxxxxx, xxxxxxxxx, xx xxx/xxxxxxxxxxxxxx xxxxx xxxxxxxxx\nxx\n'
			+ 'xxxxxxxxxxxxxx, xxxxxxxxx xxxxxxx xx/xxxxxxxxx, ',
			name, a
		); // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
