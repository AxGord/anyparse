class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m: String = cond
			? '${foo(a, b)} xxxxx/$c, xxxxxxxxx xxxxxxxxxxxxxx/xxxxx xxxxx xxxxxxxxxxxxxx xx\nxxxxxxxxxxxxxx $name/xxxxxxxxxxxxxx $c/$c '
				+ '${foo(a, b)}, $name $name xx xxxxxxx\n$name $c, $name xx\n$name, ${foo(a, b)} $name xxx ${foo(a, b)} ${foo(a, b)}, $c/'
				+ '$name xxxxxxx $name xxxxxxxxxxxxxx xxx\nxxxxxxxxx xxx, xxxxxxxxx xxx xxxxxxx xxxxxxxxx $name xxxxxxxxx $name $c'
				+ ' xxx xxxxx xxx xxxxx xxxxx xxxxxxxxx/'
			: 'other';
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
