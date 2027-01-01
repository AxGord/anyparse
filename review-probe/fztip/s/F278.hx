class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond)
			out.add(
				'xxxxx xxxxx xx xxxxxxx xxxxx xxxxxxxxx xxx xxxxx, xxxxxxxxxxxxxx xxxxxxxxxxxxxx, xx xxxxxxxxxxxxxx xxxxxxx xxx/xx, xxx\n'
				+ 'xxx\nxxxxx, xxxxxxx\nxxxxxxxxx xxxxxxxxxxxxxx\nxxxxx xxxxxxxxxxxxxx xxxxxxx\n'
				+ 'xxx xxx xx xxxxxxx xxxxxxxxx xxxxxxxxx xxx xxxxxxx/xxxxx xxx xxxxxxxxxxxxxx\nxxxxxxxxx xxxxx, xxxxxxxxxxxxxx, xxx '
				+ 'xxxxxxxxx\nxxxxx/xx, xx xxxxxxx, xx xxx xxx/xxxxx xx xxx xxxxxxxxx/xxxxxxxxxxxxxx\nxxxxxxx '
			)
		else
			out.add('b');
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
