class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		items.push({
			name: name,
			doc: 'xxxxxxxxxxxxxx, xxxxxxx, xxxxx xxx xxxxxxx/xxxxxxxxxxxxxx xxxxxxx xx xxx xx xxxxxxxxxxxxxx xxxxxxx xxxxx '
			+ 'xxxxxxxxxxxxxx\nxxxxxxxxxxxxxx\nxxxxxxx '
			+ bar('a', 'b'),
			type: macro : Int
		}); // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
