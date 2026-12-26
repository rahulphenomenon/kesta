import { initializeTestEnvironment, assertSucceeds, assertFails } from '@firebase/rules-unit-testing';
import { collection, doc, setDoc, updateDoc, writeBatch, serverTimestamp, getDoc, getDocs, deleteDoc, query, Timestamp, where } from 'firebase/firestore';
import { readFileSync } from 'node:fs';

const env = await initializeTestEnvironment({
  projectId: 'demo-kesta',
  firestore: { rules: readFileSync(new URL('../firestore.rules', import.meta.url), 'utf8'), host: '127.0.0.1', port: 8080 },
});
let passed = 0, failed = 0;
async function check(name, p) { try { await p; passed++; console.log('ok  ', name); } catch (e) { failed++; console.log('FAIL', name, e.message); } }

const alice = env.authenticatedContext('alice').firestore();
const bob = env.authenticatedContext('bob').firestore();
const lens = env.authenticatedContext('lens1').firestore();
const blockId = 'B1';
const block = (rev) => ({ schemaVersion: 2, updatedAt: serverTimestamp(), revision: rev, block: { id: blockId, revision: rev }, profile: { goal: 'getFitter' }, notes: [] });

await check('account create', assertSucceeds(setDoc(doc(alice, 'users/alice'), { createdAt: serverTimestamp(), schemaVersion: 1 })));
await check('block create', assertSucceeds(setDoc(doc(alice, `users/alice/blocks/${blockId}`), block(3))));
await check('block newer revision', assertSucceeds(setDoc(doc(alice, `users/alice/blocks/${blockId}`), block(4))));
await check('the same block again', assertSucceeds(setDoc(doc(alice, `users/alice/blocks/${blockId}`), block(4))));
await check('different block at the same revision refused', assertFails(setDoc(doc(alice, `users/alice/blocks/${blockId}`), { ...block(4), block: { id: blockId, revision: 4, level: 'advanced' } })));
await check('block older revision refused', assertFails(setDoc(doc(alice, `users/alice/blocks/${blockId}`), block(2))));
await check('block revision mismatch refused', assertFails(setDoc(doc(alice, `users/alice/blocks/${blockId}`), { ...block(5), revision: 6 })));
await check('block v1 refused', assertFails(setDoc(doc(alice, `users/alice/blocks/${blockId}`), { ...block(5), schemaVersion: 1 })));
await check('block with history field refused', assertFails(setDoc(doc(alice, `users/alice/blocks/${blockId}`), { ...block(5), history: [] })));
await env.withSecurityRulesDisabled((c) => setDoc(doc(c.firestore(), 'users/alice/blocks/OLD'), { schemaVersion: 1, block: { id: 'OLD' } }));
await check('block from before revisions replaced', assertSucceeds(setDoc(doc(alice, 'users/alice/blocks/OLD'), { ...block(1), block: { id: 'OLD', revision: 1 } })));
await check('other user cannot delete block', assertFails(deleteDoc(doc(bob, `users/alice/blocks/${blockId}`))));
await check('other user cannot read block', assertFails(getDoc(doc(bob, `users/alice/blocks/${blockId}`))));
await check('other user cannot write block', assertFails(setDoc(doc(bob, `users/alice/blocks/B2`), { ...block(1), block: { id: 'B2', revision: 1 } })));

await check('block with its time zone', assertSucceeds(setDoc(doc(alice, `users/alice/blocks/${blockId}`), { ...block(5), timeZone: 'GMT' })));
await check('block kept easy after pain', assertSucceeds(setDoc(doc(alice, `users/alice/blocks/${blockId}`), { ...block(6), block: { id: blockId, revision: 6, easyOnlyUntil: Timestamp.now(), weeks: [] } })));
await check('block with other data inside refused', assertFails(setDoc(doc(alice, `users/alice/blocks/${blockId}`), { ...block(7), block: { id: blockId, revision: 7, junk: 'x'.repeat(100000) } })));
await check('block with too many weeks refused', assertFails(setDoc(doc(alice, `users/alice/blocks/${blockId}`), { ...block(7), block: { id: blockId, revision: 7, weeks: Array(21).fill({}) } })));
await check('block with other data in the profile refused', assertFails(setDoc(doc(alice, `users/alice/blocks/${blockId}`), { ...block(7), profile: { junk: 1 } })));
await env.withSecurityRulesDisabled((c) => setDoc(doc(c.firestore(), 'users/alice/blocks/NEW'), { schemaVersion: 3, revision: 1, block: { id: 'NEW', revision: 1 } }));
await check("newer app's block not taken back", assertFails(setDoc(doc(alice, 'users/alice/blocks/NEW'), { ...block(2), block: { id: 'NEW', revision: 2 } })));

