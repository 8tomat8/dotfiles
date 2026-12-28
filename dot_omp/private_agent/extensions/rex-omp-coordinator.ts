// Coordinator and solo sessions in a pane of the multiplexer play sounds via afplay (pw-play on Linux) and are the sole writer of every
// source omp:coordinator token (coordinator_state_icon, pr, ci, test_result); `--worker` sessions do nothing. In-process
// subagent instances only forward $test_result through Symbol.for("omp:coordinator").
// Crew attention = tab labels ending " !" (crew label decision-needed), observed at agent_end.
// Not every multiplexer can say which workspace the user looks at, so only flagged values (✗, 💬) of pr, ci and test_result are reported.
// The tokens are shared by every human-facing session in the workspace: publish on every state change.
import type { AgentEndEvent, BashToolResultEvent, ExtensionAPI, ExtensionContext } from "@oh-my-pi/pi-coding-agent";
import { type ChildProcess, execFile, spawn } from "node:child_process";

const IS_MAC = process.platform === "darwin";
const inPane = !!(process.env.REX_BLOCK || process.env.HERDR_PANE_ID);
let workspaceId: string | undefined; // read at session_start from `pane current`
const crew = `${process.env.HOME}/.omp/agent/skills/crewit/bin/crew`;
/** the verb line through crew's herdr_json, which picks this process's adapter and prints the JSON */
function herdrCommand(args: string[]): [string, string[]] {
	return ["bash", ["-c", 'source "$1"; shift; herdr_json "$@"', "herdr_json", crew, ...args]];
}
// OMP marks every shell it spawns with OMPCODE=1; a nested omp is not the pane's root agent.
const nestedOmpSession = process.env.OMPCODE === "1";
const source = "omp:coordinator";
const token = "coordinator_state_icon";

type AgentState = "done" | "working" | "waiting" | "blocked" | "retry" | "error";
const STATE_ICON: Record<AgentState, string> = { done: "✅", working: "🧠", waiting: "🕐", blocked: "❓", retry: "🟡", error: "🔴" };
const STATE_SOUND: Partial<Record<AgentState, string>> = {
	blocked: IS_MAC ? "/System/Library/Sounds/Ping.aiff" : "/usr/share/sounds/freedesktop/stereo/message.oga",
	done: IS_MAC ? "/System/Library/Sounds/Glass.aiff" : "/usr/share/sounds/freedesktop/stereo/complete.oga",
	error: IS_MAC ? "/System/Library/Sounds/Basso.aiff" : "/usr/share/sounds/freedesktop/stereo/dialog-error.oga",
};
// retry/error reports expire so a crashed session cannot leave a stale alarm.
const STALE_TTL_MS = 3_600_000;

