class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		items.push({
			name: name,
			doc: 'xx\nxxxxxxxxx\nxx, xx xxx xxxxxxx xxxxxxxxx xxx xxxxxxx xxxxxxxxxxxxxx\nxxxxxxx xx/xx xxxxx $c xxxxxxxxxxxxxx/xxxxx xx\n'
			+ 'xx $name $name xxxxxxx $name $c\nxxxxx\nxxxxxxx xxxxxxxxxxxxxx '
			+ bar('a', 'b')
			+ 'xx xxxxxxxxxxxxxx xxxxxxxxxxxxxx, xx, $name $c, $c\nxxxxxxxxx ${foo(a, b)}, xxxxxxx\nxxxxxxxxxxxxxx ',
			type: macro : Int
		});
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
