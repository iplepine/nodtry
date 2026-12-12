#!/usr/bin/env node
/*
 * Signup-cohort funnel (read-only): of the people who joined in each week,
 * how many shared an invite, got a partner, made a promise, logged a workout
 * and came back. Answers what GA4's event counts cannot: the same people
 * followed through the steps (docs/go-to-market/RETENTION_METRICS.md).
 *
 *   node scripts/stats/cohort_funnel.js --project <projectId> [--weeks 8] [--json]
 *
 * The math and its limits are in functions/src/cohortFunnel.ts (shared with
 * the tests). Every figure is "hit/of (rate)": `of` only counts people whose
 * window has passed, and "–" means nobody's has. Weeks start on Monday,
 * Asia/Seoul.
 *
 * Reads users, relations, invites, plans and done actions. Writes nothing.
 * Prints counts only: no uid, name or code leaves the script.
 *
 * Credentials: Application Default Credentials
 * (`gcloud auth application-default login`) or GOOGLE_APPLICATION_CREDENTIALS.
 * Against the emulator: FIRESTORE_EMULATOR_HOST=127.0.0.1:8080 ... --project demo-duounwan
 *
 * firebase-admin and the shared helpers come from functions/
 * (run `npm ci && npm run build` there first).
 */
"use strict";

const {admin, loadFunctionsLib, paged} = require("../migrations/lib");

const {cohortFunnel, formatRate, seoulWeekKey} = loadFunctionsLib("cohortFunnel");

const DAY_MS = 24 * 60 * 60 * 1000;

const COLUMNS = [
    ["shared72h", "초대 공유 72h"],
    ["connected72h", "연결 72h"],
    ["connected7d", "연결 7일"],
    ["inviteToConnect72h", "초대→연결 72h"],
    ["firstPlan7d", "첫 약속 7일"],
    ["firstDone7d", "첫 운동 7일"],
    ["doneDay1", "다음 날 운동"],
    ["doneDays1to6", "1~6일차 운동"],
    ["doneDays7to13", "7~13일차 운동"],
];
const SPLIT_COLUMNS = [
    ["linkedFirstDone7d", "연결: 첫 운동 7일"],
    ["soloFirstDone7d", "혼자: 첫 운동 7일"],
    ["linkedDoneDays7to13", "연결: 7~13일차 운동"],
    ["soloDoneDays7to13", "혼자: 7~13일차 운동"],
];

function usage() {
    return "Usage: node scripts/stats/cohort_funnel.js --project <projectId> [--weeks 8] [--json]";
}

function parseArgs(argv) {
    const args = {project: null, weeks: 8, json: false, help: false};
    for (let i = 0; i < argv.length; i++) {
        const arg = argv[i];
        if (arg === "--project") args.project = argv[++i];
        else if (arg.startsWith("--project=")) args.project = arg.slice("--project=".length);
        else if (arg === "--weeks") args.weeks = Number(argv[++i]);
        else if (arg.startsWith("--weeks=")) args.weeks = Number(arg.slice("--weeks=".length));
        else if (arg === "--json") args.json = true;
        else if (arg === "--help" || arg === "-h") args.help = true;
        else throw new Error(`Unknown argument: ${arg}`);
    }
    if (!Number.isInteger(args.weeks) || args.weeks < 1 || args.weeks > 52) {
        throw new Error("--weeks must be a whole number from 1 to 52");
    }
    return args;
}

function openDb(args) {
    admin.initializeApp({projectId: args.project});
    return admin.firestore();
}

const millis = (value) => (value && typeof value.toMillis === "function" ? value.toMillis() : null);

function keepEarliest(map, uid, ms) {
    if (typeof uid !== "string" || !uid || ms === null) return;
    const known = map.get(uid);
    if (known === undefined || ms < known) map.set(uid, ms);
}

