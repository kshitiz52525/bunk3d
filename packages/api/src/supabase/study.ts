import { attendanceSummary } from '@bunk3d/core';
import type {
  AttendanceOverview, AttendanceToday, Deadline, NoteDetail, NoteSummary, StudyApi, StudyHome, Subject, Timetable, UploadInput, UploadResult,
} from '../contract';
import { fail, rpc, type AdapterDeps } from './common';

// Study on Supabase. Visibility, anonymity, upload rules and deadline confirmation are decided by the database
// (migration 20261126000200); this file only moves files and shapes results.

const BUCKET = 'notes';
const SIGNED_URL_SECONDS = 60 * 60;
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const EXT: Record<string, string> = { 'application/pdf': 'pdf', 'image/jpeg': 'jpg', 'image/png': 'png', 'image/webp': 'webp', 'image/heic': 'heic', 'image/heif': 'heif' };

/** An id that is not a database id can never exist, so it behaves like an unknown one. */
const known = (id: string) => { if (!UUID.test(id)) throw new Error('not_found'); return id; };

type RawAttendance = { dateLabel: string; today: AttendanceToday[]; subjects: { id: string; name: string; attended: number; total: number }[] };
// The percentages and the 75% rule are core `attendanceSummary`; the database only counts classes.
const overview = (r: RawAttendance): AttendanceOverview => ({
  dateLabel: r.dateLabel,
  today: r.today,
  subjects: r.subjects.map((s) => ({ id: s.id, name: s.name, ...attendanceSummary(s.attended, s.total) })),
});

type RawNoteDetail = Omit<NoteDetail, 'files'> & { files: { path: string; mime: string }[] };

export function createSupabaseStudy({ client }: AdapterDeps): StudyApi {
  const call = <T,>(fn: string, args?: Record<string, unknown>) => rpc<T>(client, fn, args);

  return {
    home: () => call<StudyHome>('study_home'),
    subjects: () => call<Subject[]>('study_subjects'),
    async setMySubject(subjectId, mine) { await call('study_set_my_subject', { p_subject: known(subjectId), p_mine: mine }); },
    async getSubject(subjectId) { return UUID.test(subjectId) ? call<Subject | null>('study_subject', { p_subject: subjectId }) : null; },
    async listNotes(q) {
      if (!UUID.test(q.subjectId)) return [];
      return call<NoteSummary[]>('study_list_notes', { p_subject: q.subjectId, p_kind: q.kind, p_sort: q.sort, p_unit: q.unit ?? null, p_exam_year: q.examYear ?? null });
    },
    async getNote(noteId) {
      if (!UUID.test(noteId)) return null;
      const n = await call<RawNoteDetail | null>('study_note', { p_note: noteId });
      if (!n) return null;
      const { files, ...note } = n;
      if (!files.length) return note;
      const signed = await client.storage.from(BUCKET).createSignedUrls(files.map((f) => f.path), SIGNED_URL_SECONDS);
      if (signed.error) fail('getNote', signed.error);
      return { ...note, files: files.map((f, i) => ({ mime: f.mime, url: signed.data?.[i]?.signedUrl ?? '' })).filter((f) => f.url) };
    },
    async toggleUpvote(noteId) { return call('study_toggle_upvote', { p_note: known(noteId) }); },
    async toggleSave(noteId) { return call('study_toggle_save', { p_note: known(noteId) }); },
    savedNotes: () => call<NoteSummary[]>('study_saved_notes'),
    myUploads: () => call<NoteSummary[]>('study_my_uploads'),

    // 1) the database checks the form and gives a random folder, 2) the files go into it, 3) the database publishes
    // what is really there. The folder is random so a file address never says who uploaded it.
    async upload(input: UploadInput): Promise<UploadResult> {
      const { files, ...meta } = input;
      const payload = { ...meta, files: files.map((f) => ({ name: f.name, sizeBytes: f.sizeBytes, mime: f.mime })) };
      const begin = await call<UploadResult | { ok: true; folder: string }>('study_upload_begin', { p_input: payload });
      if (!begin.ok) return begin;
      const { folder } = begin as { ok: true; folder: string };
      if (files.some((f) => !f.uri)) return { ok: false, reason: 'no_file' };

      const done: string[] = [];
      const cleanUp = async () => { if (done.length) await client.storage.from(BUCKET).remove(done); };
      try {
        for (let i = 0; i < files.length; i++) {
          const f = files[i];
          // Bytes, not a Blob: React Native uploads Blobs as empty files.
          const bytes = await (await fetch(f.uri!)).arrayBuffer();
          const path = `${folder}/${i}.${EXT[f.mime] ?? 'bin'}`;
          const up = await client.storage.from(BUCKET).upload(path, bytes, { contentType: f.mime, upsert: false });
          if (up.error) {
            await cleanUp();
            if (/exceeded|too large|maximum/i.test(up.error.message)) return { ok: false, reason: 'too_large', sizeBytes: bytes.byteLength };
            fail('upload', up.error);
          }
          done.push(path);
        }
        const res = await call<UploadResult>('study_upload_finish', { p_folder: folder, p_input: payload });
        if (!res.ok) await cleanUp();
        return res;
      } catch (e) {
        await cleanUp().catch(() => {});
        throw e;
      }
    },

    myTimetable: () => call<Timetable | null>('study_my_timetable'),
    timetables: () => call<Timetable[]>('study_timetables'),
    async adoptTimetable(id) { return call<Timetable>('study_adopt_timetable', { p_id: known(id) }); },
    async setTimetableReminders(on) { await call('study_set_timetable_reminders', { p_on: on }); },
    async attendance() { return overview(await call<RawAttendance>('study_attendance')); },
    async markAttendance(slotId, mark) { return overview(await call<RawAttendance>('study_mark_attendance', { p_slot: slotId, p_mark: mark })); },
    deadlines: () => call<Deadline[]>('study_deadlines'),
    addDeadline: (i) => call<Deadline>('study_add_deadline', { p_type: i.type, p_title: i.title, p_meta: i.meta, p_due: new Date(i.dueAt).toISOString() }),
    async confirmDeadline(id) { return call<Deadline>('study_confirm_deadline', { p_id: known(id) }); },
  };
}
