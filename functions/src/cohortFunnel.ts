// Signup-cohort funnel: of the people who joined in a week, how many shared an
// invite, got a partner, made a promise, logged a workout and came back.
//
// Pure, so it is unit-tested without Firestore. The read-only script
// scripts/stats/cohort_funnel.js loads the documents and prints the table.
//
// Every figure is "hit / of": `of` counts only the people whose window has
// fully passed at `nowMs`, so a young cohort is never read as a low rate.
// Days and weeks are Asia/Seoul calendar days; a cohort is the Monday-started
// week of `users.createdAt`.
//
// What the server data can and cannot say:
// - "Came back" means a done record on a later day. Opening the app without
//   logging a workout is not visible here (that is GA4's retention).
// - Deleted accounts are gone from `users`, so a cohort only holds the people
//   who still have an account.
// - A link is known from the relation docs that still exist and from
//   `invites/{uid}.connectedAt` (inviters only, builds 1.2.0+). An invitee
//   who later unlinked therefore counts as never linked.

const KST_OFFSET_MS = 9 * 60 * 60 * 1000;
const HOUR_MS = 60 * 60 * 1000;
const DAY_MS = 24 * HOUR_MS;

export const SHARE_WINDOW_MS = 72 * HOUR_MS;
export const CONNECT_WINDOW_MS = 72 * HOUR_MS;
export const FIRST_WEEK_MS = 7 * DAY_MS;

export type CohortInput = {
    /** Every account: uid and `users.createdAt`. */
    users: ReadonlyArray<{uid: string; createdAtMs: number}>;
    /** uid → first invite share (`invites/{uid}.createdAt`). */
    firstShareMs: ReadonlyMap<string, number>;
    /** uid → earliest known moment the person had a partner. */
    connectedMs: ReadonlyMap<string, number>;
    /** uid → the person's first promise (`plans.createdAt`). */
    firstPlanMs: ReadonlyMap<string, number>;
    /** uid → the person's done records (`actions.createdAt`, type done). */
    doneMs: ReadonlyMap<string, ReadonlyArray<number>>;
    nowMs: number;
};

/** `hit` of the `of` people whose window has passed. */
export type Rate = {hit: number; of: number};

export type CohortRow = {
    /** Monday (Asia/Seoul) of the signup week, `YYYY-MM-DD`; `total` for the sum. */
    week: string;
    signups: number;
    /** Shared an invite within 72h of joining. */
    shared72h: Rate;
    /** Had a partner within 72h / 7 days of joining. */
    connected72h: Rate;
    connected7d: Rate;
    /** Of those who shared while single: a partner within 72h of the first share. */
    inviteToConnect72h: Rate;
    /** First promise / first done record within 7 days of joining. */
    firstPlan7d: Rate;
    firstDone7d: Rate;
    /** A done record on the day after joining. */
    doneDay1: Rate;
    /** A done record on any of days 1–6 / 7–13 after the signup day. */
    doneDays1to6: Rate;
    doneDays7to13: Rate;
    /** `firstDone7d` and `doneDays7to13`, split by a partner within 7 days. */
    linkedFirstDone7d: Rate;
    soloFirstDone7d: Rate;
    linkedDoneDays7to13: Rate;
    soloDoneDays7to13: Rate;
};

const RATE_KEYS = [
    "shared72h", "connected72h", "connected7d", "inviteToConnect72h", "firstPlan7d", "firstDone7d",
    "doneDay1", "doneDays1to6", "doneDays7to13",
    "linkedFirstDone7d", "soloFirstDone7d", "linkedDoneDays7to13", "soloDoneDays7to13",
] as const;
type RateKey = typeof RATE_KEYS[number];

/** Asia/Seoul calendar day number of an instant (days since 1970-01-01 KST). */
export function seoulDayIndex(ms: number): number {
    return Math.floor((ms + KST_OFFSET_MS) / DAY_MS);
}

/** `YYYY-MM-DD` of the Monday that starts the Asia/Seoul week containing `ms`. */
export function seoulWeekKey(ms: number): string {
    const day = seoulDayIndex(ms);
    // 1970-01-01 was a Thursday: (day + 3) % 7 is 0 on Mondays.
    const monday = day - ((day + 3) % 7);
    return new Date(monday * DAY_MS).toISOString().slice(0, 10);
}

