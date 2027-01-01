class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		items.push({
			name: name,
			doc: 'xxxxx xxxxxxx xxxxx, xxxxxxxxx\nxxxxxxxxxxxxxx, xxxxxxxxx xxxxxxxxxxxxxx xxxxx xxxxxxxxxxxxxx\nxx\n'
			+ 'xxxxxxxxxxxxxx, xx xxxxx, xxx, xxxxxxxxxxxxxx/xxxxxxxxxxxxxx, xxxxxxxxxxxxxx xxxxxxxxx\n'
			+ 'xxxxxxxxx xxxxxxx xxxxxxx xxxxx/xxxxxxx xxxxxxx xxxxxxxxxxxxxx, xxxxxxx, xxx/xxxxx xxxxxxxxx\nxx\n'
			+ 'xxxxxxxxxxxxxx xxx xxxxx\nxxxxx\nxxx xxx xxx/xxx xxxxxxxxxxxxxx xxxxx xxx\nxxx xxx, xxx xxxxxxx xxx xxxxxxxxxxxxxx ',
			type: macro : Int
		}); // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
