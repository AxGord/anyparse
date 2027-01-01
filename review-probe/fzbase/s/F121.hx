class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		items.push({
			name: name,
			doc: '$name xxx\nxxx, xxxxxxxxxxxxxx/xxxxxxx, xxx $name $name xxxxx\nxxx xxxxxxxxx $name xxxxxxxxx/$name/$c'
			+ ', xxxxx xxxxxxx, xxxxxxxxx/xxx/xxxxxxxxxxxxxx/xx xxx xxxxxxx xxxxxxx xx xxxxxxx\n${foo(a, b)} xxxxxxx/xxxxxxxxxxxxxx\n'
			+ 'xxxxxxxxxxxxxx xxxxx, $name $name/$c xx xxxxxxx xxxxxxx, ${foo(a, b)} $c xxxxxxxxxxxxxx, $name ${foo(a, b)} xxxxx\n'
			+ 'xxxxxxxxx/xxx xxxxx $c $name, xxxxxxxxx, xxxxxxxxxxxxxx, ',
			type: macro : Int
		});
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
