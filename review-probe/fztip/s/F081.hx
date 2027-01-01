class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(x -> {
			a1();
			b1();
		}, name, 'xxxxxxxxx, xxxxxxxxx xxxxxxxxx/xx xxx/xxxxx xxxxxxx, xxxxx xxx\nxx xxx xxx xx/xx xxxxxxx/xxxxxxxxx/xxx\nxxxxx xx\n'
		+ 'xxx, xx/xxxxxxxxxxxxxx xx xxxxx xxxxxxxxxxxxxx\nxxxxxxxxx xxxxxxxxxxxxxx xxxxxxxxxxxxxx xxxxxxx xxxxxxxxxxxxxx xxxxxxx '
		+ 'xxxxx xxxxx\nxxx xxxxxxxxxxxxxx/xxx xxxxxxxxx xxxxxxxxxxxxxx xxxxxxxxxxxxxx xx\n'
		+ 'xxxxxxxxx/xx, xxxxxxx xxxxxxx xxxxxxxxxxxxxx xxxxxxxxx\nxxxxxxxxxxxxxx/xx/xx xxxxxxxxxxxxxx '
		+ bar('a', 'b')
		+ 'xxxxx xxxxx xxxxxxx $name xxxxxxx/xxx\nxxxxxxxxxxxxxx ${foo(a, b)} $name $name xx/xxxxxxxxx '); // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
