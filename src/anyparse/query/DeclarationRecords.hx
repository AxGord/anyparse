package anyparse.query;

import anyparse.query.CallSignature;
import anyparse.query.SymbolIndex;

/** One file's declarations as a run holds them: the text they were read from, and whether the disk store has them. */
private typedef HeldDeclarations = { final source: String; final info: FileInfo; var stored: Bool; }

/**
 * The one answer to "has this run already extracted this file's declarations from these bytes": the declaration records the
 * run's symbol indexes share, one set per file path for the text last asked. A run builds several near-full indexes, and
 * records of its own in each are the same data held several times over.
 *
 * Every index gets its own `FileInfo` around the shared contents, because the ambient imports are filled in per index; the
 * contents are `final` fields nothing writes after the extraction. Run-scoped: the run host (`CachingGrammarPlugin`) owns
 * the instance (`docs/design-principles.md` § 2).
 */
@:nullSafety(Strict) final class DeclarationRecords {

	private final _held: Map<String, HeldDeclarations> = [];

	public function new() {}

	/**
	 * The declarations of `file` when its bytes are `source`: the ones this run holds, else the ones `store` holds, else null
	 * for the caller to extract and `hold`. A held record an earlier build's write budget kept out of the store is offered to
	 * this build's.
	 */
	public function take(file: String, source: String, store: Null<ProjectParseStore>): Null<FileInfo> {
		final known: Null<HeldDeclarations> = _held[file];
		if (known != null && known.source == source) {
			if (!known.stored && store != null) known.stored = store.keepDeclarations(known.info, source);
			return forIndex(known.info);
		}
		final read: Null<FileInfo> = store?.declarations(file, source);
		return read == null ? null : hold(read, source, true);
	}

	/**
	 * Hold `info`, extracted from `source` and not yet given its ambient imports, for the run's next index; `stored` says
	 * whether the disk store has it. Answers the `FileInfo` for the index being built.
	 */
	public function hold(info: FileInfo, source: String, stored: Bool): FileInfo {
		final compact: FileInfo = compactFile(info);
		final entry: HeldDeclarations = { source: source, info: compact, stored: stored };
		_held[info.file] = entry;
		return forIndex(compact);
	}

	/** `info` for one index: its own record around the shared contents, for that index's ambient imports. */
	private static function forIndex(info: FileInfo): FileInfo {
		return {
			file: info.file,
			pkg: info.pkg,
			module: info.module,
			imports: info.imports,
			types: info.types,
			ambientImports: [],
			ambientImportsBounded: info.ambientImportsBounded,
			accessGrants: info.accessGrants,
			reifications: info.reifications,
			moduleFields: info.moduleFields
		};
	}

	/**
	 * `info` rebuilt field by field. A record read back from the store was given its fields one at a time, and a list was
	 * grown by pushes: js engines keep spare room for both, more than the data itself takes. A structure literal and an array
	 * copy are allocated at their exact size.
	 */
	private static function compactFile(info: FileInfo): FileInfo {
		return {
			file: info.file,
			pkg: info.pkg,
			module: info.module,
			imports: info.imports.copy(),
			types: info.types.map(compactType),
			ambientImports: [],
			ambientImportsBounded: info.ambientImportsBounded,
			accessGrants: info.accessGrants.copy(),
			reifications: info.reifications.copy(),
			moduleFields: info.moduleFields.copy()
		};
	}

	private static function compactType(type: TypeDeclInfo): TypeDeclInfo {
		return {
			name: type.name,
			kind: type.kind,
			span: type.span,
			isMain: type.isMain,
			isPrivate: type.isPrivate,
			isExtern: type.isExtern,
			isFinal: type.isFinal,
			typeParamArity: type.typeParamArity,
			typeParamNames: type.typeParamNames.copy(),
			typeParamDefaults: type.typeParamDefaults.copy(),
			supertypes: type.supertypes.copy(),
			supertypesRaw: type.supertypesRaw.copy(),
			supertypesWritten: type.supertypesWritten.copy(),
			interfaces: type.interfaces.copy(),
			isAnonStruct: type.isAnonStruct,
			aliasTargetNominal: type.aliasTargetNominal,
			aliasTargetRaw: type.aliasTargetRaw,
			aliasTargetWritten: type.aliasTargetWritten,
			hasRtti: type.hasRtti,
			hasBuild: type.hasBuild,
			hasAutoBuild: type.hasAutoBuild,
			buildMacroPaths: type.buildMacroPaths.copy(),
			isMacroMade: type.isMacroMade,
			hasKeep: type.hasKeep,
			isEnumAbstract: type.isEnumAbstract,
			constructsFromLiteral: type.constructsFromLiteral,
			bringsExtensions: type.bringsExtensions,
			extensionTypesRaw: type.extensionTypesRaw?.copy(),
			members: type.members.map(compactMember),
			abstractSelfRebind: type.abstractSelfRebind,
			abstractForwardUnderlying: type.abstractForwardUnderlying,
			underlyingRaw: type.underlyingRaw,
			branches: type.branches.copy(),
			guarded: type.guarded,
			forwardedMembers: type.forwardedMembers?.copy()
		};
	}

	private static function compactMember(member: MemberInfo): MemberInfo {
		return {
			name: member.name,
			hasGetter: member.hasGetter,
			hasSetter: member.hasSetter,
			returnNominal: member.returnNominal,
			returnSource: member.returnSource,
			hasOverloadMeta: member.hasOverloadMeta,
			signatures: member.signatures.map(compactSignature),
			typeSource: member.typeSource,
			firstParamTypeSource: member.firstParamTypeSource,
			paramTypeSources: member.paramTypeSources.copy(),
			paramSkippableFrom: member.paramSkippableFrom,
			paramRest: member.paramRest,
			visibility: member.visibility,
			isOverride: member.isOverride,
			kind: member.kind,
			declFrom: member.declFrom,
			isStatic: member.isStatic,
			isInline: member.isInline,
			isMacro: member.isMacro,
			operatorOverloads: member.operatorOverloads.copy(),
			initializerKind: member.initializerKind,
			initializerSource: member.initializerSource,
			isImplicitConversion: member.isImplicitConversion,
			isImplicitCall: member.isImplicitCall,
			implicitCallMetas: member.implicitCallMetas.copy(),
			isDynamic: member.isDynamic,
			isExtern: member.isExtern,
			isOverload: member.isOverload,
			typeParamNames: member.typeParamNames.copy(),
			metaNames: member.metaNames.copy(),
			excludedFromExtensions: member.excludedFromExtensions,
			optional: member.optional,
			guarded: member.guarded
		};
	}

	private static function compactSignature(signature: CallSignature): CallSignature {
		return {
			params: signature.params.map(compactParam),
			returnSource: signature.returnSource,
			typeParamNames: signature.typeParamNames.copy(),
			typeParamConstraints: signature.typeParamConstraints,
			at: signature.at
		};
	}

	private static function compactParam(param: SignatureParam): SignatureParam {
		return { type: param.type, form: param.form };
	}

}
