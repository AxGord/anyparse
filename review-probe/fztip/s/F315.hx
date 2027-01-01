class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		items.push({
			name: name,
			doc: 'xxxxx xx xxxxx xx xxxxx, xxxxxxxxxxxxxx, xxx/xxxxx xxxxx, xxxxxxx/xxxxxxx\nxxxxxxx, xxxxxxxxx xxxxx/xxxxxxxxx/xxxxx\n'
			+ 'xxxxxxx xxxxxxx\nxxxxx xxxxxxxxxxxxxx\nxxxxxxxxx xxxxxxxxx, xxxxxxxxx xxxxxxxxx xx xx xxxxxxxxxxxxxx xx\nxxx\n'
			+ 'xx xxxxxxxxx xxxxx\nxx/xxxxx xxxxxxx '
			+ bar('a', 'b'),
			type: macro : Int
		});
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
