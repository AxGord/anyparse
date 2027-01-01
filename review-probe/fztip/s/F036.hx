class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		items.push({
			name: name,
			doc: 'xxxxxxx xxxxx xxxxx\n$name/$c\n$c xxx, xxx xxx\nxxxxxxxxxxxxxx, xxxxxxx, xxxxxxx\n$c\nxxxxxxxxx xxxxx, xxxxxxxxx, xx\n'
			+ 'xxxxxxxxx/xxxxxxx xxxxxxxxx xxxxxxx\n${foo(a, b)} xxx xx xxxxx/xxxxx $name ${foo(a, b)} $c\n'
			+ 'xxxxx xxxxxxx/xxxxxxxxxxxxxx/xxxxx $name\nxxxxxxxxxxxxxx xx\nxxxxxxx xxxxxxx xx xxxxx, xxxxxxxxxxxxxx\n$name'
			+ ' xxxxxxx xxx xxxxxxxxx xxx, xxxxxxxxx xxxxx xxxxxxxxx xx/xxxxxxxxxxxxxx xxxxxxxxx, ',
			type: macro : Int
		});
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
