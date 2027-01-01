class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		items.push({
			name: name,
			doc: 'xxxxxxxxx xxxxx\nxx $name xx $name\n${foo(a, b)} xxx xxx\nxxxxx/$name/xx, xxxxxxx\n$name ${foo(a, b)} ${foo(a, b)}, $c'
			+ '/xxxxxxxxxxxxxx, xxxxxxxxx xxxxxxxxx $c xxx\nxxxxxxxxxxxxxx $c, $name\n$name, xxxxx\nxxxxxxxxxxxxxx, xxxxx, $name $c'
			+ ' xxxxxxx xx $name',
			type: macro : Int
		});
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
