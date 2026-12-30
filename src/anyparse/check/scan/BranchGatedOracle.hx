package anyparse.check.scan;

import anyparse.check.Check.OracleType;
import anyparse.check.Check.TypeOracle;
import anyparse.query.IndexScope;
import anyparse.query.SymbolIndex;

/**
 * A `TypeOracle` whose every type holds in every build: what `inner` names is answered only where nothing the type is taken
 * from is written per `#if` branch (`BranchDependence`), and declined with that reason otherwise. The oracle an
 * oracle-assisted fix writes types from — several builds that agree are no licence, since they may cover some branches only.
 */
@:nullSafety(Strict) final class BranchGatedOracle implements TypeOracle {

	/** The index was built from another text of the file, so nothing about its branches is known. */
	private static final STALE: String = 'the run\'s index holds another text of the file, so its `#if` branches cannot be read';

	private final _inner: TypeOracle;
	private final _branches: BranchDependence;
	private final _current: (file: String) -> Bool;

	/** `inner` over the run's `files`, read with the index the run resolves names by. */
	public function new(inner: TypeOracle, plugin: GrammarPlugin, files: Array<{ file: String, source: String }>) {
		final index: SymbolIndex = IndexScope.resolution(files, plugin);
		_inner = inner;
		_branches = new BranchDependence(plugin, index);
		_current = file -> files.exists(f -> f.file == file && index.sourceOf(file) == f.source);
	}

	public function localType(file: String, decl: Span, name: String, nameEnd: Int): OracleType {
		return gated(file, _inner.localType(file, decl, name, nameEnd), () -> _branches.ofDeclaration(file, decl));
	}

	public function returnType(file: String, fn: Span, name: String, nameEnd: Int): OracleType {
		return gated(file, _inner.returnType(file, fn, name, nameEnd), () -> _branches.ofResult(file, fn));
	}

	public function paramType(file: String, fn: Span, name: String, index: Int, param: String, nameEnd: Int): OracleType {
		return gated(file, _inner.paramType(file, fn, name, index, param, nameEnd), () -> _branches.ofParameter(file, fn, index));
	}

	public function fieldType(file: String, field: Span, name: String, nameEnd: Int): OracleType {
		return gated(file, _inner.fieldType(file, field, name, nameEnd), () -> _branches.ofDeclaration(file, field));
	}

	public function expressionType(file: String, expr: Span): OracleType {
		return gated(file, _inner.expressionType(file, expr), () -> _branches.ofExpression(file, expr));
	}

	private function gated(file: String, answer: OracleType, dependence: () -> Null<String>): OracleType {
		if (answer.match(Declined(_))) return answer;
		final reason: Null<String> = _current(file) ? dependence() : STALE;
		return reason == null ? answer : Declined(reason);
	}

}
