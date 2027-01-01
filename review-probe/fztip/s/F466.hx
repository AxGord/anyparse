class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond)
			out.add(
				'$c xxxxxxxxx xxxxx xxxxx $name $name xxxxx, xxxxxxx, xxx ${foo(a, b)}/xxxxxxxxxxxxxx/$name/xxxxxxxxx xxxxxxxxxxxxxx\n'
				+ 'xxxxx/xxx xxxxxxxxx $name xxxxxxxxxxxxxx/xxxxx, $name $c, xxxxxxx xxxxx xxxxxxx\nxxxxxxxxxxxxxx xxx xxxxx xxx '
				+ '${foo(a, b)} xxxxxxx\nxxxxx '
			)
		else
			out.add('b');
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
