class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond)
			out.add(
				'$c xxxxx\n$name xxxxxxxxx\nxxxxxxxxxxxxxx xxx xxxxxxx\nxxx, xxxxx $c xxxxxxxxx $name xxxxxxxxx\nxxxxxxx xxxxx $name'
				+ ', xxx $name xxxxxxxxxxxxxx xxxxxxx/xxxxxxxxx xxxxxxxxx xxxxxxxxx, xx xxxxx/xxxxx\nxxxxxxxxx xxxxxxxxxxxxxx xx, $c'
				+ ', xx xx xxxxx xxxxxxx/xxx xx, xx/xxxxxxxxxxxxxx\nxxxxx\nxxx ${foo(a, b)} xx xxxxxxx/xxxxxxx xxxxxxxxxxxxxx\n'
				+ 'xxxxx xxxxxxxxx\nxxxxxxxxxxxxxx, $name/xxxxx xxx/xxxxx\n'
			)
		else
			out.add('b');
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
