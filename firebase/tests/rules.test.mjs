import { initializeTestEnvironment, assertSucceeds, assertFails } from '@firebase/rules-unit-testing';
import { doc, setDoc, updateDoc, writeBatch, serverTimestamp, getDoc, deleteDoc } from 'firebase/firestore';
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
await check('block same revision', assertSucceeds(setDoc(doc(alice, `users/alice/blocks/${blockId}`), block(4))));
await check('block older revision refused', assertFails(setDoc(doc(alice, `users/alice/blocks/${blockId}`), block(2))));
await check('block revision mismatch refused', assertFails(setDoc(doc(alice, `users/alice/blocks/${blockId}`), { ...block(5), revision: 6 })));
await check('block v1 refused', assertFails(setDoc(doc(alice, `users/alice/blocks/${blockId}`), { ...block(5), schemaVersion: 1 })));
await check('block with history field refused', assertFails(setDoc(doc(alice, `users/alice/blocks/${blockId}`), { ...block(5), history: [] })));
await env.withSecurityRulesDisabled((c) => setDoc(doc(c.firestore(), 'users/alice/blocks/OLD'), { schemaVersion: 1, block: { id: 'OLD' } }));
await check('block from before revisions replaced', assertSucceeds(setDoc(doc(alice, 'users/alice/blocks/OLD'), { ...block(1), block: { id: 'OLD', revision: 1 } })));
await check('other user cannot delete block', assertFails(deleteDoc(doc(bob, `users/alice/blocks/${blockId}`))));
await check('other user cannot read block', assertFails(getDoc(doc(bob, `users/alice/blocks/${blockId}`))));
await check('other user cannot write block', assertFails(setDoc(doc(bob, `users/alice/blocks/B2`), { ...block(1), block: { id: 'B2', revision: 1 } })));

const item = (key, value) => ({ schemaVersion: 1, updatedAt: serverTimestamp(), [key]: value });
await check('history create', assertSucceeds(setDoc(doc(alice, 'users/alice/history/S1'), item('session', { record: { id: 'S1' } }))));
await check('history update (note)', assertSucceeds(setDoc(doc(alice, 'users/alice/history/S1'), item('session', { record: { id: 'S1' }, note: 'x' }))));
await check('history id mismatch refused', assertFails(setDoc(doc(alice, 'users/alice/history/S2'), item('session', { record: { id: 'S9' } }))));
await check('history extra key refused', assertFails(setDoc(doc(alice, 'users/alice/history/S3'), { ...item('session', { record: { id: 'S3' } }), evil: 1 })));
await check('other user cannot read history', assertFails(getDoc(doc(bob, 'users/alice/history/S1'))));
await check('fitness create', assertSucceeds(setDoc(doc(alice, 'users/alice/fitness/123-health'), item('estimate', { vo2Max: 44.2 }))));
await check('fitness out of range refused', assertFails(setDoc(doc(alice, 'users/alice/fitness/124-health'), item('estimate', { vo2Max: 400 }))));
await check('workout create', assertSucceeds(setDoc(doc(alice, 'users/alice/workouts/W1'), item('workout', { id: 'W1' }))));
await check('workout delete', assertSucceeds(deleteDoc(doc(alice, 'users/alice/workouts/W1'))));
await check('pointer update', assertSucceeds(updateDoc(doc(alice, 'users/alice'), { currentBlockId: blockId, profile: {}, updatedAt: serverTimestamp() })));

// Lens link: claim and link in one batch succeeds; recreating the link later from the old claim fails.
await check('lens asks to link', assertSucceeds(setDoc(doc(lens, 'lensLinks/K7P2QD'), { lensUid: 'lens1', createdAt: serverTimestamp() })));
{
  const b = writeBatch(alice);
  b.update(doc(alice, 'lensLinks/K7P2QD'), { linkedUid: 'alice', linkedAt: serverTimestamp() });
  b.set(doc(alice, 'lenses/lens1'), { ownerUid: 'alice', linkCode: 'K7P2QD', linkedAt: serverTimestamp() });
  await check('claim and link in one batch', assertSucceeds(b.commit()));
}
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
