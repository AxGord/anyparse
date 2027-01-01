class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m: String = 'xxxxxxx ${foo(a, b)} xxxxx\nxxxxxxxxx xxxxxxxxx $name xxxxx xxx xxxxx\n${foo(a, b)}'
			+ ' xx, xxxxxxxxxxxxxx xxxxx, xxxxxxxxxxxxxx xxx xxx xxxxxxxxxxxxxx xxxxx xxxxxxxxx xxxxxxxxx xxx/xx, xx\n'
			+ 'xxx xxx, xxx xxxxxxxxxxxxxx/xxx xxx\nxxxxx\nxxxxxxxxxxxxxx xxxxx\nxxxxxxxxxxxxxx xxxxxxxxxxxxxx xxxxxxxxx xx xxxxxxxxxxxxxx '
			+ 'xxxxxxx, $name, xxxxx xxxxxxxxxxxxxx, $name xxx/xx ${foo(a, b)}/xxxxxxx\nxxxxx xxxxxxx, '
			+ bar('a', 'b')
			+ 'xxxxx ${foo(a, b)} xxxxxxx xxxxx xxxxxxx xxxxx/xxxxx/${foo(a, b)}, xx, xxxxxxxxx xx xxxxxxxxx ';
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