const item = (key, value) => ({ schemaVersion: 1, updatedAt: serverTimestamp(), [key]: value });
await check('history create', assertSucceeds(setDoc(doc(alice, 'users/alice/history/S1'), item('session', { record: { id: 'S1' } }))));
await check('history update (note)', assertSucceeds(setDoc(doc(alice, 'users/alice/history/S1'), item('session', { record: { id: 'S1' }, note: 'x' }))));
await check('history id mismatch refused', assertFails(setDoc(doc(alice, 'users/alice/history/S2'), item('session', { record: { id: 'S9' } }))));
await check('history extra key refused', assertFails(setDoc(doc(alice, 'users/alice/history/S3'), { ...item('session', { record: { id: 'S3' } }), evil: 1 })));
const record = { id: 'S4', plannedSessionID: 'P1', archetype: 'norwegian4x4', mode: 'rower', startedAt: Timestamp.now(), endedAt: Timestamp.now(), planned: { blocks: [] }, steps: [], heartRate: Array(2000).fill(150), heartRateProvenance: { demo: {} }, adaptations: [], endedEarly: false, rating: 'right', distanceMeters: 5000.5 };
await check('whole session', assertSucceeds(setDoc(doc(alice, 'users/alice/history/S4'), item('session', { record, adjustment: {}, note: 'Steady.', noteSource: 'rules' }))));
await check('session with other data inside refused', assertFails(setDoc(doc(alice, 'users/alice/history/S4'), item('session', { record: { ...record, junk: 'x' } }))));
await check('session with an endless heart rate refused', assertFails(setDoc(doc(alice, 'users/alice/history/S4'), item('session', { record: { ...record, heartRate: Array(10001).fill(150) } }))));
await check('session with an endless note refused', assertFails(setDoc(doc(alice, 'users/alice/history/S4'), item('session', { record, note: 'x'.repeat(4001) }))));
await check('other user cannot read history', assertFails(getDoc(doc(bob, 'users/alice/history/S1'))));
await check('fitness create', assertSucceeds(setDoc(doc(alice, 'users/alice/fitness/123-health'), item('estimate', { vo2Max: 44.2 }))));
await check('fitness out of range refused', assertFails(setDoc(doc(alice, 'users/alice/fitness/124-health'), item('estimate', { vo2Max: 400 }))));
await check('workout create', assertSucceeds(setDoc(doc(alice, 'users/alice/workouts/W1'), item('workout', { id: 'W1' }))));
await check('workout with other data inside refused', assertFails(setDoc(doc(alice, 'users/alice/workouts/W1'), item('workout', { id: 'W1', junk: 1 }))));
await check('fitness with other data inside refused', assertFails(setDoc(doc(alice, 'users/alice/fitness/125-health'), item('estimate', { vo2Max: 44, junk: 1 }))));
await check('workout delete', assertSucceeds(deleteDoc(doc(alice, 'users/alice/workouts/W1'))));
await check('pointer update', assertSucceeds(updateDoc(doc(alice, 'users/alice'), { currentBlockId: blockId, profile: {}, updatedAt: serverTimestamp() })));

await check('profile with other data refused', assertFails(updateDoc(doc(alice, 'users/alice'), { profile: { junk: 1 }, updatedAt: serverTimestamp() })));

