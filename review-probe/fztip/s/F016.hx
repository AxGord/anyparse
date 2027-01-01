class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		items.push({
			name: name,
			doc: 'xx xxxxxxx xxxxxxx, xxxxxxx/xx xxxxxxxxxxxxxx/xx, xxxxx\nxxx xxxxxxxxx xx xxx $c xxxxxxx $name\nxxxxxxxxxxxxxx, xxx\n'
			+ 'xxx, xxx/xxxxxxxxx $name, $c $c xxx xxxxxxxxxxxxxx xxxxx xxxxxxx, xxxxx\nxxxxxxxxx xxxxxxxxxxxxxx xxxxxxx $name'
			+ ', xxxxxxx xxxxxxxxx/xxx/xx $name',
			type: macro : Int
		}); // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
