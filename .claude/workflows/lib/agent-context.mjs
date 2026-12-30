// Prints the context size of the agent `argv[2]`, read from its transcript by the engine's own reader; `-` when the
// engine, the agent or its transcript is not found. Always exit 0: a count nobody can read never holds a finished round.
const { agentReadingOf } = await import(`${process.env.WF_PLUGIN_ROOT}/build/spend.js`).catch(() => ({}));
const agent = process.argv[2];
console.log((agent && agentReadingOf?.(agent).context) || "-");
