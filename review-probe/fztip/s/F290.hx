class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(x -> {
			a1();
			b1();
		}, name, '${name}xx xxx/xxx xxxxxxxxxxxxxx, xxx xxxxxxxxxxxxxx\nxxxxxxxxxxxxxx xxx, xxx xxx xxxxxxxxxxxxxx, xxxxxxxxx\nxxxxxxx\n'
		+ 'xxx xxxxx xxxxxxxxxxxxxx xxxxxxxxxxxxxx xxxxxxxxx\nxxxxxxxxx, xxxxxxx xxxxxxxxx '
		+ 'xxxxxxxxxxxxxx xxxxxxx xxxxxxxxx xxxxx xxxxx xx xx/xxx xxx xxx xxxxx '); // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
