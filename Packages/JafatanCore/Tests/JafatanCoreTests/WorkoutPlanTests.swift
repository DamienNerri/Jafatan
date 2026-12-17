import Foundation
import XCTest
@testable import JafatanCore

/// Données de test partagées par les tests du programme sportif.
enum WorkoutTestData {
    /// Lundi 21 décembre 2026.
    static let monday = PlanDay(year: 2026, month: 12, day: 21)!

    static let squat = StoredWorkoutExercise(id: 11, position: 1, exerciseName: "Squat goblet",
                                             sets: 3, reps: 10, plannedLoadKg: 16, restSeconds: 90)
    static let pushUp = StoredWorkoutExercise(id: 12, position: 2, exerciseName: "Pompes",
                                              sets: 2, reps: 12, plannedLoadKg: nil, restSeconds: 60)

    static func strength(id: Int = 1, day: PlanDay = monday) -> StoredWorkout {
        // Exercices volontairement dans le désordre : la séance les trie par position.
        StoredWorkout(id: id, scheduledOn: day, kind: .strength, durationMinutes: 45, exercises: [pushUp, squat])
    }

    static func plan(doneSets: [DoneSet] = []) -> StoredWorkoutPlan {
        StoredWorkoutPlan(
            id: 7,
            weekStart: monday,
            workouts: [
                StoredWorkout(id: 3, scheduledOn: monday.adding(days: 3), kind: .cardio, durationMinutes: 30,
                              exercises: [StoredWorkoutExercise(id: 31, position: 1, exerciseName: "Vélo",
                                                                sets: 1, reps: 1, restSeconds: 0)]),
                StoredWorkout(id: 2, scheduledOn: monday.adding(days: 1), kind: .fixedActivity,
                              fixedActivityName: "Piscine", durationMinutes: 60),
                strength(),
            ],
            doneSets: doneSets
        )
    }

    static func set(_ exerciseId: Int, _ number: Int, reps: Int, load: Double?, at seconds: TimeInterval = 0) -> DoneSet {
        DoneSet(workoutExerciseId: exerciseId, setNumber: number, repsDone: reps, loadKg: load,
                doneAt: Date(timeIntervalSince1970: 1_800_000_000 + seconds))
    }
}

final class WorkoutPlanTests: XCTestCase {

    func testWeekStartIsMonday() {
        let monday = WorkoutTestData.monday
        XCTAssertEqual(WorkoutWeek.weekStart(for: monday), monday)
        XCTAssertEqual(WorkoutWeek.weekStart(for: monday.adding(days: 3)), monday)
        // Dimanche 27 : encore la semaine du lundi 21.
        XCTAssertEqual(WorkoutWeek.weekStart(for: monday.adding(days: 6)), monday)
        // Lundi 28 : nouvelle semaine.
        XCTAssertEqual(WorkoutWeek.weekStart(for: monday.adding(days: 7)), monday.adding(days: 7))
        // Changement d'année : vendredi 1er janvier 2027 → lundi 28 décembre 2026.
        XCTAssertEqual(WorkoutWeek.weekStart(for: PlanDay(year: 2027, month: 1, day: 1)!),
                       PlanDay(year: 2026, month: 12, day: 28)!)
    }

    func testWorkoutsSortedAndPerDay() {
        let plan = WorkoutTestData.plan()
        XCTAssertEqual(plan.workouts.map(\.id), [1, 2, 3])
        XCTAssertEqual(plan.days.count, 7)
        XCTAssertEqual(plan.days.first, WorkoutTestData.monday)
        XCTAssertEqual(plan.workouts(on: WorkoutTestData.monday).map(\.id), [1])
        XCTAssertEqual(plan.workouts(on: WorkoutTestData.monday.adding(days: 1)).first?.title, "Piscine")
        // Mercredi : jour de repos.
        XCTAssertTrue(plan.workouts(on: WorkoutTestData.monday.adding(days: 2)).isEmpty)
        XCTAssertTrue(plan.covers(WorkoutTestData.monday.adding(days: 6)))
        XCTAssertFalse(plan.covers(WorkoutTestData.monday.adding(days: 7)))
        XCTAssertFalse(plan.covers(WorkoutTestData.monday.adding(days: -1)))
    }

    func testExercisesSortedByPosition() {
        let workout = WorkoutTestData.strength()
        XCTAssertEqual(workout.exercises.map(\.exerciseName), ["Squat goblet", "Pompes"])
        XCTAssertTrue(workout.canStartSession)
        XCTAssertEqual(workout.title, "Renforcement")
    }

    func testFixedActivityHasNoSession() {
        let plan = WorkoutTestData.plan()
        let piscine = plan.workout(id: 2)!
        XCTAssertTrue(piscine.isFixedActivity)
        XCTAssertFalse(piscine.canStartSession)
    }

    func testRecordingReplacesSameSet() {
        let first = WorkoutTestData.set(11, 1, reps: 10, load: 16)
        let again = WorkoutTestData.set(11, 1, reps: 8, load: 18, at: 60)
        let plan = WorkoutTestData.plan().recording(first).recording(again)
        XCTAssertEqual(plan.doneSets, [again])
        XCTAssertEqual(plan.doneSets(forExercise: 11), [again])
        XCTAssertEqual(plan.doneSets(for: WorkoutTestData.strength()), [again])
        XCTAssertTrue(plan.doneSets(forExercise: 12).isEmpty)
    }

    func testMarkingDone() {
        let plan = WorkoutTestData.plan().markingDone(workoutId: 1)
        XCTAssertEqual(plan.workout(id: 1)?.status, .done)
        XCTAssertEqual(plan.workout(id: 3)?.status, .planned)
        // Séance inconnue : sans effet.
        XCTAssertEqual(plan.markingDone(workoutId: 99), plan)
    }

    func testDecodesPostgrestRows() throws {
        let json = """
        {
          "id": 4, "scheduled_on": "2026-12-22", "kind": "fixed_activity",
          "fixed_activity_name": "Club de foot", "duration_minutes": 90, "status": "planned",
          "workout_exercises": []
        }
        """
        let workout = try JSONDecoder().decode(StoredWorkout.self, from: Data(json.utf8))
        XCTAssertEqual(workout.kind, .fixedActivity)
        XCTAssertEqual(workout.title, "Club de foot")
        XCTAssertEqual(workout.scheduledOn, PlanDay(year: 2026, month: 12, day: 22))

        let exerciseJSON = """
        { "id": 9, "position": 2, "exercise_name": "Rowing haltère", "sets": 3, "reps": 12,
          "planned_load_kg": 12.5, "rest_seconds": 75 }
        """
        let exercise = try JSONDecoder().decode(StoredWorkoutExercise.self, from: Data(exerciseJSON.utf8))
        XCTAssertEqual(exercise.plannedLoadKg, 12.5)
        XCTAssertEqual(exercise.restSeconds, 75)
    }

    func testDoneSetEncodesNullLoad() throws {
        let set = WorkoutTestData.set(12, 1, reps: 12, load: nil)
        let data = try JSONEncoder().encode(set)
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(text.contains("\"load_kg\":null"), text)
        XCTAssertTrue(text.contains("\"reps_done\":12"), text)
        XCTAssertEqual(try JSONDecoder().decode(DoneSet.self, from: data), set)
    }

    func testPlanRoundTrip() throws {
        let plan = WorkoutTestData.plan(doneSets: [WorkoutTestData.set(11, 1, reps: 10, load: 16)])
        let data = try JSONEncoder().encode(plan)
        XCTAssertEqual(try JSONDecoder().decode(StoredWorkoutPlan.self, from: data), plan)
    }
}
