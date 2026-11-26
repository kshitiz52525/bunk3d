// The Hustle adapter against staging. Creates its own campus, brand, gigs and users, and deletes them all.
// It deliberately never lets an earning reach Payable: that posts to the money ledger, which is append only and
// could not be cleaned up. Escrow, ledger and payout paths are covered by packages/db/tests/050_hustle.sql.
// Left behind by design: append-only audit_log rows and the ERN/dispute number counters.
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { createClient, type SupabaseClient } from '@supabase/supabase-js';
import { createSupabaseHustle } from '../src/supabase/hustle';
import { HustleError, type HustleApi } from '../src/contract';

const URL = process.env.SUPABASE_URL!;
const ANON = process.env.SUPABASE_ANON_KEY!;
const SERVICE = process.env.SUPABASE_SERVICE_ROLE_KEY!;
if (!URL || !ANON || !SERVICE) throw new Error('Run through packages/db/live.mjs (needs SUPABASE_URL, SUPABASE_ANON_KEY, SUPABASE_SERVICE_ROLE_KEY)');

const stamp = Date.now().toString(36);
const noSession = { auth: { persistSession: false, autoRefreshToken: false } };
const admin = createClient(URL, SERVICE, noSession);
const users: string[] = [];
let campusId = '';
let campusLow = '';
let brandId = '';
const gigIds: string[] = [];

function ok<T>(r: { data: T; error: { message: string } | null }): T {
  if (r.error) throw new Error(r.error.message);
  return r.data;
}

async function account(tag: string, staff = false) {
  const email = `live-hustle-${tag}-${stamp}@bunk3d-test.example`;
  const password = `Pw-${stamp}-${tag}-aA1!`;
  const { data, error } = await admin.auth.admin.createUser({ email, password, email_confirm: true, app_metadata: staff ? { staff: 'true' } : {} });
  if (error) throw error;
  users.push(data.user.id);
  const client = createClient(URL, ANON, noSession);
  const { error: e2 } = await client.auth.signInWithPassword({ email, password });
  if (e2) throw e2;
  return { client, id: data.user.id, api: createSupabaseHustle({ client }) };
}

async function student(tag: string, campus: string, name: string) {
  const a = await account(tag);
  ok(await admin.from('users').update({ campus_id: campus, verified_status: 'verified', onboarding: 'done' }).eq('id', a.id));
  ok(await admin.from('profiles').insert({ user_id: a.id, campus_id: campus, name, username: `lh${tag}${stamp}`, degree: 'B.Tech', dept: 'CSE', year: '3rd' }));
  return a;
}

const rejects = async (p: Promise<unknown>, code: string) => {
  const e = await p.then(() => null, (x: unknown) => x);
  expect(e).toBeInstanceOf(HustleError);
  expect((e as HustleError).code).toBe(code);
};

let sana: { client: SupabaseClient; id: string; api: HustleApi };
let dev: typeof sana;
let low: typeof sana;
let staff: typeof sana;

beforeAll(async () => {
  const campus = (slug: string, wave: number) =>
    admin.from('campuses').insert({ slug, short: 'LH', name: `Live Hustle ${slug}`, city: 'Test', verify_method: 'id', status: 'waitlist', wave, seed: true }).select('id').single();
  campusId = ok(await campus(`lh3-${stamp}`, 3))!.id;
  campusLow = ok(await campus(`lh2-${stamp}`, 2))!.id;
  brandId = ok(await admin.from('brands').insert({ name: `Live Test Brand ${stamp}`, short: 'LTB', verified: true, seed: true }).select('id').single())!.id;
  for (const title of ['Live test gig A', 'Live test gig B']) {
    const g = ok(await admin.from('gigs').insert({
      brand_id: brandId, payer_name: 'Live Test Brand (sample)', payer_short: 'LTB', payer_label: 'brand', cat: 'campus', title: `${title} ${stamp}`,
      pay_paise: 120000, kind: 'paid', deliverables: ['Test work'], milestones: ['Only step'], reviewer_name: 'Reviewer', reviewer_role: 'lead', status: 'open', seed: true,
    }).select('id').single())!;
    gigIds.push(g.id);
    ok(await admin.from('gig_campuses').insert([{ gig_id: g.id, campus_id: campusId }, { gig_id: g.id, campus_id: campusLow }]));
  }
  sana = await student('s', campusId, 'Sana Kapoor');
  dev = await student('d', campusId, 'Dev Rao');
  low = await student('w', campusLow, 'Low Wave');
  staff = await account('b', true);
  ok(await admin.from('staff_members').insert({ user_id: staff.id, name: 'Live Brand Staff', role: 'brand_owner', brand_id: brandId }));
});

