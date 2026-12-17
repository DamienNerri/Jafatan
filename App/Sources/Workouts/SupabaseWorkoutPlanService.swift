import Foundation
import JafatanCore
import Supabase

/// Programmes sportifs via Supabase, avec la session de l'utilisateur (clé anon + RLS : chacun ne
/// lit et n'écrit que ses programmes, séances, exercices et séries). Aucune clé service.
final class SupabaseWorkoutPlanService: WorkoutPlanService {
    private let client: SupabaseClient

    /// Le client est partagé avec l'authentification (voir `SupabaseServices`).
    init(client: SupabaseClient) {
        self.client = client
    }

    /// Corps envoyé à la fonction : le lundi de la semaine seulement, aucun nom ni e-mail.
    private struct GenerateBody: Encodable {
        let week_start: String
    }

    /// Réponse de la fonction en cas de succès (seul le drapeau utile à l'écran est lu).
    private struct GenerateResponse: Decodable {
        let sessions_capped: Bool?
    }

    /// Réponse d'erreur de la fonction : `{ "code": "…", "error": "…" }`.
    private struct ErrorBody: Decodable {
        let code: String?
    }

    /// Ligne `workout_plans` avec ses séances et leurs exercices.
    private struct PlanRow: Decodable {
        let id: Int
        let week_start: PlanDay
        let workouts: [StoredWorkout]
    }

    private struct IdRow: Decodable {
        let id: Int
    }

    /// Colonnes modifiables d'une série déjà enregistrée (droit `UPDATE` de `workout_sets_done`).
    /// `load_kg` est toujours envoyé, `null` compris.
    private struct SetUpdate: Encodable {
        let set: DoneSet

        enum CodingKeys: String, CodingKey {
            case reps_done, load_kg, done_at
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(set.repsDone, forKey: .reps_done)
            if let load = set.loadKg {
                try container.encode(load, forKey: .load_kg)
            } else {
                try container.encodeNil(forKey: .load_kg)
            }
            try container.encode(set.doneAt, forKey: .done_at)
        }
    }

    private struct StatusUpdate: Encodable {
        let status: String
    }

    /// Colonnes modifiables d'un ressenti déjà enregistré (droit `UPDATE` de `workout_feedback`) :
    /// tout sauf `workout_id`. Zone et commentaire toujours envoyés, `null` compris.
    private struct FeedbackUpdate: Encodable {
        let feedback: WorkoutFeedback

        enum CodingKeys: String, CodingKey {
            case difficulty, fatigue, enjoyment, pain, pain_area, pain_exercise_ids, comment
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(feedback.difficulty, forKey: .difficulty)
            try container.encode(feedback.fatigue, forKey: .fatigue)
            try container.encode(feedback.enjoyment, forKey: .enjoyment)
            try container.encode(feedback.pain, forKey: .pain)
            try container.encode(feedback.painArea, forKey: .pain_area)
            try container.encode(feedback.painExerciseIds, forKey: .pain_exercise_ids)
            try container.encode(feedback.comment, forKey: .comment)
        }
    }

    private struct WorkoutIdRow: Decodable {
        let workout_id: Int
    }

    /// Corps envoyé à `adjust-workouts` : l'identifiant de la séance seulement.
    private struct AdjustBody: Encodable {
        let workout_id: Int
    }

    private struct AdjustResponse: Decodable {
        let direction: String?
        let adjusted_count: Int?
        let health_message: String?
    }

    private static let planColumns =
        "id,week_start,workouts(id,scheduled_on,kind,fixed_activity_name,duration_minutes,status,"
        + "workout_exercises(id,position,exercise_name,sets,reps,planned_load_kg,rest_seconds))"
    private static let setColumns = "workout_exercise_id,set_number,reps_done,load_kg,done_at"

    func generate(weekStart: PlanDay) async throws -> Bool {
        do {
            // Le jeton de la session est joint par le SDK ; la fonction lit les données avec ce jeton.
            let response: GenerateResponse = try await client.functions.invoke(
                "generate-workout-plan",
                options: FunctionInvokeOptions(body: GenerateBody(week_start: weekStart.description))
            )
            return response.sessions_capped ?? false
        } catch FunctionsError.httpError(_, let data) {
            let code = (try? JSONDecoder().decode(ErrorBody.self, from: data))?.code
            throw WorkoutPlanServiceError.fromServerCode(code)
        } catch {
            throw Self.mapped(error)
        }
    }

