class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		items.push({
			name: name,
			doc: 'xxxxxxx xxxxx xxx/$name\nxxxxxxxxxxxxxx ${foo(a, b)} xxxxx xxxxxxxxxxxxxx xx\nxx xx $name xxxxxxxxx xxx/$name '
			+ '${foo(a, b)} xxxxxxx $name, $name xxxxxxx ${foo(a, b)} $name/$name xxxxxxx\nxxxxx/$name xx xxxxxxx, xxxxxxx, xx $name\n'
			+ '$name\nxxxxxxxxx, $name\nxxxxx xxxxxxx\nxxxxxxxxxxxxxx xxx xxxxxxx ${foo(a, b)}/xx $c xxxxxxxxx xxxxxxxxx/xx xxxxxxxxx\n'
			+ 'xxx, xxxxx\nxx\n${foo(a, b)}\n$name',
			type: macro : Int
		});
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