afterAll(async () => {
  for (const id of users) await admin.auth.admin.deleteUser(id); // cascades applications, earnings, payout rows, listings
  if (gigIds.length) await admin.from('gigs').delete().in('id', gigIds);
  if (brandId) await admin.from('brands').delete().eq('id', brandId);
  for (const id of [campusId, campusLow].filter(Boolean)) await admin.from('campuses').delete().eq('id', id);
  const { count } = await admin.from('gigs').select('*', { count: 'exact', head: true }).eq('brand_id', brandId);
  expect(count).toBe(0);
  const left = await admin.from('users').select('*', { count: 'exact', head: true }).in('id', users);
  expect(left.count).toBe(0);
});

describe('wave gate and anonymous access', () => {
  it('a wave 2 campus has no Hustle', async () => {
    await expect(low.api.listGigs('for-you')).rejects.toThrow('wave_locked');
    await expect(low.api.getBag()).rejects.toThrow('wave_locked');
    expect((await low.client.from('gigs').select('id')).data).toEqual([]);
  });
  it('anonymous callers get nothing', async () => {
    const anon = createClient(URL, ANON, noSession);
    expect((await anon.from('gigs').select('id')).error).toBeTruthy();
    await expect(createSupabaseHustle({ client: anon }).listGigs('for-you')).rejects.toThrow();
  });
});

describe('gig to Pending earning', () => {
  let workId = '';
  const file = [{ name: 'work.zip', sizeLabel: '1 MB' }];
  it('shows take-home with fee and GST as separate lines', async () => {
    const g = (await sana.api.listGigs('for-you')).find((x) => x.id === gigIds[0])!;
    expect(g.takeHome).toMatchObject({ payPaise: 120000, feePaise: 1000, gstPaise: 180, takeHomePaise: 118820 });
    await rejects(sana.api.getGig('not-a-uuid'), 'not_found');
  });
  it('refuses without acceptance, then locks the fee', async () => {
    const base = { gigId: gigIds[0]!, pitch: 'hi', portfolioIds: [], availability: 'yes' as const };
    await rejects(sana.api.applyToGig({ ...base, scopeAccepted: false }), 'scope_not_accepted');
    const app = await sana.api.applyToGig({ ...base, scopeAccepted: true });
    expect(app).toMatchObject({ status: 'applied', costToApplyPaise: 0, replyDays: null });
    workId = app.id;
    await rejects(sana.api.applyToGig({ ...base, scopeAccepted: true }), 'already_applied');
    expect((await sana.api.workCounts()).applied).toBe(1);
  });
  it('only the publisher can pick and review', async () => {
    expect((await sana.client.rpc('hustle_publisher_set_application', { p_app: workId, p_status: 'selected' })).error).toBeTruthy();
    ok(await staff.client.rpc('hustle_publisher_set_application', { p_app: workId, p_status: 'selected' }));
    expect((await sana.api.getWorkspace(workId)).milestones).toEqual([{ label: 'Only step', done: false }]);
    await rejects(sana.api.submitProof(workId, { note: '', files: file }), 'milestones_incomplete');
    await sana.api.toggleMilestone(workId, 0);
    await rejects(sana.api.submitProof(workId, { note: '', files: [] }), 'proof_files_required');
    const p = await sana.api.submitProof(workId, { note: 'done', files: file });
    expect(p.reviewDeadlineAtMs! - p.submittedAtMs!).toBe(3 * 86400_000);
    expect((await sana.client.rpc('hustle_publisher_review', { p_app: workId, p_action: 'approve' })).error).toBeTruthy();
    expect((await sana.client.from('applications').update({ status: 'approved' }).eq('id', workId)).error).toBeTruthy();
  });
  it('approval creates a Pending earning nobody else can read', async () => {
    ok(await staff.client.rpc('hustle_publisher_review', { p_app: workId, p_action: 'approve' }));
    const proof = await sana.api.getProof(workId);
    const e = await sana.api.getEarning(proof.earningId!);
    expect(e).toMatchObject({ stage: 'pending', grossPaise: 120000, feePaise: 1000, gstPaise: 180, netPaise: 118820 });
    expect((await sana.api.getBag()).states.find((s) => s.stage === 'pending')!.paise).toBe(118820);
    expect((await dev.client.from('earnings').select('id')).data).toEqual([]);
    expect((await sana.client.from('earnings').update({ stage: 'payable' }).eq('id', e.id)).error).toBeTruthy();
    expect((await sana.client.from('ledger_entries').select('id')).data).toEqual([]);
  });
  it('reject, dispute and evidence', async () => {
    const app = await sana.api.applyToGig({ gigId: gigIds[1]!, pitch: '', portfolioIds: [], availability: 'part', scopeAccepted: true });
    ok(await staff.client.rpc('hustle_publisher_set_application', { p_app: app.id, p_status: 'selected' }));
    await sana.api.toggleMilestone(app.id, 0);
    await sana.api.submitProof(app.id, { note: '', files: file });
    ok(await staff.client.rpc('hustle_publisher_review', { p_app: app.id, p_action: 'reject', p_note: 'Ran short.' }));
    const d = await sana.api.openDispute(app.id);
    expect(d).toMatchObject({ inEscrow: true, feeChargedPaise: 0, canAddEvidence: true, rejectionReason: 'Ran short.' });
    expect(await sana.api.addDisputeEvidence(app.id, { statement: 'I was there.', attachments: ['a.jpg'] })).toMatchObject({ status: 'evidence_received' });
    expect((await sana.api.getBag()).disputedPaise).toBe(120000);
  });
});

