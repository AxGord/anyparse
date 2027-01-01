class Main {

	static function interp(xs:Array<Int>):Array<Int> {
		final out:Array<Int> = [];
		for (x in xs) {
			if (x > 5) throw 'bad $out';
			out.push(x);
		}
		return out;
	}

	static function interp2(xs:Array<Int>):Array<Int> {
		final out:Array<Int> = [];
		for (x in xs) {
			if (x > 5) throw 'bad ${out.length}';
			out.push(x);
		}
		return out;
	}

	static function nestedOuter(xs:Array<Int>):Null<Array<Array<Int>>> {
		final out:Array<Array<Int>> = [];
		for (x in xs) {
			final inner:Array<Int> = [
				for (y in 0...x) {
					if (out.length > 1) return null;
					y;
				}
			];
			out.push(inner);
		}
		return out;
	}

	static function nestedRet(xs:Array<Int>):Null<Array<Array<Int>>> {
		final out:Array<Array<Int>> = [];
		for (x in xs) {
			final inner:Array<Int> = [];
			for (y in 0...x) {
				if (y > 2) return [inner];
				inner.push(y);
			}
			out.push(inner);
		}
		return out;
	}

	static function nestedGuardOutside(xs:Array<Int>):Null<Array<Array<Int>>> {
		final out:Array<Array<Int>> = [
			for (x in xs) {
				if (x > 2) return null;
				final inner:Array<Int> = [for (y in 0...x) y];
				inner;
			}
		];
		return out;
	}

	static function cc(xs:Array<Int>):Null<Array<Int>> {
		final out:Array<Int> = [];
		for (x in xs) {
			if (x > 5) {
				#if js
				return null;
				#end
			}
			out.push(x);
		}
		return out;
	}

	static function cc2(xs:Array<Int>):Null<Array<Int>> {
		final out:Array<Int> = [];
		for (x in xs) {
			#if js
			if (x > 5) return null;
			#end
			out.push(x);
		}
		return out;
	}

	static function cc3(xs:Array<Int>):Null<Array<Int>> {
		final out:Array<Int> = [];
		for (x in xs) {
			if (x > 5) return null;
			#if js
			else trace(x);
			#end
			out.push(x);
		}
		return out;
	}

	static function lambda(xs:Array<Int>):Null<Array<Int>> {
		final out:Array<Int> = [];
		for (x in xs) {
			if (x > 5) {
				final h = () -> {
					return 3;
				};
				h();
			}
			out.push(x);
		}
		return out;
	}

	static function trial(xs:Array<Int>):Null<Array<Int>> {
		final out:Array<Int> = [];
		for (x in xs) {
			if (x > 5) {
				try {
					return null;
				} catch (e:Dynamic) {}
			}
			out.push(x);
		}
		return out;
	}

	static function shadow(xs:Array<Int>):Null<Array<Int>> {
		final out:Array<Int> = [];
		for (x in xs) {
			if (x > 5) {
				final out = 3;
				trace(out);
				return null;
			}
			out.push(x);
		}
		return out;
	}

	static function unbraced(xs:Array<Int>):Null<Array<Int>> {
		final out:Array<Int> = [
			for (x in xs) {
				if (x > 5) {
					return null;
				}
				[x][0];
			}
		];
		return out;
	}

	static function paren(xs:Array<Int>):Null<Array<Dynamic>> {
		final out:Array<Dynamic> = [
			for (x in xs) {
				if (x > 5) {
					return null;
				}
				(x : Dynamic);
			}
		];
		return out;
	}

	static function objval(xs:Array<Int>):Null<Array<Dynamic>> {
		final out:Array<Dynamic> = [
			for (x in xs) {
				if (x > 5) return null;
				{};
			}
		];
		return out;
	}

	static function fnval(xs:Array<Int>):Null<Array<() -> Int>> {
		final out:Array<() -> Int> = [
			for (x in xs) {
				if (x > 5) return null;
				function() return x;
			}
		];
		return out;
	}

	static function macroVal(xs:Array<Int>):Null<Array<Int>> {
		final out:Array<Int> = [
			for (x in xs) {
				if (x > 5) return null;
				if (x > 2) 1 else 2;
			}
		];
		return out;
	}

	static function swval(xs:Array<Int>):Null<Array<Int>> {
		final out:Array<Int> = [
			for (x in xs) {
				if (x > 5) return null;
				switch x {
					case 1: 2;
					case _: 3;
				};
			}
		];
		return out;
	}

	static function main() {
		Sys.println(Std.string([
			interp([1]),
			interp2([1]),
			cc([1, 9]),
			cc2([1, 9]),
			cc3([1]),
			lambda([1, 9]),
			trial([1, 9]),
			shadow([1]),
			unbraced([1, 9]),
			unbraced([2])
		]));
		Sys.println(Std.string([paren([1, 2]), objval([1, 2]), paren([9])]));
		Sys.println(Std.string([for (h in fnval([1, 2]) ?? []) h()]));
		Sys.println(Std.string([macroVal([1, 3]), swval([1, 3])]));
		Sys.println(Std.string([
			nestedOuter([1, 2]),
			nestedOuter([1, 2, 1]),
			nestedRet([2, 4]),
			nestedGuardOutside([1, 2]),
			nestedGuardOutside([3])
		]));
		try
			interp([1, 2, 9])
		catch (e:String)
			Sys.println(e);
		try
			interp2([1, 2, 9])
		catch (e:String)
			Sys.println(e);
	}

}
