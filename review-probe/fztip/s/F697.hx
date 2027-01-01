class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		items.push({
			name: name,
			doc: '$name$c/xxxxxxxxxxxxxx $name xx/$name/$name xx $name\nxx $name, $name xxx\nxx/xxxxxxxxxxxxxx ${foo(a, b)} $name\nxxx '
			+ '${foo(a, b)} $name xxxxxxxxxxxxxx $name\n$name/xxxxxxxxxxxxxx $name xx xxxxx $name xxxxxxxxxxxxxx/xxx, xx ${foo(a, b)} '
			+ '$name\nxxxxxxxxxxxxxx, xxxxxxx, xxxxxxxxx xxxxx xxxxxxxxxxxxxx, xxxxx/xx ${foo(a, b)}\n$name, $name'
			+ ' xxxxxxx xxxxxxxxxxxxxx xx\nxxxxxxxxx xxxxxxx ',
			type: macro : Int
		});
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
