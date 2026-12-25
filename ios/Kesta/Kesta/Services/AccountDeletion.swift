import FirebaseAuth
import FirebaseCore
import FirebaseFirestore
import Foundation
import os
import TrainingKit

/// Deletes everything an account holds in Firestore: the linked glasses and what they hold, and
/// every document under `users/{uid}`. Settings → Delete all data calls it before the account
/// itself goes (App Store Review Guideline 5.1.1(v)).
///
/// Reads come from the server, never the cache, so nothing the server has is missed.
enum AccountDeletion {
    /// Subcollections of `users/{uid}`. A new one must be added here too (and in the rules).
    static let collections = ["history", "fitness", "workouts", "sessions", "blocks"]
    private static let logger = Logger(subsystem: "app.kesta", category: "AccountDeletion")

    static func deleteData(uid: String, database: Firestore = Firestore.firestore()) async throws {
        // Glasses first: their rules check ownership through the link, so the link goes last.
        let lenses = try await database.collection("lenses").whereField("ownerUid", isEqualTo: uid).getDocuments(source: .server)
        for lens in lenses.documents {
            try await delete(contents(of: lens, source: .server), in: database)
            try await lens.reference.delete()
        }
        let user = database.collection("users").document(uid)
        for name in collections {
            let documents = try await user.collection(name).getDocuments(source: .server)
            try await delete(documents.documents.map(\.reference), in: database)
        }
        try await user.delete()
    }

    /// Everything linked glasses hold for their owner: the workouts sent to them, and the finished
    /// ones not imported yet. The rules only show results from after the link, so the query asks
    /// for exactly those.
    static func contents(of lens: DocumentSnapshot, source: FirestoreSource) async throws -> [DocumentReference] {
        let workouts = LensMachine.allCases.map { lens.reference.collection("workouts").document($0.rawValue) }
        guard let linkedAt = lens.data()?["linkedAt"] as? Timestamp else { return workouts }
        let results = try await lens.reference.collection("results")
            .whereField("createdAt", isGreaterThanOrEqualTo: linkedAt)
            .getDocuments(source: source)
        return workouts + results.documents.map(\.reference)
    }

    /// Empties and deletes an account this iPhone left for another, so nothing of the athlete's
    /// stays where they can't reach it. What it held is on this iPhone and goes up to the new
    /// account. It uses a second connection to Firebase, signed in as the old account, and never
    /// touches the one in use.
    static func delete(_ left: LeftAccount) async {
        let name = "leaving"
        guard let options = FirebaseApp.app()?.options else { return }
        if FirebaseApp.app(name: name) == nil { FirebaseApp.configure(name: name, options: options) }
        guard let app = FirebaseApp.app(name: name) else { return }
        let auth = Auth.auth(app: app)
        let database = Firestore.firestore(app: app)
        do {
            try await left.signIn(to: auth)
            try await deleteData(uid: left.uid, database: database)
            // Refused when it wasn't used recently; it's empty either way.
            try await auth.currentUser?.delete()
            logger.info("Deleted the account this iPhone left")
        } catch {
            logger.error("Couldn't fully delete the account this iPhone left: \((error as NSError).code, privacy: .public)")
        }
        try? auth.signOut()
    }

    /// Deletes in batches of at most 400 (Firestore takes 500 writes a batch).
    private static func delete(_ references: [DocumentReference], in database: Firestore) async throws {
        for start in stride(from: 0, to: references.count, by: 400) {
            let batch = database.batch()
            for reference in references[start..<min(start + 400, references.count)] {
                batch.deleteDocument(reference)
            }
            try await batch.commit()
        }
    }
}
