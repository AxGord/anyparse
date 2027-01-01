class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			'xxx xxxxxxx xxxxxxxxxxxxxx/xxxxx xxxxxxx xxxxxxxxxxxxxx xxxxx xxxxxxxxx, xxxxxxxxxxxxxx xxxxx xxxxxxx\nxxx/xx\n$c'
			+ ' xxx, xxxxx/xx, xxxxxxxxx $name xxxxxxxxx xxxxx xxxxxxx xxxxxxx/${foo(a, b)} xxxxx, xx\n'
			+ 'xxxxx xxxxx xxxxxxxxx/xxx xxx, xxxxxxxxxxxxxx, xxxxxxxxxxxxxx xx xxxxxxx xxxxxxx\nxx xxxxxxx xxxxxxx xxx xxxxxxx xx\n'
			+ 'xxx xxxxxxxxxxxxxx xxxxxxx/xx xxxxxxxxx/$name ${foo(a, b)}/xxxxxxx xxx\nxx, xxxxxxx/',
			name, a
		); // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
