class G {

	private static function a(): Field {
		final fields: Array<Field> = [
			x(),
			predField('elseIsCall', {
				name: 'nested',
				type: macro : Bool,
				opt: true,
				value: null,
				meta: []
			}, macro : Bool, nullSwitch(ident('e'), macro false, cases, path), 'True iff a ternary\'s else branch is a call or a '
			+ 'construction, whose own flat form is too long for t'),
			y()
		];
	}

}
