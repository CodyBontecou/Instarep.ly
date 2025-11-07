//
//  PendingSyncQueue.swift
//  Instarep.ly
//
//  Manages persistent queue for failed subscription syncs
//

import Foundation
import StoreKit

class PendingSyncQueue {
    static let shared = PendingSyncQueue()

    private let storage = UserDefaults(suiteName: "group.com.bontecou.InstaReply")!
    private let queueKey = "pending_subscription_syncs"

    private init() {}

    struct PendingSync: Codable {
        let transactionId: String
        let productId: String
        let timestamp: TimeInterval
    }

    // MARK: - Queue Management

    func add(_ transaction: Transaction) {
        var queue = getPendingSync()
        let pendingSync = PendingSync(
            transactionId: String(transaction.id),
            productId: transaction.productID,
            timestamp: Date().timeIntervalSince1970
        )
        queue.append(pendingSync)
        savePendingSync(queue)
        print("[PendingSyncQueue] Added transaction \(transaction.id) to queue")
    }

    func remove(transactionId: String) {
        var queue = getPendingSync()
        queue.removeAll { $0.transactionId == transactionId }
        savePendingSync(queue)
        print("[PendingSyncQueue] Removed transaction \(transactionId) from queue")
    }

    func getPendingSync() -> [PendingSync] {
        guard let data = storage.data(forKey: queueKey) else {
            return []
        }

        do {
            let decoder = JSONDecoder()
            let queue = try decoder.decode([PendingSync].self, from: data)
            return queue
        } catch {
            print("[PendingSyncQueue] Failed to decode queue: \(error)")
            return []
        }
    }

    func count() -> Int {
        return getPendingSync().count
    }

    func clear() {
        storage.removeObject(forKey: queueKey)
        print("[PendingSyncQueue] Cleared all pending syncs")
    }

    // MARK: - Private Methods

    private func savePendingSync(_ queue: [PendingSync]) {
        do {
            let encoder = JSONEncoder()
            let data = try encoder.encode(queue)
            storage.set(data, forKey: queueKey)
        } catch {
            print("[PendingSyncQueue] Failed to save queue: \(error)")
        }
    }

    // MARK: - Retry Logic

    func retryAll() async {
        let pending = getPendingSync()

        guard !pending.isEmpty else {
            print("[PendingSyncQueue] No pending syncs to retry")
            return
        }

        print("[PendingSyncQueue] Retrying \(pending.count) pending sync(s)")

        for pendingSync in pending {
            print("[PendingSyncQueue] Retrying sync for transaction \(pendingSync.transactionId)")

            // We need to get the actual transaction from StoreKit
            // This will be handled by StoreKitService
            // For now, we just notify that we have pending syncs
        }
    }
}
