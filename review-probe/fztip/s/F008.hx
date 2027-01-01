class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			'${name}xxxxxxxxxxxxxx xxx xxxxxxx xx\nxxxxxxx xxxxx xx, xx $name $name, xxxxxxx xxx xxx\nxxxxx xxxxxxxxxxxxxx, xx\n'
			+ 'xxxxxxx xxx xxxxxxxxxxxxxx ',
			name, a
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
