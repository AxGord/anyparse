package anyparse.check.haxe.facts;

import anyparse.check.haxe.oracle.ReachConfigurationRecord;
import anyparse.proc.ProcessRun;

/**
 * The file `TypedFactsCache` keeps beside one configuration's facts dump: the md5 of the dump the compile wrote, and what the same
 * compile answered besides — its `-v` typecheck and its build. The input it read and the scheme are in the file's name.
 */
@:peg @:schema(anyparse.grammar.json.JsonFormat) @:ws
typedef TypedFactsRecord = { var facts: String; var verbose: ProcessRun; var configuration: ReachConfigurationRecord; }
