class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		items.push({
			name: name,
			doc: 'xxxxxxxxx xxxxxxxxx/xx, xxxxxxxxxxxxxx\nxxxxxxxxx xxxxxxx xxxxx\nxxx, xxxxxxxxxxxxxx, xxx xxxxxxxxxxxxxx, xxx '
			+ '${foo(a, b)}/xxxxx\nxxxxxxxxx ',
			type: macro : Int
		}); // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
