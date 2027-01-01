class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		items.push({
			name: name,
			doc: '${foo(a, b)} xxxxxxxxxxxxxx, xxxxxxxxx\nxxxxxxx xxxxxxxxx\nxxx/xx, xxxxx xx xxx\n${foo(a, b)}\n$c, $name/xxxxxxx xx/'
			+ '$name, xxx xxx/xx\nxxxxx ${foo(a, b)} $name/${foo(a, b)}, '
			+ bar('a', 'b')
			+ 'xx, xx\nxxxxxxxxxxxxxx xxxxxxxxxxxxxx, xxxxxxxxx xxx/xxxxxxxxx xxx/xxxxxxx, xxxxx/$name ',
			type: macro : Int
		}); // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
