// crewit inbox — the inbox listener (plan v9 C4): hands a project coordinator the relays filed for it, with nothing typed into its pane.
// Active only in a main session in a pane (REX_BLOCK or HERDR_PANE_ID) for which `chef inbox listen` names an owner; the relay files and their
// states stay chef's (`chef inbox take | handed`). Per process it remembers `sent`: the ids it passed to omp or found in the session file.
import { statSync, utimesSync } from "node:fs";

type Item = { owner: string; id: string; text: string };
type Inbox = { owner: string; watch: string; lease: string };
type Ctx = {
	agent?: { kind?: string };
	hasUI: boolean;
	isIdle(): boolean;
	hasPendingMessages(): boolean;
	ui: { notify(message: string, type: string): void };
	setInterval(fn: () => unknown, ms: number): unknown;
	clearTimer(handle: unknown): void;
	sessionManager: { getBranch(): unknown[] };
};

const TICK_MS = Number(process.env.CREWIT_INBOX_TICK_MS ?? 2000); // calibration knob
const RECOVER_EVERY_TICKS = 15,
	LISTEN_EVERY_TICKS = 30;
const CUSTOM_TYPE = "crewit-inbox";
const chefBin = `${process.env.HOME}/.omp/agent/skills/chef/bin/chef`;
const inPane = !!(process.env.REX_BLOCK || process.env.HERDR_PANE_ID);

function parseListen(stdout: string): Inbox | undefined {
	const m = /^owner=(project:\S+) watch=(.+?) lease=(.+)$/m.exec(stdout);
	return m ? { owner: m[1], watch: m[2], lease: m[3] } : undefined;
}

function parseItems(stdout: string): Item[] {
	return stdout.split("\n").flatMap(line => {
		if (!line.trim()) return [];
		try {
			const item = JSON.parse(line);
			return typeof item?.owner === "string" && typeof item.id === "string" && typeof item.text === "string" ? [item as Item] : [];
		} catch {
			return [];
		}
	});
}

/** id of every own crewit-inbox entry → whether an assistant message follows it (its newest entry, for an id handed over twice). */
function branchIds(branch: unknown[], owner: string): Map<string, boolean> {
	const ids = new Map<string, boolean>();
	let assistantAfter = false;
	for (let i = branch.length - 1; i >= 0; i--) {
		const entry = branch[i] as { type?: string; customType?: string; details?: { owner?: unknown; id?: unknown }; message?: { role?: string } } | null;
		if (entry?.type === "message" && entry.message?.role === "assistant") assistantAfter = true;
		else if (entry?.type === "custom_message" && entry.customType === CUSTOM_TYPE && entry.details?.owner === owner && typeof entry.details.id === "string" && !ids.has(entry.details.id))
			ids.set(entry.details.id, assistantAfter);
	}
	return ids;
}

function mtime(path: string): number | undefined {
	return statSync(path, { throwIfNoEntry: false })?.mtimeMs;
}

