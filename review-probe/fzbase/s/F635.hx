class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m: String = cond
			? 'xxxxxxxxx/$c\nxxxxx xxx\nxxxxx, xxxxxxxxx xxxxxxxxxxxxxx\nxxx/xxx, xxxxx ${foo(a, b)}, xx xx, xxx xx/xxxxxxxxxxxxxx '
				+ '$name, $name xxxxxxxxxxxxxx\nxx $name\nxxxxxxxxx, xxxxxxxxxxxxxx\n'
				+ 'xxx xxxxxxxxx xxxxxxxxx xxxxxxxxxxxxxx xxxxxxxxx/xxxxx, $c/xxxxx xx, xxxxx xx/xxx/xx/xxxxx\nxxxxxxxxxxxxxx '
				+ 'xxxxxxxxxxxxxx xxxxxxxxx xxxxx, xxxxxxxxx $name xxxxx xxxxx xxx xx $name, xx xxxxxxxxxxxxxx/xxxxx, xxxxxxx '
			: 'other'; // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
