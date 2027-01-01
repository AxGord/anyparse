class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		items.push({
			name: name,
			doc: '$name, ${foo(a, b)} xxxxxxxxx, $name, $c xxxxxxx\n$c, $name $c'
			+ ', xxxxx/xx xx, xxx/xxxxxxxxxxxxxx, xxxxxxxxxxxxxx xxxxxxxxx xx/$c xxxxxxxxxxxxxx\n${foo(a, b)} xxxxxxxxx $name, $name'
			+ ' xxxxx $name\nxx xxx xxxxxxxxxxxxxx\nxxxxxxxxxxxxxx/$name xxx/$name xxx/${foo(a, b)}, xxxxxxx xxxxxxxxxxxxxx $name'
			+ ', xxxxxxx\n$name xxxxxxx/xx\nxxxxx xxx xxxxxxxxx, $name xxxxxxxxx xxxxx xxx $c/${foo(a, b)}\n',
			type: macro : Int
		}); // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
