class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			[1, 2, 3, 4],
			name,
			'${name}xxxxxxx xxxxxxxxx, xx\nxx xxx/xxxxx xxx xxxxxxxxx/xx xxx xxxxxxxxxxxxxx xxxxxxxxx\n'
			+ 'xxx xxx xxxxx xxxxxxxxxxxxxx xxxxx xxx, xxx xxxxxxxxx xx/xxxxxxxxx xx\nxxxxxxxxxxxxxx xxxxx\nxx xxxxx '
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
