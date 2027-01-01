enum T {
	A(v:Int);
	B;
}

@:nullSafety(Strict)
class Main {

	private static function f(x:Int):Null<Int> {
		return x > 90 ? null : x;
	}

	private static function narrowedIntoArm(ts:Array<T>, k:Int):Null<Array<Int>> {
		final out:Array<Int> = [
			for (t in ts) {
				final w:Null<Int> = f(k);
				if (w == null) return null;
				switch t {
					case A(v): w + v;
					case _: w;
				}
			}
		];
		Sys.println(out.length);
		return out;
	}

	private static function around(xs:Array<Int>, c:Bool):Null<Array<Int>> {
		final out:Array<Int> = c ? [
			for (x in xs) {
				final w:Null<Int> = f(x);
				if (w == null) return null;
				w;
			}
		] : [];
		Sys.println(out.length);
		return out;
	}

	private static function aroundSwitch(xs:Array<Int>, t:T):Null<Array<Int>> {
		final out:Array<Int> = switch t {
			case A(_): [
					for (x in xs) {
						final w:Null<Int> = f(x);
						if (w == null) return null;
						w;
					}
				];
			case _: [];
		};
		Sys.println(out.length);
		return out;
	}

	private static function untyped1(xs:Array<Int>):Null<Array<Int>> {
		final out = [
			for (x in xs) {
				final w:Null<Int> = f(x);
				if (w == null) return null;
				w;
			}
		];
		Sys.println(out.length);
		return out;
	}

	private static function mixed(xs:Array<Int>):Null<Array<Int>> {
		final out:Array<Int> = [
			for (x in xs) {
				final w:Null<Int> = f(x);
				if (w == null) return null;
				if (x != 2) {
					if (x == 3) {
						Sys.println('x');
						return [];
					}
					w;
				}
			}
		];
		Sys.println(out.length);
		return out;
	}

	private static function wh(n:Int):Null<Array<Int>> {
		var i = n;
		final out:Array<Int> = [
			while (i-- > 0) {
				final w:Null<Int> = f(i);
				if (w == null) return null;
				w;
			}
		];
		Sys.println(out.length);
		return out;
	}

	private static function inner2(xs:Array<Array<Int>>):Null<Array<Int>> {
		final out:Array<Int> = [
			for (ys in xs) for (y in ys) {
				if (y > 90) {
					if (y > 95) return null;
					throw 'mid';
				}
				y;
			}
		];
		Sys.println(out.length);
		return out;
	}

	private static function voidRet(xs:Array<Int>):Void {
		final out:Array<Int> = [
			for (x in xs) {
				if (x > 5) return;
				x;
			}
		];
		Sys.println(out.join(','));
	}

	private static function mapLike(xs:Array<Int>):Array<Int> {
		return [
			for (x in xs) {
				if (x > 5) return [];
				x + 1;
			}
		];
	}

	private static function closure(xs:Array<Int>):Array<Int> {
		function g()
			return ([
				for (x in xs) {
					if (x > 5) return [];
					x + 1;
				}
			] : Array<Int>);
		return g();
	}

	private static function main():Void {
		Sys.println(Std.string([narrowedIntoArm([A(1), B], 3), narrowedIntoArm([B], 99)]));
		Sys.println(Std.string([around([1, 2], true), around([1, 99], true), around([99], false)]));
		Sys.println(Std.string([aroundSwitch([1, 2], A(1)), aroundSwitch([1, 99], A(1)), aroundSwitch([99], B)]));
		Sys.println(Std.string([untyped1([1, 2]), untyped1([1, 99])]));
		Sys.println(Std.string([mixed([1, 2]), mixed([1, 99]), mixed([1, 3])]));
		Sys.println(Std.string([wh(3), wh(100)]));
		Sys.println(Std.string([inner2([[1], [2, 3]]), inner2([[99]])]));
		voidRet([1, 2]);
		voidRet([1, 9]);
		Sys.println(Std.string([mapLike([1, 2]), mapLike([9]), closure([1, 2]), closure([9])]));
	}

}
