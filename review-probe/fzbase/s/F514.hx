class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		items.push({
			name: name,
			doc: 'xxxxxxxxxxxxxx xxxxxxxxxxxxxx/xxxxxxx, xx/xxxxxxxxx xxxxxxx xxxxxxx/$c\n$c ${foo(a, b)} xx/${foo(a, b)} $name'
			+ ' xxxxx xxxxx\nxxx xxxxxxxxxxxxxx xxxxxxxxxxxxxx xx, xx xxxxxxxxx, xxxxx xxx, xxxxxxxxxxxxxx, $c'
			+ ' xxxxx, xxxxxxxxx xxxxxxx\nxxxxxxxxxxxxxx\nxxxxxxx xxxxxxx/$name',
			type: macro : Int
		}); // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
