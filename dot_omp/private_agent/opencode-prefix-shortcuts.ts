import type { ExtensionAPI, ExtensionCommandContext, ExtensionContext } from "@oh-my-pi/pi-coding-agent";
import { execFileSync, spawn } from "node:child_process";
import { once } from "node:events";

type PrefixChoice = "model" | "compact" | "tuicr" | undefined;

const OPT_X_RAW = "≈";

class OptXPrefixPrompt {
	private readonly done: (choice: PrefixChoice) => void;

	constructor(done: (choice: PrefixChoice) => void) {
		this.done = done;
	}

	render(): readonly string[] {
		return ["Opt+X prefix: m model | c compact | t tuicr | Esc cancel"];
	}

	handleInput(data: string): void {
		if (data === "\x1b" || data === "\x03") {
			this.done(undefined);
			return;
		}

		switch (data.toLowerCase()) {
			case "m":
				this.done("model");
				return;
			case "c":
				this.done("compact");
				return;
			case "t":
				this.done("tuicr");
				return;
		}
	}
}

// pi-tuicr 1.1.0's `/tuicr` flow (~/.omp/plugins/node_modules/@joelazar/pi-tuicr/index.ts), same names, with its
// blocking `spawnSync` replaced by an async `spawn` (omp's own external-editor pattern): while tuicr owns the
// terminal the event loop keeps running, so crew wakes are delivered and handled instead of waiting for tuicr to exit.
// ponytail: copy of a third-party flow; re-diff pickTarget/format against pi-tuicr when it updates
const COMMAND = "tuicr";
const SHORTCUT = "ctrl+shift+r";

interface Session {
	path: string;
	comment_count: number;
}

interface Comment {
	id: string;
	location?: string;
	path?: string;
	comment_type?: string;
	content: string;
}

function capture(cmd: string, args: string[], cwd: string): string | null {
	try {
		return execFileSync(cmd, args, { cwd, encoding: "utf8", stdio: ["ignore", "pipe", "ignore"] }).trim();
	} catch {
		return null;
	}
}

function git(args: string[], cwd: string): string | null {
	return capture("git", args, cwd);
}

function tuicrJson<T>(args: string[], cwd: string): T[] {
	const out = capture(COMMAND, args, cwd);
	if (out === null) return [];
	const parsed: unknown = JSON.parse(out);
	if (!Array.isArray(parsed)) throw new Error(`${COMMAND} ${args.join(" ")} did not print a JSON array`);
	return parsed as T[];
}

function allComments(cwd: string): Comment[] {
	return tuicrJson<Session>(["review", "list", "--all"], cwd)
		.filter(s => s.comment_count > 0)
		.flatMap(s => tuicrJson<Comment>(["review", "comments", "--session", s.path], cwd));
}

function baseBranch(cwd: string): string | null {
	const head = git(["symbolic-ref", "--short", "refs/remotes/origin/HEAD"], cwd);
	const candidates = [...(head ? [head] : []), "origin/main", "origin/master", "main", "master"];
	const current = git(["rev-parse", "--abbrev-ref", "HEAD"], cwd);
	for (const ref of candidates) {
		if (ref === current) continue;
		if (git(["rev-parse", "--verify", "--quiet", ref], cwd)) return ref;
	}
	return null;
}

async function pickTarget(ctx: ExtensionContext): Promise<string[] | null> {
	const base = baseBranch(ctx.cwd);
	const ask = async (prompt: string, hint: string, build: (answer: string) => string[]): Promise<string[] | null> => {
		const answer = (await ctx.ui.input(prompt, hint))?.trim();
		return answer ? build(answer) : null;
	};
	const choices: Array<{ label: string; resolve: () => Promise<string[] | null> }> = [
		{ label: "Uncommitted changes", resolve: async () => ["-w"] },
		...(base
			? [
					{ label: `Branch vs ${base} (+ uncommitted)`, resolve: async () => ["-r", `${base}..HEAD`, "-w"] },
					{ label: `Branch vs ${base}`, resolve: async () => ["-r", `${base}..HEAD`] },
				]
			: []),
		{ label: "Last commit", resolve: async () => ["-r", "HEAD~1..HEAD"] },
		{ label: "Pick commits", resolve: async () => [] },
		{ label: "Every tracked file", resolve: async () => ["-A"] },
		{ label: "Custom revset...", resolve: () => ask("Revset:", "e.g. HEAD~3..HEAD", r => ["-r", r]) },
		{ label: "Pull request...", resolve: () => ask("PR:", "number, owner/repo#N, or URL", t => ["pr", t]) },
	];
	const label = await ctx.ui.select("What should I open in tuicr?", choices.map(c => c.label));
	const choice = choices.find(c => c.label === label);
	return choice ? await choice.resolve() : null;
}

function format(comments: Comment[]): string {
	const lines = comments.map((c, i) => {
		const anchor = c.location ?? c.path;
		const type = c.comment_type && c.comment_type !== "none" ? ` [${c.comment_type.toUpperCase()}]` : "";
		const body = c.content.trim().replace(/\n+/g, " ");
		return anchor ? `${i + 1}. \`${anchor}\`${type} - ${body}` : `${i + 1}.${type} - ${body}`;
	});
	return ["I reviewed your changes. Please address these comments:", "", ...lines].join("\n");
}