async function loadInput(db, sinceMs, nowMs) {
    const since = admin.firestore.Timestamp.fromMillis(sinceMs);

    const users = [];
    for await (const doc of paged(db.collection("users").select("createdAt"))) {
        const createdAtMs = millis(doc.get("createdAt"));
        if (createdAtMs !== null) users.push({uid: doc.id, createdAtMs});
    }

    // A link: the relation docs that still exist (both people), and the
    // server's stamp on the inviter's invite doc (survives an unlink).
    const connectedMs = new Map();
    for await (const doc of paged(db.collection("relations")
        .select("managerId", "executorId", "createdAt", "connectedAt"))) {
        const linkedAt = millis(doc.get("connectedAt")) ?? millis(doc.get("createdAt"));
        keepEarliest(connectedMs, doc.get("managerId"), linkedAt);
        keepEarliest(connectedMs, doc.get("executorId"), linkedAt);
    }
    const firstShareMs = new Map();
    for await (const doc of paged(db.collection("invites").select("createdAt", "connectedAt"))) {
        keepEarliest(firstShareMs, doc.id, millis(doc.get("createdAt")));
        keepEarliest(connectedMs, doc.id, millis(doc.get("connectedAt")));
    }

    const firstPlanMs = new Map();
    const plans = await db.collection("plans").where("createdAt", ">=", since).select("userId", "createdAt").get();
    for (const doc of plans.docs) keepEarliest(firstPlanMs, doc.get("userId"), millis(doc.get("createdAt")));

    const doneMs = new Map();
    const done = await db.collection("actions").where("type", "==", "done").where("createdAt", ">=", since)
        .select("userId", "createdAt").get();
    for (const doc of done.docs) {
        const uid = doc.get("userId");
        const at = millis(doc.get("createdAt"));
        if (typeof uid !== "string" || at === null) continue;
        if (!doneMs.has(uid)) doneMs.set(uid, []);
        doneMs.get(uid).push(at);
    }

    return {
        input: {users, firstShareMs, connectedMs, firstPlanMs, doneMs, nowMs},
        read: {users: users.length, relations: connectedMs.size, invites: firstShareMs.size,
            plans: plans.size, doneActions: done.size},
    };
}

function table(rows, columns) {
    const header = ["가입 주(월요일)", "가입", ...columns.map(([, label]) => label)];
    const lines = [`| ${header.join(" | ")} |`, `|${header.map(() => "---").join("|")}|`];
    for (const row of rows) {
        const week = row.week === "total" ? "합계" : row.week;
        lines.push(`| ${[week, row.signups, ...columns.map(([key]) => formatRate(row[key]))].join(" | ")} |`);
    }
    return lines.join("\n");
}

async function main() {
    const args = parseArgs(process.argv.slice(2));
    if (args.help || !args.project) {
        console.log(usage());
        process.exit(args.help ? 0 : 1);
    }
    const nowMs = Date.now();
    // The Monday (Asia/Seoul) that starts the oldest of the last `weeks` weeks.
    const thisMonday = Date.parse(`${seoulWeekKey(nowMs)}T00:00:00+09:00`);
    const sinceMs = thisMonday - (args.weeks - 1) * 7 * DAY_MS;

    const db = openDb(args);
    const {input, read} = await loadInput(db, sinceMs, nowMs);
    const rows = cohortFunnel(input, sinceMs);

    if (args.json) {
        console.log(JSON.stringify({project: args.project, generatedAt: new Date(nowMs).toISOString(),
            since: new Date(sinceMs).toISOString(), read, rows}, null, 2));
        return;
    }
    console.log(`Project: ${args.project} (read-only)`);
    console.log(`기준 시각: ${new Date(nowMs).toISOString()} · 가입 ${new Date(sinceMs).toISOString()} 이후`);
    console.log(`읽은 문서: ${JSON.stringify(read)}`);
    console.log("\n" + table(rows, COLUMNS));
    console.log("\n짝꿍 연결(가입 7일 안) 여부별\n");
    console.log(table(rows, SPLIT_COLUMNS));
    console.log("\n값은 해당/대상 (비율). 대상은 측정 기간이 지난 사람만 센다. –는 아직 기간이 지난 사람이 없다는 뜻.");
}

main().catch((error) => {
    console.error(error.message || error);
    process.exit(1);
});
