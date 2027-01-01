class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		items.push({
			name: name,
			doc: 'xxxxx xxxxxxx, ${foo(a, b)} xxxxxxxxxxxxxx xxx, xxxxxxx xxxxxxxxxxxxxx/$c'
			+ ' xxxxxxx xxxxxxxxx xx xxxxxxxxxxxxxx xxxxxxxxx xxxxxxxxxxxxxx\nxxxxxxxxxxxxxx xx/$name xx/xxxxxxxxx xxxxx xxxxx '
			+ 'xxxxxxxxx xxxxx xx\nxxxxxxxxxxxxxx/xxx/xx\nxxx/xxxxxxxxx\nxxxxxxx/xxx, xxxxxxxxxxxxxx/$name/xxxxx/$c\nxxxxxxxxx\n'
			+ 'xxxxxxxxx xxxxxxx/xxxxxxxxxxxxxx/xxxxxxxxxxxxxx xx ${foo(a, b)} xx xxxxxxxxx xx xxxxxxxxxxxxxx xxxxxxx '
			+ bar('a', 'b')
			+ 'xxxxxxxxx xxxxx\nxxxxxxxxxxxxxx/xx, xxxxxxxxx xxxxxxx xxxxxxxxxxxxxx xxxxx, xxxxxxxxxxxxxx\n',
			type: macro : Int
		});
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