/** Hand the terminal to tuicr without blocking the event loop; omp takes it back when tuicr exits. */
function runTuicr(ctx: ExtensionContext, args: string[]): Promise<number | null> {
	return ctx.ui.custom<number | null>((ui, _theme, _keybindings, done) => {
		let status: number | null = null;
		void ui
			.suspend(async () => {
				process.stdout.write("\x1b[2J\x1b[H");
				const child = spawn(COMMAND, args, { stdio: "inherit", env: process.env, cwd: ctx.cwd });
				// once() rejects on "error" (tuicr not on PATH): null, as spawnSync's result.error was
				status = await once(child, "exit").then(
					([code]) => code as number | null,
					() => null,
				);
			})
			.finally(() => done(status));
		return { render: () => [] };
	});
}

async function review(ctx: ExtensionContext): Promise<void> {
	if (ctx.mode !== "tui") {
		ctx.ui.notify("tuicr needs an interactive terminal", "error");
		return;
	}
	const args = await pickTarget(ctx);
	if (!args) return;

	// Snapshot existing comment ids, so only this session's feedback comes back.
	const seen = new Set(allComments(ctx.cwd).map(c => c.id));
	const status = await runTuicr(ctx, args);
	if (status === null) {
		ctx.ui.notify("Could not start tuicr - is it on your PATH?", "error");
		return;
	}
	if (status !== 0) {
		ctx.ui.notify(`tuicr exited with status ${status}`, "error");
		return;
	}

	const fresh = allComments(ctx.cwd).filter(c => !seen.has(c.id));
	if (fresh.length === 0) {
		ctx.ui.notify("No new review comments", "info");
		return;
	}
	ctx.ui.setEditorText(format(fresh));
	ctx.ui.notify(`${fresh.length} review comment${fresh.length === 1 ? "" : "s"} ready - press enter to send`, "info");
}

function reportPrefixError(ctx: ExtensionContext, error: unknown): void {
	ctx.ui.notify(`Opt+X shortcut failed: ${error instanceof Error ? error.message : String(error)}`, "error");
}

async function runPrefix(pi: ExtensionAPI, ctx: ExtensionContext | ExtensionCommandContext): Promise<void> {
	if (!ctx.hasUI) return;

	const choice = await ctx.ui.custom<PrefixChoice>(
		(_tui, _theme, _keybindings, done) => new OptXPrefixPrompt(done),
	);

	if (choice === "model") {
		const models = ctx.models.list();
		if (models.length === 0) {
			ctx.ui.notify("No available models", "warning");
			return;
		}

		const labels = new Map<string, (typeof models)[number]>();
		const current = ctx.models.current();
		const options = models.map(model => {
			const label = `${model.provider}/${model.id}`;
			labels.set(label, model);
			return {
				label,
				description: current?.provider === model.provider && current.id === model.id ? "current" : undefined,
			};
		});
		const selected = await ctx.ui.select("Select model", options);
		if (!selected) return;

		const model = labels.get(selected);
		if (!model) return;

		if (await pi.setModel(model)) {
			ctx.ui.notify(`Model set to ${selected}`, "info");
		} else {
			ctx.ui.notify(`No credentials for ${selected}`, "warning");
		}
		return;
	}

	if (choice === "compact") {
		if ("waitForIdle" in ctx) await ctx.waitForIdle();
		await ctx.compact();
	}

	if (choice === "tuicr") await review(ctx);
}

export default function opencodePrefixShortcuts(pi: ExtensionAPI): void {
	let prefixOpen = false;
	// the unsubscribe returned by ctx.ui.onTerminalInput; each re-registration first removes the previous listener
	let rawPrefixUnsubscribe: (() => void) | undefined;

	const runPrefixOnce = (ctx: ExtensionContext | ExtensionCommandContext): void => {
		if (prefixOpen) return;
		prefixOpen = true;
		void runPrefix(pi, ctx)
			.catch(error => reportPrefixError(ctx, error))
			.finally(() => {
				prefixOpen = false;
			});
	};

	// the ONLY onTerminalInput call site: the host clears extension terminal-input listeners before /new, /resume and
	// extension-driven switches/branches but emits session_start once per process, so re-register after each transition
	const registerRawPrefix = (ctx: ExtensionContext): void => {
		if (!ctx.hasUI) return;
		rawPrefixUnsubscribe?.();
		rawPrefixUnsubscribe = ctx.ui.onTerminalInput(data => {
			if (data !== OPT_X_RAW) return undefined;
			runPrefixOnce(ctx);
			return { consume: true };
		});
	};

	pi.on("session_start", (_event, ctx) => registerRawPrefix(ctx));
	pi.on("session_switch", (_event, ctx) => registerRawPrefix(ctx));
	pi.on("session_branch", (_event, ctx) => registerRawPrefix(ctx));

	pi.registerShortcut("alt+x", {
		description: "Open opencode-style Opt+X prefix shortcuts",
		handler: runPrefixOnce,
	});

	pi.registerShortcut("ctrl+alt+x", {
		description: "Open opencode-style Ctrl+Opt+X prefix shortcuts",
		handler: runPrefixOnce,
	});

	// Same command and chord as pi-tuicr: this file loads after installed plugins (settings `extensions`), and the
	// last-loaded extension's command and shortcut win, so `/tuicr` and ctrl+shift+r run the non-blocking flow too.
	pi.registerCommand(COMMAND, {
		description: "Review a diff in tuicr, then load comments",
		handler: async (_args, ctx) => review(ctx),
	});

	pi.registerShortcut(SHORTCUT, {
		description: "Review a diff in tuicr",
		handler: review,
	});
}