function emptyRow(week: string): CohortRow {
    const row = {week, signups: 0} as CohortRow;
    for (const key of RATE_KEYS) row[key] = {hit: 0, of: 0};
    return row;
}

function tally(row: CohortRow, key: RateKey, matured: boolean, hit: boolean): void {
    if (!matured) return;
    row[key].of += 1;
    if (hit) row[key].hit += 1;
}

/**
 * One row per signup week from `sinceMs` on (oldest first), then a `total`
 * row. People who joined before `sinceMs` are left out.
 */
export function cohortFunnel(input: CohortInput, sinceMs: number): CohortRow[] {
    const {nowMs} = input;
    const today = seoulDayIndex(nowMs);
    const rows = new Map<string, CohortRow>();
    const total = emptyRow("total");

    for (const {uid, createdAtMs} of input.users) {
        if (!(createdAtMs >= sinceMs) || createdAtMs > nowMs) continue;
        const week = seoulWeekKey(createdAtMs);
        let row = rows.get(week);
        if (!row) rows.set(week, row = emptyRow(week));

        const within = (at: number | undefined, from: number, windowMs: number) =>
            at !== undefined && at >= from && at < from + windowMs;
        const passed = (from: number, windowMs: number) => nowMs >= from + windowMs;

        const share = input.firstShareMs.get(uid);
        const linked = input.connectedMs.get(uid);
        const plan = input.firstPlanMs.get(uid);
        const done = input.doneMs.get(uid) ?? [];
        const signupDay = seoulDayIndex(createdAtMs);
        const doneOn = (fromDay: number, toDay: number) => done.some((at) => {
            const day = seoulDayIndex(at) - signupDay;
            return day >= fromDay && day <= toDay;
        });
        const weekPassed = passed(createdAtMs, FIRST_WEEK_MS);
        const linked7d = within(linked, createdAtMs, FIRST_WEEK_MS);
        const firstDone7d = done.some((at) => within(at, createdAtMs, FIRST_WEEK_MS));
        const days7to13Passed = today >= signupDay + 14;
        const done7to13 = doneOn(7, 13);

        for (const target of [row, total]) {
            target.signups += 1;
            tally(target, "shared72h", passed(createdAtMs, SHARE_WINDOW_MS), within(share, createdAtMs, SHARE_WINDOW_MS));
            tally(target, "connected72h", passed(createdAtMs, CONNECT_WINDOW_MS),
                within(linked, createdAtMs, CONNECT_WINDOW_MS));
            tally(target, "connected7d", weekPassed, linked7d);
            // Sharing an invite while already linked is not an invite to convert.
            if (share !== undefined && !(linked !== undefined && linked < share)) {
                tally(target, "inviteToConnect72h", passed(share, CONNECT_WINDOW_MS),
                    within(linked, share, CONNECT_WINDOW_MS));
            }
            tally(target, "firstPlan7d", weekPassed, within(plan, createdAtMs, FIRST_WEEK_MS));
            tally(target, "firstDone7d", weekPassed, firstDone7d);
            tally(target, "doneDay1", today >= signupDay + 2, doneOn(1, 1));
            tally(target, "doneDays1to6", today >= signupDay + 7, doneOn(1, 6));
            tally(target, "doneDays7to13", days7to13Passed, done7to13);
            tally(target, linked7d ? "linkedFirstDone7d" : "soloFirstDone7d", weekPassed, firstDone7d);
            tally(target, linked7d ? "linkedDoneDays7to13" : "soloDoneDays7to13", days7to13Passed, done7to13);
        }
    }

    const weeks = [...rows.values()].sort((a, b) => a.week.localeCompare(b.week));
    return [...weeks, total];
}

/** `3/12 (25%)`, or `–` when nobody's window has passed yet. */
export function formatRate(rate: Rate): string {
    if (rate.of === 0) return "–";
    return `${rate.hit}/${rate.of} (${Math.round((rate.hit / rate.of) * 100)}%)`;
}
