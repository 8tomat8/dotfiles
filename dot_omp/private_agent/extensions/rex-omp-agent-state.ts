// Tells Rex how to resume this omp (Program Resume Protocol, OSC 7577). Rex resumes `omp --restore <session file>` after a
// server restart when a resume rule trusts it (crewit.lua). Inert without OSC7577_TOKEN, so in every other terminal.
import { createHash } from "node:crypto";
import { openSync, writeSync, closeSync } from "node:fs";
import path from "node:path";

const token = process.env.OSC7577_TOKEN;
delete process.env.OSC7577_TOKEN; // a program that reports removes the token from every program it starts
const nestedOmpSession = process.env.OMPCODE === "1";
// the launch flags the resume rule keeps; a report must repeat them (flags_differ otherwise)
const KEPT_FLAGS: Record<string, number> = { "--model": 1, "--thinking": 1, "--worker": 0 };

function enabled(): boolean {
	return !!token && !nestedOmpSession;
}

function keptFlags(argv: string[]): string[] {
	const kept: string[] = [];
	for (let i = 0; i < argv.length; i++) {
		const [name, value] = argv[i].split("=", 2);
		if (!(name in KEPT_FLAGS)) continue;
		kept.push(argv[i]);
		if (KEPT_FLAGS[name] === 1 && value === undefined && i + 1 < argv.length) kept.push(argv[++i]);
	}
	return kept;
}

function reportAgentSession(ctx: any): void {
	// In-process task subagents share this process and its pid, so their session would replace the record of the agent the pane runs.
	if (!enabled() || ctx?.agent?.kind !== "main") return;
	const agent_session_path = ctx?.sessionManager?.getSessionFile?.();
	if (typeof agent_session_path !== "string" || !path.isAbsolute(agent_session_path)) return;
	const argv = ["omp", "--restore", agent_session_path, ...keptFlags(process.argv.slice(2))];
	const body = `pid=${process.pid}:time=${Math.floor(Date.now() / 1000)}:argv=${argv.map(arg => Buffer.from(arg).toString("base64")).join(",")}`;
	const mac = createHash("sha256").update(`${body}:${token}`).digest("hex");
	const tty = openSync("/dev/tty", "w");
	try {
		writeSync(tty, `\x1b]7577;${body}:mac=${mac}\x1b\\`);
	} finally {
		closeSync(tty);
	}
}

export default function rexOmpAgentState(pi: any): void {
	pi.on("session_start", (_event: unknown, ctx: any) => reportAgentSession(ctx));
	pi.on("session_switch", (_event: unknown, ctx: any) => reportAgentSession(ctx));
}
