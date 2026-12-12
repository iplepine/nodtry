// scripts/stats/cohort_funnel.js against the Firestore emulator: the queries
// it runs and the documents it reads. The math itself is covered in
// functions/test/cohortFunnel.test.js. Run from rules-tests/: npm run emulators:stats
const {describe, it, before} = require("node:test");
const assert = require("node:assert/strict");
const path = require("node:path");
const {execFile} = require("node:child_process");
const {promisify} = require("node:util");
const admin = require("firebase-admin");

const PROJECT_ID = "demo-duounwan";
if (admin.apps.length === 0) admin.initializeApp({projectId: PROJECT_ID});
const db = admin.firestore();
const {Timestamp} = admin.firestore;

const SCRIPT = path.join(__dirname, "..", "..", "scripts", "stats", "cohort_funnel.js");
const HOUR = 60 * 60 * 1000;
const DAY = 24 * HOUR;
const stamp = (ms) => Timestamp.fromMillis(ms);

async function funnel(args = []) {
    const {stdout} = await promisify(execFile)(process.execPath,
        [SCRIPT, "--project", PROJECT_ID, ...args], {env: process.env});
    return stdout;
}

describe("cohort_funnel.js", () => {
    // Everyone joined 20 days ago, so every window has passed.
    const joined = Date.now() - 20 * DAY;

    before(async () => {
        const batch = db.batch();
        const user = (uid, createdAtMs = joined) =>
            batch.set(db.doc(`users/${uid}`), {createdAt: stamp(createdAtMs), displayName: "숨김"});
        user("cf_inviter");
        user("cf_invitee");
        user("cf_solo");
        user("cf_unlinked");
        user("cf_old", joined - 400 * DAY); // before any --weeks window
        batch.set(db.doc("users/cf_no_date"), {displayName: "createdAt 없음"});

        // inviter ↔ invitee: shared after 1h, linked after 5h (two docs per pair).
        batch.set(db.doc("invites/cf_inviter"),
            {inviterUid: "cf_inviter", code: "AAAAAAAA", createdAt: stamp(joined + HOUR), shareCount: 1});
        batch.set(db.doc("relations/cf_r1"), {managerId: "cf_inviter", executorId: "cf_invitee",
            status: "active", createdAt: stamp(joined + 5 * HOUR)});
        batch.set(db.doc("relations/cf_r2"), {managerId: "cf_invitee", executorId: "cf_inviter",
            status: "active", createdAt: stamp(joined + 5 * HOUR), connectedAt: stamp(joined + 5 * HOUR)});
        // Unlinked since: only the server's stamp on the invite doc remains.
        batch.set(db.doc("invites/cf_unlinked"), {inviterUid: "cf_unlinked", code: "BBBBBBBB",
            createdAt: stamp(joined + 2 * HOUR), connectedAt: stamp(joined + 30 * HOUR), shareCount: 2});
        // Shared, nobody came.
        batch.set(db.doc("invites/cf_solo"),
            {inviterUid: "cf_solo", code: "CCCCCCCC", createdAt: stamp(joined + DAY), shareCount: 1});

        batch.set(db.doc("plans/cf_p1"), {userId: "cf_inviter", createdAt: stamp(joined + 6 * HOUR)});
        batch.set(db.doc("plans/cf_p2"), {userId: "cf_solo", createdAt: stamp(joined + 9 * DAY)});

        const action = (id, userId, type, atMs) =>
            batch.set(db.doc(`actions/${id}`), {userId, type, planId: "cf_p1", createdAt: stamp(atMs)});
        action("cf_a1", "cf_inviter", "done", joined + 8 * HOUR);
        action("cf_a2", "cf_inviter", "done", joined + DAY);
        action("cf_a3", "cf_inviter", "done", joined + 8 * DAY);
        action("cf_a4", "cf_invitee", "done", joined + 2 * DAY);
        action("cf_a5", "cf_solo", "skip", joined + DAY); // not a workout
        await batch.commit();
    });

    it("prints the funnel of the seeded cohort as JSON", async () => {
        const report = JSON.parse(await funnel(["--weeks", "8", "--json"]));
        const total = report.rows.at(-1);
        assert.equal(total.week, "total");
        // cf_old is outside the window and cf_no_date has no signup time.
        assert.equal(total.signups, 4);
        assert.deepEqual(total.shared72h, {hit: 3, of: 4});
        assert.deepEqual(total.connected72h, {hit: 3, of: 4});
        assert.deepEqual(total.connected7d, {hit: 3, of: 4});
        assert.deepEqual(total.inviteToConnect72h, {hit: 2, of: 3});
        assert.deepEqual(total.firstPlan7d, {hit: 1, of: 4});
        assert.deepEqual(total.firstDone7d, {hit: 2, of: 4});
        assert.deepEqual(total.doneDays1to6, {hit: 2, of: 4});
        assert.deepEqual(total.doneDays7to13, {hit: 1, of: 4});
        assert.deepEqual(total.linkedFirstDone7d, {hit: 2, of: 3});
        assert.deepEqual(total.soloFirstDone7d, {hit: 0, of: 1});
        assert.equal(report.rows.slice(0, -1).reduce((sum, row) => sum + row.signups, 0), 4);
    });

    it("prints tables without any uid or code", async () => {
        const out = await funnel(["--weeks", "8"]);
        assert.match(out, /\| 합계 \| 4 \| 3\/4 \(75%\) \|/);
        assert.match(out, /초대→연결 72h/);
        assert.doesNotMatch(out, /cf_|AAAAAAAA|숨김/);
    });

    it("rejects a bad --weeks", async () => {
        await assert.rejects(funnel(["--weeks", "0"]), /--weeks must be a whole number/);
    });
});
