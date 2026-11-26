// The Hustle on Supabase. Every figure, state and permission is decided by the database functions in
// 20261126000500_hustle.sql; this file only calls them and turns their error codes into HustleError.
import { BANNED_COPY, formatPaise, type BannedReason } from '@bunk3d/core';
import {
  HustleError,
  type Application, type ApplyPreview, type Bag, type Dispute, type DisputeView, type Earning, type FeeCalcOptions, type FeeQuoteView, type GigCard,
  type GigDetail, type HistoryRow, type HustleApi, type HustleErrorCode, type PayoutSetup, type Portfolio, type ProofView, type SwapListing,
  type TaxSummary, type WithdrawOptions, type WithdrawQuoteView, type Withdrawal, type WorkItem, type WorkTab, type Workspace,
} from '../contract';
import type { AdapterDeps } from './common';

type Messages = Partial<Record<HustleErrorCode, string>>;
type DbError = { message?: string; code?: string; hint?: string | null };

const MESSAGES: Record<HustleErrorCode, string> = {
  scope_not_accepted: 'Accept the scope and pay before you apply. No work starts until you do.',
  already_applied: 'You already applied to this gig.',
  gig_full: 'No slots left on this gig.',
  milestones_incomplete: 'Finish every milestone before you submit.',
  proof_files_required: 'Add the files the brief asks for.',
  not_in_state: 'This work can’t be edited right now.',
  evidence_window_closed: 'The 48 hour window for evidence has closed.',
  cannot_open_dispute: 'You can open a dispute only after the payer rejects your work.',
  payout_setup_required: 'Finish payout setup before your first withdrawal.',
  invalid_pan: 'That PAN doesn’t look right. It is 5 letters, 4 digits, 1 letter.',
  invalid_upi: 'That UPI ID doesn’t look right. It looks like name@bank.',
  below_minimum: 'The minimum withdrawal is ₹100.',
  above_payable: 'That’s more than your Payable balance.',
  banned_item: 'That can’t be listed on Swap.',
  invalid_listing: 'Add a title and a price.',
  not_found: 'Not found',
};

function toError(e: DbError, messages: Messages): Error {
  // An id that is not a uuid cannot exist.
  const code = (e.code === '22P02' ? 'not_found' : e.message) as HustleErrorCode;
  if (code === 'banned_item' && e.hint) return new HustleError(code, BANNED_COPY[e.hint as BannedReason] ?? MESSAGES.banned_item);
  if (Object.prototype.hasOwnProperty.call(MESSAGES, code)) return new HustleError(code, messages[code] ?? MESSAGES[code]);
  if (e.message === 'not_authenticated') return new Error('Not signed in');
  return new Error(e.message ?? 'request failed');
}

