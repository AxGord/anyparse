class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m = [
			name => 'xx\nxxx\nxx $c xxxxxxxxx $name $name, xxxxxxx/xxxxxxxxxxxxxx, xxxxxxxxxxxxxx xxx/xx ${foo(a, b)} $name\nxx, xxx\n$c'
				+ ' xxxxx $c ${foo(a, b)} '
		]; // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
