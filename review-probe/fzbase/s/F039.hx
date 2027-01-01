class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		items.push({
			name: name,
			doc: 'xxx/xxxxxxxxx\nxx\nxxxxxxxxxxxxxx, xxxxxxxxxxxxxx xxx, xx xxxxxxxxx xx xxxxxxxxxxxxxx, xxxxxxx xxx xx, xxx, '
			+ 'xxxxxxxxxxxxxx/xxxxx\nxxxxxxxxxxxxxx\nxxxxx xxxxxxxxx\nxxxxx\nxxxxxxxxx xxxxxxxxx xx xxxxxxxxxxxxxx xxx\n'
			+ 'xxxxxxxxx xx xxxxx xxxxx/xxxxxxx/xxxxx, xxxxx xxxxx ',
			type: macro : Int
		}); // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
