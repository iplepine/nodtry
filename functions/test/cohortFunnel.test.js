const test = require("node:test");
const assert = require("node:assert/strict");
const {cohortFunnel, formatRate, seoulDayIndex, seoulWeekKey} = require("../lib/cohortFunnel");

const HOUR = 60 * 60 * 1000;
const DAY = 24 * HOUR;
const at = (iso) => Date.parse(iso);

/** A funnel input with empty maps; `overrides` fills what a case needs. */
function input(overrides) {
    return {
        users: [],
        firstShareMs: new Map(),
        connectedMs: new Map(),
        firstPlanMs: new Map(),
        doneMs: new Map(),
        nowMs: at("2026-12-31T03:00:00Z"),
        ...overrides,
    };
}

const SINCE = at("2026-11-01T00:00:00Z");

test("seoulWeekKey is the Monday of the Seoul week", () => {
    // 2026-12-07 is a Monday.
    assert.equal(seoulWeekKey(at("2026-12-07T00:00:00+09:00")), "2026-12-07");
    assert.equal(seoulWeekKey(at("2026-12-13T23:59:59+09:00")), "2026-12-07");
    assert.equal(seoulWeekKey(at("2026-12-14T00:00:00+09:00")), "2026-12-14");
    // 15:00Z on Sunday is already Monday in Seoul.
    assert.equal(seoulWeekKey(at("2026-12-06T15:00:00Z")), "2026-12-07");
});

test("seoulDayIndex changes at Seoul midnight", () => {
    assert.equal(
        seoulDayIndex(at("2026-12-07T00:00:00+09:00")) - seoulDayIndex(at("2026-12-06T23:59:59+09:00")), 1);
});

test("a full funnel for one person", () => {
    const joined = at("2026-12-07T10:00:00+09:00");
    const rows = cohortFunnel(input({
        users: [{uid: "a", createdAtMs: joined}],
        firstShareMs: new Map([["a", joined + HOUR]]),
        connectedMs: new Map([["a", joined + 5 * HOUR]]),
        firstPlanMs: new Map([["a", joined + 6 * HOUR]]),
        doneMs: new Map([["a", [joined + 8 * HOUR, joined + DAY, joined + 8 * DAY]]]),
    }), SINCE);

    assert.equal(rows.length, 2);
    const [row, total] = rows;
    assert.equal(row.week, "2026-12-07");
    assert.equal(row.signups, 1);
    for (const key of ["shared72h", "connected72h", "connected7d", "inviteToConnect72h", "firstPlan7d",
        "firstDone7d", "doneDay1", "doneDays1to6", "doneDays7to13", "linkedFirstDone7d", "linkedDoneDays7to13"]) {
        assert.deepEqual(row[key], {hit: 1, of: 1}, key);
    }
    assert.deepEqual(row.soloFirstDone7d, {hit: 0, of: 0});
    assert.deepEqual(row.soloDoneDays7to13, {hit: 0, of: 0});
    assert.equal(total.week, "total");
    assert.deepEqual({...total, week: row.week}, row);
});

test("someone who only signed up counts as a miss once each window has passed", () => {
    const [row] = cohortFunnel(input({
        users: [{uid: "a", createdAtMs: at("2026-12-07T10:00:00+09:00")}],
    }), SINCE);
    for (const key of ["shared72h", "connected72h", "connected7d", "firstPlan7d", "firstDone7d", "doneDay1",
        "doneDays1to6", "doneDays7to13", "soloFirstDone7d", "soloDoneDays7to13"]) {
        assert.deepEqual(row[key], {hit: 0, of: 1}, key);
    }
    // Never shared: not part of the invite conversion.
    assert.deepEqual(row.inviteToConnect72h, {hit: 0, of: 0});
});

test("a window that has not passed yet is left out of the denominator", () => {
    const joined = at("2026-12-07T10:00:00+09:00");
    const [row] = cohortFunnel(input({
        users: [{uid: "a", createdAtMs: joined}],
        doneMs: new Map([["a", [joined + HOUR]]]),
        nowMs: joined + 2 * DAY, // 12/9 10:00 KST
    }), SINCE);
    assert.deepEqual(row.shared72h, {hit: 0, of: 0});
    assert.deepEqual(row.connected72h, {hit: 0, of: 0});
    assert.deepEqual(row.firstDone7d, {hit: 0, of: 0});
    // 12/8 is over, so day 1 can be judged; days 1–6 cannot yet.
    assert.deepEqual(row.doneDay1, {hit: 0, of: 1});
    assert.deepEqual(row.doneDays1to6, {hit: 0, of: 0});
    assert.deepEqual(row.doneDays7to13, {hit: 0, of: 0});
});