    func plan(weekStart: PlanDay) async throws -> StoredWorkoutPlan? {
        do {
            let rows: [PlanRow] = try await client
                .from("workout_plans")
                .select(Self.planColumns)
                .eq("week_start", value: weekStart.description)
                .limit(1)
                .execute()
                .value
            guard let row = rows.first else { return nil }

            let exerciseIds = row.workouts.flatMap { $0.exercises.map(\.id) }.sorted()
            var sets: [DoneSet] = []
            if !exerciseIds.isEmpty {
                sets = try await client
                    .from("workout_sets_done")
                    .select(Self.setColumns)
                    .in("workout_exercise_id", values: exerciseIds)
                    .execute()
                    .value
            }
            return StoredWorkoutPlan(id: row.id, weekStart: row.week_start, workouts: row.workouts, doneSets: sets)
        } catch {
            throw Self.mapped(error)
        }
    }

    /// Une série à la fois : mise à jour de la ligne (exercice, numéro) si elle existe, sinon
    /// insertion. Pas d'upsert PostgREST : il réécrirait `workout_exercise_id`, colonne sans droit
    /// `UPDATE` (rattachement figé, voir la migration JAF-11).
    func saveSets(_ sets: [DoneSet]) async throws {
        do {
            for set in sets {
                let updated: [IdRow] = try await client
                    .from("workout_sets_done")
                    .update(SetUpdate(set: set))
                    .eq("workout_exercise_id", value: set.workoutExerciseId)
                    .eq("set_number", value: set.setNumber)
                    .select("id")
                    .execute()
                    .value
                guard updated.isEmpty else { continue }
                try await client
                    .from("workout_sets_done")
                    .insert(set, returning: .minimal)
                    .execute()
            }
        } catch {
            throw Self.mappedWrite(error)
        }
    }

    func markDone(workoutId: Int) async throws {
        do {
            try await client
                .from("workouts")
                .update(StatusUpdate(status: WorkoutStatus.done.rawValue), returning: .minimal)
                .eq("id", value: workoutId)
                .execute()
        } catch {
            throw Self.mappedWrite(error)
        }
    }

    /// Mise à jour de la ligne de la séance si elle existe, sinon insertion. Pas d'upsert
    /// PostgREST : `workout_id` n'a pas de droit `UPDATE` (rattachement figé).
    func saveFeedback(_ feedback: WorkoutFeedback) async throws {
        do {
            let updated: [WorkoutIdRow] = try await client
                .from("workout_feedback")
                .update(FeedbackUpdate(feedback: feedback))
                .eq("workout_id", value: feedback.workoutId)
                .select("workout_id")
                .execute()
                .value
            guard updated.isEmpty else { return }
            try await client
                .from("workout_feedback")
                .insert(feedback, returning: .minimal)
                .execute()
        } catch {
            throw Self.mappedWrite(error)
        }
    }

    func adjust(workoutId: Int) async throws -> WorkoutAdjustment {
        do {
            // Le jeton de la session est joint par le SDK ; la fonction lit les données avec ce jeton.
            let response: AdjustResponse = try await client.functions.invoke(
                "adjust-workouts",
                options: FunctionInvokeOptions(body: AdjustBody(workout_id: workoutId))
            )
            return WorkoutAdjustment(
                direction: response.direction ?? "none",
                adjustedCount: response.adjusted_count ?? 0,
                healthMessage: response.health_message
            )
        } catch FunctionsError.httpError(_, let data) {
            let code = (try? JSONDecoder().decode(ErrorBody.self, from: data))?.code
            throw WorkoutPlanServiceError.fromServerCode(code)
        } catch {
            throw Self.mapped(error)
        }
    }

    private static func mapped(_ error: Error) -> WorkoutPlanServiceError {
        error is URLError ? .network : .unknown
    }

    /// Écritures : réseau → nouvel essai plus tard ; refus définitif de la base (contrainte,
    /// donnée invalide, droits RLS : SQLSTATE 22…, 23…, 42501), par exemple une série d'un exercice
    /// remplacé entre-temps par un ajustement → saisie retirée de la file ; le reste → nouvel essai.
    private static func mappedWrite(_ error: Error) -> WorkoutPlanServiceError {
        if let error = error as? PostgrestError, let code = error.code,
           code.hasPrefix("22") || code.hasPrefix("23") || code == "42501" {
            return .rejected
        }
        return mapped(error)
    }
}