// Lens link: claim and link in one batch succeeds; recreating the link later from the old claim fails.
await check('lens asks to link', assertSucceeds(setDoc(doc(lens, 'lensLinks/K7P2QD'), { lensUid: 'lens1', createdAt: serverTimestamp() })));
{
  const b = writeBatch(alice);
  b.update(doc(alice, 'lensLinks/K7P2QD'), { linkedUid: 'alice', linkedAt: serverTimestamp() });
  b.set(doc(alice, 'lenses/lens1'), { ownerUid: 'alice', linkCode: 'K7P2QD', linkedAt: serverTimestamp() });
  await check('claim and link in one batch', assertSucceeds(b.commit()));
}

// Results: the owner reads what was finished since they linked, and nothing from before.
const session = { machine: 'bike', workout: '4 × 4', workoutSource: 'kesta', activeSeconds: 1800, intervalsCompleted: 9, intervalsPlanned: 9, completed: true, heartRateSource: 'demo' };
await env.withSecurityRulesDisabled((c) => setDoc(doc(c.firestore(), 'lenses/lens1/results/OLD'), { schemaVersion: 1, createdAt: Timestamp.fromMillis(Date.now() - 86400000), session }));
await check('lens writes a result', assertSucceeds(setDoc(doc(lens, 'lenses/lens1/results/R1'), { schemaVersion: 1, createdAt: serverTimestamp(), session })));
await check('owner reads their result', assertSucceeds(getDoc(doc(alice, 'lenses/lens1/results/R1'))));
await check("earlier owner's result refused", assertFails(getDoc(doc(alice, 'lenses/lens1/results/OLD'))));
await check('other user cannot read a result', assertFails(getDoc(doc(bob, 'lenses/lens1/results/R1'))));
const linkedAt = (await getDoc(doc(alice, 'lenses/lens1'))).data().linkedAt;
await check('owner lists results since linking', assertSucceeds(getDocs(query(collection(alice, 'lenses/lens1/results'), where('createdAt', '>=', linkedAt))).then((found) => { if (found.size !== 1) throw new Error(`found ${found.size}`); })));
await check('owner cannot list every result', assertFails(getDocs(collection(alice, 'lenses/lens1/results'))));
{
  // Imported, then joining another account: the workout is copied there with its own date.
  const b = writeBatch(alice);
  b.set(doc(alice, 'users/alice/sessions/R1'), { schemaVersion: 1, createdAt: linkedAt, session, origin: 'lens', lensUid: 'lens1', importedAt: serverTimestamp() });
  b.delete(doc(alice, 'lenses/lens1/results/R1'));
  await check('import a result', assertSucceeds(b.commit()));
  await check('the same workout joins another account', assertSucceeds(setDoc(doc(bob, 'users/bob/sessions/R1'), { schemaVersion: 1, createdAt: linkedAt, session, origin: 'lens', lensUid: 'lens1', importedAt: serverTimestamp() })));
}
await check('owner clears an earlier result unread', assertSucceeds(deleteDoc(doc(alice, 'lenses/lens1/results/OLD'))));
await check('lens unlinks', assertSucceeds(deleteDoc(doc(lens, 'lenses/lens1'))));
await check('old owner cannot recreate the link', assertFails(setDoc(doc(alice, 'lenses/lens1'), { ownerUid: 'alice', linkCode: 'K7P2QD', linkedAt: serverTimestamp() })));

// Deleting all data: the owner can delete every document under the account; nobody else can.
await check('other user cannot delete history', assertFails(deleteDoc(doc(bob, 'users/alice/history/S1'))));
await check('other user cannot delete account', assertFails(deleteDoc(doc(bob, 'users/alice'))));
await check('owner deletes history', assertSucceeds(deleteDoc(doc(alice, 'users/alice/history/S1'))));
await check('owner deletes block', assertSucceeds(deleteDoc(doc(alice, `users/alice/blocks/${blockId}`))));
await check('owner deletes account', assertSucceeds(deleteDoc(doc(alice, 'users/alice'))));

console.log(`\n${passed} passed, ${failed} failed`);
await env.cleanup();
process.exit(failed ? 1 : 0);
