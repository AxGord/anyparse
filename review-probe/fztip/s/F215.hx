class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m: String = '${foo(a, b)}/xxxxxxxxx, xxxxxxxxxxxxxx, xxxxxxx xxxxxxxxx xxx/xxxxxxxxx/xxx\nxxx xxx xxxxx $name ${foo(a, b)} '
			+ '$name/xxxxx xx/xxxxxxxxx xx ';
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
