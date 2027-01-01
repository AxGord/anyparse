class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			'xxx, xxx xxx/$name xxx\nxxxxxxx xx, xxxxxxx $name\n$name, ${foo(a, b)} $name/xx/xxxxx xxx $name, $c'
			+ ' xxxxxxxxx/xxxxxxxxxxxxxx ',
			name, a
		); // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