describe('payout setup', () => {
  it('stores only a masked PAN and cannot confirm its own penny drop', async () => {
    await rejects(sana.api.verifyUpi('sana@okaxis'), 'payout_setup_required');
    await rejects(sana.api.verifyPan('nope'), 'invalid_pan');
    const s = await sana.api.verifyPan('abcde1234f');
    expect(s.steps[0]!.summary).toContain('ABCDE••••F');
    expect(JSON.stringify((await sana.client.from('payout_methods').select('*')).data)).not.toContain('1234');
    expect((await sana.client.rpc('hustle_payout_pan', { p_user: sana.id })).error).toBeTruthy();
    await rejects(sana.api.withdraw({ amountPaise: 10000, speed: 'standard' }), 'payout_setup_required');
    // Works whether or not the payouts function is deployed in test mode.
    await sana.api.verifyUpi('sana@okaxis').catch((e) => expect(e).toBeInstanceOf(HustleError));
    expect((await sana.client.rpc('hustle_confirm_penny_drop', { p_user: sana.id, p_upi: 'sana@okaxis', p_ok: true, p_ref: 'x' })).error).toBeTruthy();
    if (!(await sana.api.getPayoutSetup()).upiId) ok(await admin.rpc('hustle_confirm_penny_drop', { p_user: sana.id, p_upi: 'sana@okaxis', p_ok: true, p_ref: 'live' }));
    expect(await sana.api.agreePayoutConsent()).toMatchObject({ complete: true, upiId: 'sana@okaxis' });
    await rejects(sana.api.withdraw({ amountPaise: 10000, speed: 'standard' }), 'above_payable');
    expect(await sana.api.quoteWithdrawal({ amountPaise: 5000, speed: 'instant' })).toMatchObject({ feePaise: 1500, ok: false, error: 'below_minimum' });
  });
});

describe('fees, history, tax', () => {
  it('matches the section 4 examples', async () => {
    expect(await dev.api.calculateTakeHome({ payPaise: 80000, kind: 'club', lifetimePaise: 640000 })).toMatchObject({ feePaise: 2000, gstPaise: 360, takeHomePaise: 77640 });
    expect((await dev.api.getFeeCalcOptions()).levels.map((l) => l.key)).toEqual(['first', 'earned', 'pro']);
    expect((await sana.api.listHistory('earnings')).length).toBe(1);
    expect(await sana.api.getTaxSummary()).toMatchObject({ tdsDeductedPaise: 0, certificateIssued: false });
    expect((await sana.api.downloadTaxCertificate()).fileName).toContain('bunk3d-tds-FY');
  });
});

describe('swap and portfolio', () => {
  it('lists under the real name, own campus only, banned items refused', async () => {
    const base = { pricePaise: 10000, negotiable: false, condition: 'Used' as const, category: 'Gear' as const, photoCount: 0 };
    await rejects(sana.api.createListing({ ...base, title: 'Air gun' }), 'banned_item');
    const l = await sana.api.createListing({ ...base, title: `Live test kit ${stamp}` });
    expect(l).toMatchObject({ sellerName: 'Sana K.', mine: true });
    expect((await dev.api.listListings('All')).map((x) => x.id)).toContain(l.id);
    expect((await dev.api.getListing(l.id)).mine).toBe(false);
    await rejects(dev.api.markListingSold(l.id), 'not_found');
    expect((await sana.api.markListingSold(l.id)).sold).toBe(true);
    expect((await dev.api.listListings('All')).map((x) => x.id)).not.toContain(l.id);
  });
  it('portfolio never shows money', async () => {
    const p = await sana.api.getPortfolio();
    expect(p.payerRating).toBeNull();
    expect(JSON.stringify(p)).not.toMatch(/paise|earn/i);
    expect((await sana.api.setPortfolioPublic(true)).publicLink).toBe(true);
    expect(await sana.api.toggleSaveGig(gigIds[0]!)).toBe(true);
  });
});