test("day 1 is the next Seoul calendar day, not 24 hours later", () => {
    const joined = at("2026-12-07T23:00:00+09:00");
    const [sameDay] = cohortFunnel(input({
        users: [{uid: "a", createdAtMs: joined}],
        doneMs: new Map([["a", [joined + 30 * 60 * 1000]]]), // 23:30 the same day
    }), SINCE);
    assert.deepEqual(sameDay.doneDay1, {hit: 0, of: 1});

    const [nextDay] = cohortFunnel(input({
        users: [{uid: "a", createdAtMs: joined}],
        doneMs: new Map([["a", [joined + 2 * HOUR]]]), // 01:00 on 12/8
    }), SINCE);
    assert.deepEqual(nextDay.doneDay1, {hit: 1, of: 1});
    assert.deepEqual(nextDay.doneDays1to6, {hit: 1, of: 1});
});

test("windows are half-open: exactly 72 hours later is too late", () => {
    const joined = at("2026-12-07T10:00:00+09:00");
    const [row] = cohortFunnel(input({
        users: [{uid: "a", createdAtMs: joined}, {uid: "b", createdAtMs: joined}],
        connectedMs: new Map([["a", joined + 72 * HOUR - 1], ["b", joined + 72 * HOUR]]),
    }), SINCE);
    assert.deepEqual(row.connected72h, {hit: 1, of: 2});
    assert.deepEqual(row.connected7d, {hit: 2, of: 2});
});

test("invite conversion counts from the first share and skips people already linked", () => {
    const joined = at("2026-12-07T10:00:00+09:00");
    const [row] = cohortFunnel(input({
        users: ["quick", "slow", "never", "already"].map((uid) => ({uid, createdAtMs: joined})),
        firstShareMs: new Map([
            ["quick", joined + DAY], ["slow", joined + DAY], ["never", joined + DAY], ["already", joined + DAY],
        ]),
        connectedMs: new Map([
            ["quick", joined + 2 * DAY], // 24h after the share
            ["slow", joined + 5 * DAY], // 96h after the share
            ["already", joined + HOUR], // linked before sharing
        ]),
    }), SINCE);
    assert.deepEqual(row.inviteToConnect72h, {hit: 1, of: 3});
});

test("the solo and linked split uses a partner within 7 days", () => {
    const joined = at("2026-12-07T10:00:00+09:00");
    const [row] = cohortFunnel(input({
        users: ["linked", "late", "solo"].map((uid) => ({uid, createdAtMs: joined})),
        connectedMs: new Map([["linked", joined + DAY], ["late", joined + 9 * DAY]]),
        doneMs: new Map([
            ["linked", [joined + 2 * DAY, joined + 10 * DAY]],
            ["late", [joined + 10 * DAY]],
        ]),
    }), SINCE);
    assert.deepEqual(row.linkedFirstDone7d, {hit: 1, of: 1});
    assert.deepEqual(row.soloFirstDone7d, {hit: 0, of: 2});
    assert.deepEqual(row.linkedDoneDays7to13, {hit: 1, of: 1});
    assert.deepEqual(row.soloDoneDays7to13, {hit: 1, of: 2});
});

test("cohorts are sorted by week, older signups are left out, and total sums the rest", () => {
    const rows = cohortFunnel(input({
        users: [
            {uid: "old", createdAtMs: at("2026-10-20T10:00:00+09:00")},
            {uid: "b", createdAtMs: at("2026-12-08T10:00:00+09:00")},
            {uid: "a", createdAtMs: at("2026-11-30T10:00:00+09:00")},
            {uid: "c", createdAtMs: at("2026-12-13T23:00:00+09:00")},
            {uid: "future", createdAtMs: at("2027-01-05T10:00:00+09:00")},
        ],
    }), SINCE);
    assert.deepEqual(rows.map((row) => [row.week, row.signups]),
        [["2026-11-30", 1], ["2026-12-07", 2], ["total", 3]]);
});

test("formatRate", () => {
    assert.equal(formatRate({hit: 0, of: 0}), "–");
    assert.equal(formatRate({hit: 1, of: 3}), "1/3 (33%)");
    assert.equal(formatRate({hit: 4, of: 4}), "4/4 (100%)");
});