const ALL_TOKENS = ["coordinator_state_icon", "coordinator_state_text", "pr", "ci", "test_result"] as const;
const PROJECT_TOKENS = ["pr", "ci", "test_result"] as const;
type ProjectToken = (typeof PROJECT_TOKENS)[number];
// key = token name = report key
type ProjectState = Partial<Record<ProjectToken, string>>;
const FLAG = "✗";
const THREADS = "💬";
// One read-only GraphQL query: PR for the current branch, latest reviews, review threads, status-check rollup aggregates.
// Variables owner/name/branch are filled by gh's {owner}/{repo}/{branch} placeholders (gh api --help).
export const PULL_REQUEST_QUERY = `query($owner: String!, $name: String!, $branch: String!) {
  repository(owner: $owner, name: $name) {
    pullRequests(headRefName: $branch, first: 5, orderBy: {field: UPDATED_AT, direction: DESC}) {
      nodes {
        number state isDraft isCrossRepository
        latestReviews(first: 100) { nodes { state } }
        reviewThreads(first: 100) { totalCount nodes { isResolved } }
        statusCheckRollup { contexts(first: 1) {   # GitHub requires first/last on connections; only the aggregates below are read
          checkRunCountsByState { state count }
          statusContextCountsByState { state count }
        } }
      }
    }
  }
}`;
// last match wins so `cargo build && cargo test` reports "test"
const TEST_COMMAND = /(?:^|[\s;&|(])(?:just|cargo|bun|go|npm|pnpm|yarn|make)\s+(?:run\s+)?(test|build|lint|clippy|check)\b/g;
const PROJECT_FETCH_TIMEOUT_MS = 15_000;
const REPORT_TIMEOUT_MS = 5_000;
// under omp's SESSION_SHUTDOWN_HANDLER_TIMEOUT_MS (2_000, runner.ts:104)
const SHUTDOWN_REPORT_TIMEOUT_MS = 1_500;

// Cross-instance channel: every extension load is a fresh module (omp imports `file?mtime=<tag>`),
// but all sessions share one process. Each root session pushes its registration; any instance delivers to the newest.
const SHARED_KEY = Symbol.for("omp:coordinator");
type CoordinatorRegistration = { onTestResult: (test_result: string) => void };
type CoordinatorShared = { registrations: CoordinatorRegistration[] };
const shared = ((globalThis as Record<symbol, unknown>)[SHARED_KEY] ??= { registrations: [] }) as CoordinatorShared;

// GraphQL type/field names verbatim. Connections and nodes are nullable in the schema; consumers normalize them.
// Shape shared by CheckRunStateCount and StatusContextStateCount.
type StateCount = { state: string; count: number };
type StatusCheckRollup = {
	contexts: { checkRunCountsByState: StateCount[] | null; statusContextCountsByState: StateCount[] | null } | null;
} | null;
type PullRequest = {
	number: number;
	state: "OPEN" | "CLOSED" | "MERGED";
	isDraft: boolean;
	isCrossRepository: boolean;
	latestReviews: { nodes: ({ state: string } | null)[] | null } | null;
	reviewThreads: { totalCount: number; nodes: ({ isResolved: boolean } | null)[] | null } | null;
	statusCheckRollup: StatusCheckRollup;
};

let lastReportSeq = 0;

function enabled(): boolean {
	return inPane && !nestedOmpSession;
}

function nextReportSeq(): number {
	lastReportSeq = Math.max(Date.now() * 1000, lastReportSeq + 1);
	return lastReportSeq;
}

function run(command: string, args: string[]): void {
	spawn(command, args, { detached: true, stdio: "ignore" })
		.on("error", () => {})
		.unref();
}

// Serialized `workspace report-metadata` for `source`: the multiplexer ignores a report whose --seq is not newer than the last
// accepted one, so --seq is taken when a send starts and the next send waits for the CLI to exit.
let reportQueue: string[][] = [];
let inFlightReport: ChildProcess | undefined;
let draining: Promise<void> | undefined;

function reportMetadata(args: string[]): void {
	reportQueue.push(args);
	void drainReports();
}

function drainReports(): Promise<void> {
	draining ??= (async () => {
		for (let args = reportQueue.shift(); args; args = reportQueue.shift()) {
			const { promise, resolve } = Promise.withResolvers<void>();
			if (!workspaceId) continue;
			inFlightReport = execFile(
				...herdrCommand(["workspace", "report-metadata", workspaceId, "--source", source, "--seq", String(nextReportSeq()), ...args]),
				{ timeout: REPORT_TIMEOUT_MS },
				() => resolve(),
			);
			await promise;
			inFlightReport = undefined;
		}
		draining = undefined;
	})();
	return draining;
}

// Shutdown only: drops superseded reports, kills the in-flight one (SIGKILL: a stuck CLI must not outlive omp), then
// sends one ALL_TOKENS clear directly with a seq taken after the kill, so it is the newest the multiplexer sees for the source.
// Bounded by SHUTDOWN_REPORT_TIMEOUT_MS; never rejects.
function clearAllTokens(): Promise<void> {
	reportQueue = [];
	inFlightReport?.kill("SIGKILL");
	const { promise, resolve } = Promise.withResolvers<void>();
	execFile(
		...herdrCommand([
			"workspace",
			"report-metadata",
			workspaceId ?? "",
			"--source",
			source,
			"--seq",
			String(nextReportSeq()),
			...ALL_TOKENS.flatMap(token => ["--clear-token", token]),
		]),
		{ timeout: SHUTDOWN_REPORT_TIMEOUT_MS, killSignal: "SIGKILL" },
		() => resolve(),
	);
	return promise;
}

function execFileText(command: string, args: string[], cwd: string, timeout: number): Promise<string> {
	const { promise, resolve, reject } = Promise.withResolvers<string>();
	execFile(command, args, { cwd, timeout, maxBuffer: 8 * 1024 * 1024 }, (error, stdout) =>
		error ? reject(error) : resolve(stdout),
	);
	return promise;
}

async function prTokens(cwd: string): Promise<Pick<ProjectState, "pr" | "ci">> {
	try {
		const { data, errors } = JSON.parse(
			await execFileText(
				"gh",
				["api", "graphql", "-F", "owner={owner}", "-F", "name={repo}", "-F", "branch={branch}", "-f", `query=${PULL_REQUEST_QUERY}`],
				cwd,
				PROJECT_FETCH_TIMEOUT_MS,
			),
		);
		if (errors) return {};
		const pullRequest = selectPullRequest(data?.repository?.pullRequests?.nodes);
		return pullRequest ? { pr: prToken(pullRequest), ci: ciToken(pullRequest.statusCheckRollup) } : {};
	} catch {
		return {};
	}
}

// First OPEN own-repo PR, else first OPEN (fork), else the most recently updated one.
export function selectPullRequest(nodes: (PullRequest | null)[] | null | undefined): PullRequest | undefined {
	nodes = nodes?.filter(node => node != null) ?? [];
	return (
		nodes.find(node => node?.state === "OPEN" && !node.isCrossRepository) ??
		nodes.find(node => node?.state === "OPEN") ??
		nodes[0] ??
		undefined
	);
}

// "#N[ merged|closed|draft][ ✗k| ✓k][ 💬u[+]]"
export function prToken(pullRequest: PullRequest): string {
	const latestReviews = pullRequest.latestReviews?.nodes ?? [];
	const changesRequested = latestReviews.filter(node => node?.state === "CHANGES_REQUESTED").length;
	const approved = latestReviews.filter(node => node?.state === "APPROVED").length;
	const nodes = pullRequest.reviewThreads?.nodes?.filter(node => node != null) ?? [];
	const unresolved = nodes.filter(node => !node?.isResolved).length;
	const over = (pullRequest.reviewThreads?.totalCount ?? 0) > nodes.length;
	return [
		`#${pullRequest.number}`,
		pullRequest.state === "MERGED" ? "merged" : pullRequest.state === "CLOSED" ? "closed" : pullRequest.isDraft ? "draft" : "",
		changesRequested > 0 ? `${FLAG}${changesRequested}` : approved > 0 ? `✓${approved}` : "",
		unresolved > 0 || over ? `${THREADS}${unresolved}${over ? "+" : ""}` : "",
	]
		.filter(Boolean)
		.join(" ");
}

// States are GitHub GraphQL CheckRunState / StatusState.
export function ciToken(statusCheckRollup: StatusCheckRollup): string | undefined {
	let failed = 0;
	let pending = 0;
	let total = 0;
	for (const { state, count } of statusCheckRollup?.contexts?.checkRunCountsByState ?? []) {
		total += count;
		if (["FAILURE", "TIMED_OUT", "CANCELLED", "ACTION_REQUIRED", "STARTUP_FAILURE"].includes(state)) failed += count;
		else if (["IN_PROGRESS", "PENDING", "QUEUED", "WAITING"].includes(state)) pending += count;
	}
	for (const { state, count } of statusCheckRollup?.contexts?.statusContextCountsByState ?? []) {
		total += count;
		if (state === "FAILURE" || state === "ERROR") failed += count;
		else if (state === "PENDING" || state === "EXPECTED") pending += count;
	}
	if (failed > 0) return `ci ${FLAG}${failed}`;
	if (pending > 0) return `ci …${pending}`;
	return total > 0 ? "ci ✓" : undefined;
}

export function testCommandVerb(command: string): string | undefined {
	return [...command.matchAll(TEST_COMMAND)].at(-1)?.[1];
}

function testResultToken(verb: string, passed: boolean): string {
	return `${verb} ${passed ? "✓" : FLAG} ${new Date().toTimeString().slice(0, 5)}`;
}

function flagged(value: string): boolean {
	return value.includes(FLAG) || value.includes(THREADS);
}

function playSound(state: AgentState): void {
	const sound = STATE_SOUND[state];
	if (sound) run(IS_MAC ? "afplay" : "pw-play", [sound]);
}

function crewAttention(): Promise<"blocked" | undefined> {
	const { promise, resolve, reject } = Promise.withResolvers<"blocked" | undefined>();
	execFile(...herdrCommand(["tab", "list", "--workspace", workspaceId!]), (error, stdout) => {
		if (error) return reject(error);
		try {
			const tabs: { label?: string }[] = JSON.parse(stdout).result.tabs;
			resolve(tabs.some(tab => !!tab.label?.endsWith(" !")) ? "blocked" : undefined);
		} catch (parseError) {
			reject(parseError);
		}
	});
	return promise;
}

function lastAssistantMessage(messages: AgentEndEvent["messages"]): { stopReason?: string } | undefined {
	for (let i = messages.length - 1; i >= 0; i -= 1) {
		const message = messages[i] as { role?: string; stopReason?: string };
		if (message?.role === "assistant") return message;
	}
	return undefined;
}

export default function rexOmpCoordinator(pi: ExtensionAPI): void {
	pi.registerFlag("worker", {
		type: "boolean",
		default: false,
		description: "crew worker session: no coordinator sound or sidebar tokens",
	});

	let lifecycle: AgentState | undefined;
	let attention: "blocked" | undefined;
	// OMP can emit duplicate/late agent_end events; only the first after agent_start settles.
	let agentActive = false;
	// Bumped by agent_start / session_start / session_switch / session_shutdown to drop stale attention reads.
	let turnEpoch = 0;
	// Late teardown events (abortRetry after session_shutdown) are ignored.
	let shutdown = false;
	let retryCancelled = false;
	let errorNotified = false;
	let projectState: ProjectState = {};
	// this root's own entry in shared.registrations
	let registration: CoordinatorRegistration | undefined;
	let refreshInFlight: Promise<void> | undefined;
	// ctx of the latest refresh requested while one is in flight
	let refreshRequested: ExtensionContext | undefined;

	function rootSession(ctx: ExtensionContext): boolean {
		return !shutdown && enabled() && ctx.hasUI && ctx.agent.kind === "main" && pi.getFlag("worker") !== true;
	}

	function desiredState(): AgentState | undefined {
		return lifecycle === "error" ? "error" : (attention ?? lifecycle);
	}

	function reportStateIcon(): void {
		const state = desiredState();
		const ttl = state === "retry" || state === "error";
		reportMetadata([
			...(state ? ["--token", `${token}=${STATE_ICON[state]}`] : ["--clear-token", token]),
			"--clear-token",
			"coordinator_state_text",
			...(ttl ? ["--ttl-ms", String(STALE_TTL_MS)] : []),
		]);
	}

	// Unflagged tokens are cleared: not every multiplexer can say whether the user looks at this workspace.
	function reportProjectState(): void {
		reportMetadata(
			PROJECT_TOKENS.flatMap(token => {
				const value = projectState[token];
				return value && flagged(value) ? ["--token", `${token}=${value}`] : ["--clear-token", token];
			}),
		);
	}

	// The only place gh runs. Coalesced: at most one in flight, at most one queued; the queued run uses the
	// latest requested ctx (its cwd).
	function refreshProjectState(ctx: ExtensionContext): Promise<void> {
		if (refreshInFlight) {
			refreshRequested = ctx;
			return refreshInFlight;
		}
		refreshInFlight = (async () => {
			do {
				ctx = refreshRequested ?? ctx;
				refreshRequested = undefined;
				const epoch = turnEpoch;
				const { pr, ci } = await prTokens(ctx.cwd);
				if (epoch === turnEpoch && !shutdown) {
					// test_result read after the await: a subagent result landed meanwhile survives.
					projectState = { pr, ci, test_result: projectState.test_result };
					reportProjectState();
				}
			} while (!shutdown && refreshRequested);
			refreshInFlight = undefined;
		})();
		return refreshInFlight;
	}

	function setLifecycle(state: AgentState | undefined): void {
		if (state === "working") attention = undefined;
		lifecycle = state;
		reportStateIcon();
	}

	function resetSession(): void {
		turnEpoch++;
		lifecycle = attention = undefined;
		agentActive = retryCancelled = errorNotified = false;
		projectState = {};
		reportStateIcon();
		reportProjectState();
	}

	async function refreshAttention(): Promise<"stale" | "appeared" | "unchanged"> {
		const epoch = turnEpoch;
		let next = attention;
		try {
			next = await crewAttention();
		} catch {
			// CLI/parse failure keeps the previous attention.
		}
		if (epoch !== turnEpoch || shutdown) return "stale";
		const appeared = next === "blocked" && attention === undefined;
		attention = next;
		return appeared ? "appeared" : "unchanged";
	}

	pi.on("session_start", async (_event, ctx) => {
		if (!rootSession(ctx)) return;
		workspaceId = JSON.parse(await execFileText(...herdrCommand(["pane", "current", "--current"]), process.cwd(), REPORT_TIMEOUT_MS)).result.pane.workspace_id;
		// ponytail: $dirty was removed from ALL_TOKENS, so no shutdown clears it any more; clear a value a crashed
		// pre-removal session left behind. Delete once no such value can remain.
		reportMetadata(["--clear-token", "dirty"]);
		resetSession();
		if (ctx.isIdle() === false) lifecycle = "working";
		if ((await refreshAttention()) !== "stale") reportStateIcon();
		if (shutdown) return;
		if (!registration) {
			registration = {
				onTestResult: test_result => {
					if (shutdown) return;
					projectState.test_result = test_result;
					reportProjectState();
				},
			};
			shared.registrations.push(registration);
		}
		void refreshProjectState(ctx);
	});

	pi.on("session_switch", async (_event, ctx) => {
		if (!rootSession(ctx)) return;
		resetSession();
		void refreshProjectState(ctx);
		if ((await refreshAttention()) !== "stale") reportStateIcon();
	});

	// Stays under omp's 2 s shutdown cap: clearAllTokens() is bounded by SHUTDOWN_REPORT_TIMEOUT_MS.
	pi.on("session_shutdown", async (_event, ctx) => {
		if (!rootSession(ctx)) return;
		shutdown = true;
		turnEpoch++;
		if (registration) {
			const i = shared.registrations.indexOf(registration);
			if (i >= 0) shared.registrations.splice(i, 1);
		}
		lifecycle = attention = undefined;
		projectState = {};
		await clearAllTokens();
	});

	pi.on("agent_start", (_event, ctx) => {
		if (!rootSession(ctx)) return;
		turnEpoch++;
		agentActive = true;
		retryCancelled = errorNotified = false;
		setLifecycle("working");
	});

	pi.on("tool_approval_requested", (_event, ctx) => {
		if (!rootSession(ctx)) return;
		setLifecycle("blocked");
		playSound("blocked");
	});

	pi.on("tool_approval_resolved", (_event, ctx) => {
		if (!rootSession(ctx)) return;
		setLifecycle("working");
	});

	pi.on("tool_execution_start", (event, ctx) => {
		if (event.toolName !== "ask" || !rootSession(ctx)) return;
		setLifecycle("blocked");
		playSound("blocked");
	});

	pi.on("tool_execution_end", (event, ctx) => {
		if (event.toolName !== "ask" || !rootSession(ctx)) return;
		setLifecycle("working");
	});

	pi.on("auto_retry_start", (_event, ctx) => {
		if (!rootSession(ctx)) return;
		// Crew attention still wins in desiredState.
		setLifecycle("retry");
	});

	pi.on("auto_retry_end", (event, ctx) => {
		if (!rootSession(ctx)) return;
		if (event.success) {
			setLifecycle("working");
		} else if (event.finalError === "Retry cancelled") {
			retryCancelled = true;
			setLifecycle("done");
		} else {
			// Also the local-continue failure path, which emits no later agent_end.
			errorNotified = true;
			setLifecycle("error");
			playSound("error");
		}
	});

	pi.on("agent_end", async (event, ctx) => {
		if (!rootSession(ctx) || !agentActive) return;
		agentActive = false;
		void refreshProjectState(ctx);
		const refreshed = await refreshAttention();
		if (refreshed === "stale") return;
		const appeared = refreshed === "appeared";
		if (event.willContinue === true) {
			// Yielded while background jobs (review-wait, crew/chef watch) can still wake it: waiting, not thinking.
			if ("awaitingAsyncWork" in event && event.awaitingAsyncWork === true) lifecycle = "waiting";
			reportStateIcon();
			if (appeared) playSound("blocked");
			return;
		}
		if (retryCancelled) {
			retryCancelled = false;
			reportStateIcon();
			return;
		}
		const stopReason = lastAssistantMessage(event.messages)?.stopReason;
		if (stopReason === "error") {
			setLifecycle("error");
			if (!errorNotified) playSound("error");
			return;
		}
		if (stopReason === "aborted") {
			setLifecycle("done");
			return;
		}
		setLifecycle("done");
		playSound(appeared ? "blocked" : "done");
	});

	// Background work drained without waking the session: nothing left to wait for.
	pi.on("session_settled", (_event, ctx) => {
		if (!rootSession(ctx) || lifecycle !== "waiting") return;
		setLifecycle("done");
	});

	// Runs in every instance, incl. in-process subagents (no rootSession check): worker/nested sessions never
	// register, so with no registration this is a no-op.
	pi.on("tool_result", event => {
		if (event.toolName !== "bash" || !enabled()) return;
		const { input, isError, details } = event as BashToolResultEvent;
		const verb = typeof input.command === "string" ? testCommandVerb(input.command) : undefined;
		if (!verb || details?.timedOut || details?.async?.state === "running") return;
		const passed = !isError && details?.exitCode === undefined;
		shared.registrations.at(-1)?.onTestResult(testResultToken(verb, passed));
	});
}
