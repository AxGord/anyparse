class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		items.push({
			name: name,
			doc: 'xxxxxxxxxxxxxx xxxxxxxxxxxxxx ${foo(a, b)} xxxxx/xxx xxxxx/xxxxxxxxxxxxxx\n${foo(a, b)} $name'
			+ ' xxxxx xxxxxxxxxxxxxx, xxxxxxxxxxxxxx $name/$c\nxxxxxxxxxxxxxx, $c xxxxxxxxxxxxxx $name, xxxxx\n$c, xxxxxxxxxxxxxx xx $c'
			+ ' $name/xxxxxxx xxxxxxxxxxxxxx\nxxxxxxxxx/',
			type: macro : Int
		});
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
