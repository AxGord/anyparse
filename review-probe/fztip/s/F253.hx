class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			name, a,
			'$c, xxx, xx xxxxxxxxx, xxxxxxxxx/xxxxx xxxxxxxxxxxxxx/xxx xxxxx xxxxxxx xxx/xxx\nxxx xxxxxxxxx xxxxx xx\nxxxxx\n'
			+ 'xx xxxxxxxxxxxxxx xx xxxxx xxx '
		); // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