export function createSupabaseHustle({ client }: AdapterDeps): HustleApi {
  async function call<T>(fn: string, args?: Record<string, unknown>, messages: Messages = {}): Promise<T> {
    const { data, error } = await client.rpc(fn, args);
    if (error) throw toError(error, messages);
    return data as T;
  }

  const gone = (what: string): Messages => ({ not_found: `That ${what} is gone.` });
  const WORK = gone('work');

  // One key per withdrawal the student is trying to make: kept while the outcome is unknown (network failure),
  // so a retry can never move the money twice.
  const pendingKeys = new Map<string, string>();
  const newKey = () => `app-${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 12)}`;

  const getPortfolio = () => call<Portfolio>('hustle_get_portfolio');

  return {
    listGigs: (filter) => call<GigCard[]>('hustle_list_gigs', { p_filter: filter }),
    getGig: (id) => call<GigDetail>('hustle_get_gig', { p_gig: id }, gone('gig')),
    toggleSaveGig: (id) => call<boolean>('hustle_toggle_save_gig', { p_gig: id }, gone('gig')),
    previewApplication: (gigId) => call<ApplyPreview>('hustle_preview_application', { p_gig: gigId }, gone('gig')),
    applyToGig: (i) =>
      call<Application>('hustle_apply', {
        p_gig: i.gigId, p_pitch: i.pitch, p_portfolio: i.portfolioIds, p_availability: i.availability, p_scope_accepted: i.scopeAccepted,
      }, gone('gig')),

    listMyWork: (tab) => call<WorkItem[]>('hustle_list_work', { p_tab: tab }),
    workCounts: () => call<Record<WorkTab, number>>('hustle_work_counts'),
    getWorkspace: (workId) => call<Workspace>('hustle_get_workspace', { p_work: workId }, { ...WORK, not_in_state: 'The workspace opens once you are picked.' }),
    toggleMilestone: (workId, index) => call<Workspace>('hustle_toggle_milestone', { p_work: workId, p_index: index }, WORK),
    getProof: (workId) => call<ProofView>('hustle_get_proof', { p_work: workId }, WORK),
    saveProofDraft: (workId, i) => call<ProofView>('hustle_save_proof_draft', { p_work: workId, p_note: i.note, p_files: i.files }, WORK),
    submitProof: (workId, i) =>
      call<ProofView>('hustle_submit_proof', { p_work: workId, p_note: i.note, p_files: i.files }, { ...WORK, not_in_state: 'This work can’t be submitted right now.' }),
    getDispute: (workId) => call<DisputeView>('hustle_get_dispute', { p_work: workId }, WORK),
    openDispute: (workId) => call<Dispute>('hustle_open_dispute', { p_work: workId }, WORK),
    addDisputeEvidence: (workId, i) =>
      call<Dispute>('hustle_add_dispute_evidence', { p_work: workId, p_statement: i.statement, p_attachments: i.attachments },
        { ...WORK, not_in_state: 'There is no open dispute for this work.' }),

    getBag: () => call<Bag>('hustle_get_bag'),
    getEarning: (id) => call<Earning>('hustle_get_earning', { p_earning: id }, gone('earning')),
    getPayoutSetup: () => call<PayoutSetup>('hustle_get_payout_setup'),
    verifyPan: (pan) => call<PayoutSetup>('hustle_verify_pan', { p_pan: pan }),
    async verifyUpi(upiId) {
      const started = await call<PayoutSetup>('hustle_start_upi', { p_upi: upiId }, { payout_setup_required: 'Verify your PAN first.' });
      if (started.upiId === upiId.trim()) return started;
      // The Rs 1 penny drop is sent and confirmed by the server; the app can only ask for it.
      const { data, error } = await client.functions.invoke('payouts', { body: { action: 'penny_drop' } });
      if (!error && data?.ok && data.verified === false) throw new HustleError('invalid_upi', 'We couldn’t send ₹1 to that UPI ID. Check it and try again.');
      const after = await call<PayoutSetup>('hustle_get_payout_setup');
      if (!after.upiId) throw new HustleError('payout_setup_required', 'The ₹1 test credit isn’t confirmed yet. Try again in a bit.');
      return after;
    },
    agreePayoutConsent: () => call<PayoutSetup>('hustle_agree_payout_consent', undefined, { payout_setup_required: 'Verify your UPI ID first.' }),
    getWithdrawOptions: () => call<WithdrawOptions>('hustle_get_withdraw_options'),
    quoteWithdrawal: (i) => call<WithdrawQuoteView>('hustle_quote_withdrawal', { p_amount_paise: i.amountPaise, p_speed: i.speed }),
    async withdraw(i) {
      const intent = `${i.amountPaise}:${i.speed}`;
      const key = pendingKeys.get(intent) ?? newKey();
      pendingKeys.set(intent, key);
      const { data, error } = await client.rpc('hustle_withdraw', { p_amount_paise: i.amountPaise, p_speed: i.speed, p_key: key });
      if (error) {
        if (error.code) pendingKeys.delete(intent); // the database refused it: nothing was moved
        throw toError(error, {});
      }
      pendingKeys.delete(intent);
      return data as Withdrawal;
    },
    getWithdrawal: (id) => call<Withdrawal>('hustle_get_withdrawal', { p_withdrawal: id }, gone('withdrawal')),
    listHistory: (filter) => call<HistoryRow[]>('hustle_list_history', { p_filter: filter }),
    getTaxSummary: () => call<TaxSummary>('hustle_get_tax_summary'),
    async downloadTaxCertificate() {
      const t = await call<TaxSummary>('hustle_get_tax_summary');
      return {
        fileName: `bunk3d-tds-${t.fy.replace(/\s/g, '-')}.txt`,
        text: `Bunk3d TDS statement\n${t.fy}\nTDS deducted under 194-O: ${formatPaise(t.tdsDeductedPaise)}\nForm 16A is issued by Bunk3d when TDS has been deducted.\n`,
      };
    },

    getFeeCalcOptions: () => call<FeeCalcOptions>('hustle_fee_calc_options'),
    calculateTakeHome: (i) => call<FeeQuoteView>('hustle_calculate_take_home', { p_pay_paise: i.payPaise, p_kind: i.kind, p_lifetime_paise: i.lifetimePaise }),

    listListings: (category) => call<SwapListing[]>('hustle_list_listings', { p_category: category }),
    getListing: (id) => call<SwapListing>('hustle_get_listing', { p_listing: id }, gone('listing')),
    createListing: (i) =>
      call<SwapListing>('hustle_create_listing', {
        p_title: i.title, p_price_paise: i.pricePaise, p_negotiable: i.negotiable, p_condition: i.condition, p_category: i.category,
        p_description: i.description ?? '', p_photo_count: i.photoCount,
      }),
    markListingSold: (id) => call<SwapListing>('hustle_mark_listing_sold', { p_listing: id }, { not_found: 'Only the seller can mark a listing sold.' }),

    getPortfolio,
    setPortfolioPublic: (on) => call<Portfolio>('hustle_set_portfolio_public', { p_on: on }),
  };
}
