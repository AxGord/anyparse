class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		items.push({
			name: name,
			doc: 'xxxxx xxxxxxxxxxxxxx xxxxxxxxx xxxxxxxxx xx/xx xxxxxxxxxxxxxx xxxxxxxxx xx xxxxx xxxxxxx\n'
			+ 'xxxxxxx xx xxx xxxxxxx xxxxxxxxx xxxxx xx xxxxxxx/'
			+ bar('a', 'b')
			+ 'xxxxx, xxx ${foo(a, b)}/xx\nxxxxxxxxxxxxxx xxx\nxxxxxxxxxxxxxx xxxxxxxxxxxxxx xxxxxxx xxx ',
			type: macro : Int
		});
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
