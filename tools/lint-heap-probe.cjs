// The heap reading of a lint run, for `dev.LintHeap` (docs/testing.md § "The lint's heap is a budget").
//
// Preloaded (`NODE_OPTIONS=--require <this>`) with ANYPARSE_LINT_HEAP_OUT naming a directory: at exit each node process
// writes a file named by its pid there, holding its peak live heap in bytes, the largest heap a full garbage collection
// left. That is what has to fit under the old space limit, so it predicts an out-of-memory death; the resident size and
// the heap before a collection grow with the limit itself.
// A run with no full collection writes 0: it never came near any limit.
//
// Run as a script: prints the heap limit, in bytes, of the node that runs it, so its flags decide what is measured.
'use strict';

const v8 = require('v8');

if (require.main === module) {
	process.stdout.write(String(v8.getHeapStatistics().heap_size_limit) + '\n');
} else {
	const out = process.env.ANYPARSE_LINT_HEAP_OUT;
	if (out && typeof v8.GCProfiler === 'function') {
		const profiler = new v8.GCProfiler();
		profiler.start();
		process.on('exit', () => {
			let peak = 0;
			for (const gc of profiler.stop().statistics) {
				if (gc.gcType === 'MarkSweepCompact') peak = Math.max(peak, gc.afterGC.heapStatistics.usedHeapSize);
			}
			const fs = require('fs');
			fs.mkdirSync(out, { recursive: true });
			fs.writeFileSync(require('path').join(out, String(process.pid)), String(peak) + '\n');
		});
	}
}
