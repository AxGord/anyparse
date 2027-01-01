class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			[1, 2, 3, 4],
			name,
			'$name xxx xxxxx xxxxx ${foo(a, b)} xx, xxxxxxxxx/$name xxxxxxxxxxxxxx/xxxxxxxxx\nxx xxxxxxx $name'
			+ ' xxxxx/xxxxxxxxx, xxxxxxxxxxxxxx, xxxxxxx/xx xxxxx xx/xxx/xxxxxxxxx\nxxxxx xxxxxxx, xxxxxxx, xx $name/$name'
			+ ' xxxxxxxxx xxxxxxxxxxxxxx xxx, xxxxxxx xxxxxxx $name/xxxxxxxxxxxxxx\nxxxxxxxxx xxx xxxxxxxxxxxxxx $name xxxxxxxxx, $name '
			+ '${foo(a, b)}/xxx xxxxxxxxxxxxxx/xxxxxxxxx $c, xxxxxxxxx, xxxxx '
		); // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