export default function crewitInbox(pi: any): void {
	let inbox: Inbox | undefined;
	const sent = new Set<string>();
	let stopTimer: (() => void) | undefined;
	let ticks = 0;
	let pending = true;
	let relisten = false;
	let lastMtime: number | undefined;
	let taking = false;
	let ticking = false;
	let recoveryDue = false; // the startup recovery (nudge allowed) has not had a successful `handed` yet; no take until it has
	let owed: string[] = []; // ids the startup recovery found unanswered whose nudge waits for an idle session

	/** stdout of `chef inbox <sub>`, undefined when the call failed. */
	async function chef(sub: string): Promise<string | undefined> {
		try {
			const r = await pi.exec(chefBin, ["inbox", sub]);
			return r.code === 0 && !r.killed ? String(r.stdout) : undefined;
		} catch {
			return undefined;
		}
	}

	async function listen(): Promise<void> {
		relisten = false;
		const stdout = await chef("listen");
		if (stdout === undefined) return; // a failed call keeps what the last listen said; the next one is 30 ticks away
		const next = parseListen(stdout);
		if (next && next.owner !== inbox?.owner) pending = true;
		inbox = next;
	}

	function send(ctx: Ctx, item: Item): void {
		pi.sendMessage(
			{ customType: CUSTOM_TYPE, content: item.text, display: false, attribution: "agent", details: { owner: item.owner, id: item.id } },
			{ deliverAs: "nextTurn", triggerTurn: true },
		);
		sent.add(item.id);
		if (ctx.hasUI) ctx.ui.notify(`inbox: ${item.id}`, "info");
	}

	async function take(ctx: Ctx): Promise<void> {
		const own = inbox;
		if (!own) return;
		if (recoveryDue || owed.length > 0) {
			pending = true; // §10.4: a fresh turn must not run before the startup recovery has nudged
			return;
		}
		if (taking) {
			pending = true;
			return;
		}
		taking = true;
		pending = false;
		try {
			const stdout = await chef("take");
			if (stdout === undefined) {
				pending = true;
				return;
			}
			// take's own deliver.lock and claims changed the watched directory: no take for that on the next tick.
			// ponytail: a relay filed in the instant between take's end and this stat waits for the 15th tick (30 s)
			lastMtime = mtime(own.watch);
			for (const item of parseItems(stdout)) if (!sent.has(item.id)) send(ctx, item);
		} finally {
			taking = false;
		}
	}

	/** The nudge is allowed only for the startup recovery, kept due until one `handed` scan succeeds (a failed first scan must not strand a restored relay);
	 *  the ids it finds unanswered stay owed until the session is idle to take the nudge, or `handed` no longer lists them. */
	async function recover(ctx: Ctx): Promise<void> {
		const own = inbox;
		if (!own) return;
		const stdout = await chef("handed");
		if (stdout === undefined) return;
		const items = parseItems(stdout);
		const nudge = recoveryDue;
		recoveryDue = false;
		const held = branchIds(ctx.sessionManager.getBranch(), own.owner);
		const unanswered: string[] = [];
		for (const item of items) {
			if (sent.has(item.id)) continue;
			const answered = held.get(item.id);
			if (answered === undefined) {
				send(ctx, item); // claimed, and never reached a session
				continue;
			}
			sent.add(item.id);
			if (!answered) unanswered.push(item.id);
		}
		if (nudge) owed = unanswered;
		const listed = new Set(items.map(item => item.id));
		owed = owed.filter(id => listed.has(id)); // answered or cancelled meanwhile: nothing owed
		if (owed.length === 0 || !ctx.isIdle()) return;
		pi.sendMessage(
			{
				customType: CUSTOM_TYPE,
				content: `Inbox: ${owed.join(", ")} were handed to this session before it stopped and no reply followed — they are in your context above; handle them now.`,
				display: false,
				attribution: "agent",
				details: { owner: own.owner },
			},
			{ deliverAs: "nextTurn", triggerTurn: true },
		);
		owed = [];
	}

	function touchLease(lease: string): void {
		try {
			const now = new Date();
			utimesSync(lease, now, now);
		} catch {
			relisten = true; // listen creates inbox/ and the lease again
		}
	}

	async function onTick(ctx: Ctx): Promise<void> {
		// the heartbeat never waits for a slow take, handed or listen of an earlier tick
		if (inbox) touchLease(inbox.lease);
		if (ticking) return;
		ticking = true;
		try {
			ticks++;
			if (inbox) {
				const m = mtime(inbox.watch);
				if (m !== lastMtime) {
					lastMtime = m;
					pending = true;
				}
				if (ticks % RECOVER_EVERY_TICKS === 0) pending = true;
				// recovery first: the startup recovery and an owed nudge come before any fresh take (§10.4)
				if (recoveryDue || (owed.length > 0 && ctx.isIdle()) || ticks % RECOVER_EVERY_TICKS === 0) await recover(ctx);
				if (pending && ctx.isIdle() && !ctx.hasPendingMessages()) await take(ctx);
			}
			if (relisten || ticks % LISTEN_EVERY_TICKS === 0) await listen();
		} finally {
			ticking = false;
		}
	}

	async function start(ctx: Ctx): Promise<void> {
		if (!inPane || ctx.agent?.kind !== "main") return;
		stopTimer?.();
		stopTimer = undefined;
		sent.clear();
		inbox = undefined;
		ticks = 0;
		pending = true;
		lastMtime = undefined;
		recoveryDue = true;
		owed = [];
		await listen();
		if (inbox) touchLease(inbox.lease); // an inherited lease may be close to stale: renewed before anything slow
		const handle = ctx.setInterval(() => onTick(ctx), TICK_MS); // armed before the recovery: its ticks only touch the lease until it ends
		stopTimer = () => ctx.clearTimer(handle);
		ticking = true;
		try {
			await recover(ctx);
		} finally {
			ticking = false;
		}
	}

	pi.on("session_start", (_event: unknown, ctx: Ctx) => start(ctx));
	pi.on("session_switch", (_event: unknown, ctx: Ctx) => start(ctx));
	pi.on("agent_end", (_event: unknown, ctx: Ctx) => (ctx.agent?.kind === "main" ? take(ctx) : undefined));
}
