import Foundation
import JafatanCore
import Supabase

/// Groupes d'amis via Supabase, avec la session de l'utilisateur (clé anon + RLS). Aucune clé
/// service. Les écritures passent par les fonctions SQL de JAF-29 ; les réglages de partage sont
/// un upsert de sa propre ligne sans `user_id` (le serveur prend `auth.uid()`, comme JAF-12 et JAF-18).
final class SupabaseGroupService: GroupService {
    private let client: SupabaseClient

    /// Le client est partagé avec l'authentification (voir `SupabaseServices`).
    init(client: SupabaseClient) {
        self.client = client
    }

    private struct CreateParams: Encodable {
        let p_name: String
        let p_display_name: String
    }

    private struct JoinParams: Encodable {
        let p_code: String
        let p_display_name: String
    }

    private struct GroupParams: Encodable {
        let p_group_id: Int64
    }

    func myGroups() async throws -> [GroupSummary] {
        do {
            return try await client
                .from("groups")
                .select("id,name")
                .order("created_at", ascending: true)
                .execute()
                .value
        } catch {
            throw Self.mapped(error)
        }
    }

    func createGroup(name: String, displayName: String) async throws -> Int64 {
        do {
            return try await client
                .rpc("create_group", params: CreateParams(p_name: name, p_display_name: displayName))
                .execute()
                .value
        } catch {
            throw Self.mapped(error)
        }
    }

    func joinGroup(code: String, displayName: String) async throws -> Int64 {
        do {
            return try await client
                .rpc("join_group", params: JoinParams(p_code: code, p_display_name: displayName))
                .execute()
                .value
        } catch {
            throw Self.mapped(error)
        }
    }

    func createInvite(groupId: Int64) async throws -> String {
        do {
            return try await client
                .rpc("create_group_invite", params: GroupParams(p_group_id: groupId))
                .execute()
                .value
        } catch {
            throw Self.mapped(error)
        }
    }

    func members(groupId: Int64) async throws -> [GroupMember] {
        do {
            return try await client
                .rpc("group_members_of", params: GroupParams(p_group_id: groupId))
                .execute()
                .value
        } catch {
            throw Self.mapped(error)
        }
    }

    func leaveGroup(groupId: Int64) async throws {
        do {
            try await client
                .rpc("leave_group", params: GroupParams(p_group_id: groupId))
                .execute()
        } catch {
            throw Self.mapped(error)
        }
    }

    func sharingSettings() async throws -> SharingSettings {
        do {
            let rows: [SharingSettings] = try await client
                .from("sharing_settings")
                .select("share_weight_trend,share_workout_count")
                .execute()
                .value
            return rows.first ?? .none
        } catch {
            throw Self.mapped(error)
        }
    }

    func saveSharingSettings(_ settings: SharingSettings) async throws {
        do {
            try await client
                .from("sharing_settings")
                .upsert(settings, onConflict: "user_id", returning: .minimal)
                .execute()
        } catch {
            throw Self.mapped(error)
        }
    }

    private static func mapped(_ error: Error) -> GroupServiceError {
        if error is URLError { return .network }
        if let error = error as? PostgrestError {
            switch error.code {
            case "22023": return .invalidCode
            case "23514": return .invalidInput
            case "P0002": return .notFound
            default: return .unknown
            }
        }
        return .unknown
    }
}
