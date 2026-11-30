import FirebaseFirestore
import Foundation
import TrainingKit

/// Deletes everything an account holds in Firestore: the linked glasses and what they hold, and
/// every document under `users/{uid}`. Settings → Delete all data calls it before the account
/// itself goes (App Store Review Guideline 5.1.1(v)).
///
/// Reads come from the server, never the cache, so nothing the server has is missed.
enum AccountDeletion {
    /// Subcollections of `users/{uid}`. A new one must be added here too (and in the rules).
    static let collections = ["history", "fitness", "workouts", "sessions", "blocks"]

    static func deleteData(uid: String, database: Firestore = Firestore.firestore()) async throws {
        // Glasses first: their rules check ownership through the link, so the link goes last.
        let lenses = try await database.collection("lenses").whereField("ownerUid", isEqualTo: uid).getDocuments(source: .server)
        for lens in lenses.documents {
            let results = try await lens.reference.collection("results").getDocuments(source: .server)
            let workouts = LensMachine.allCases.map { lens.reference.collection("workouts").document($0.rawValue) }
            try await delete(results.documents.map(\.reference) + workouts, in: database)
            try await lens.reference.delete()
        }
        let user = database.collection("users").document(uid)
        for name in collections {
            let documents = try await user.collection(name).getDocuments(source: .server)
            try await delete(documents.documents.map(\.reference), in: database)
        }
        try await user.delete()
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
