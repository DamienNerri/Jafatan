import Foundation
import XCTest
@testable import JafatanCore

final class WorkoutSessionTests: XCTestCase {

    // MARK: - Navigation

    func testNextSetThenNextExerciseThenEnd() {
        var session = WorkoutSession(setCounts: [2, 1])
        XCTAssertFalse(session.isEmpty)
        XCTAssertEqual(session.exerciseIndex, 0)
        XCTAssertEqual(session.setNumber, 1)
        XCTAssertEqual(session.progressText, "Exercice 1 sur 2 · Série 1 sur 2")

        // Série suivante du même exercice.
        XCTAssertEqual(session.completeSet(), WorkoutSession.SetPosition(exerciseIndex: 0, setNumber: 1))
        XCTAssertEqual(session.exerciseIndex, 0)
        XCTAssertEqual(session.setNumber, 2)
        XCTAssertTrue(session.isDone(exerciseIndex: 0, setNumber: 1))

        // Dernière série de l'exercice : exercice suivant.
        session.completeSet()
        XCTAssertEqual(session.exerciseIndex, 1)
        XCTAssertEqual(session.setNumber, 1)
        XCTAssertTrue(session.isLastExercise)
        XCTAssertEqual(session.doneCount(exerciseIndex: 0), 2)

        // Dernière série de la séance : fin.
        session.completeSet()
        XCTAssertTrue(session.isFinished)
        XCTAssertNil(session.setNumber)
        XCTAssertEqual(session.progressText, "Séance terminée")
        XCTAssertNil(session.completeSet())
    }

    func testNextExerciseSkipsRemainingSets() {
        var session = WorkoutSession(setCounts: [3, 2])
        session.completeSet()
        session.nextExercise()
        XCTAssertEqual(session.exerciseIndex, 1)
        XCTAssertEqual(session.setNumber, 1)
        XCTAssertFalse(session.isDone(exerciseIndex: 0, setNumber: 2))
        // Sur le dernier exercice : la séance se termine.
        session.nextExercise()
        XCTAssertTrue(session.isFinished)
    }

    func testEmptySession() {
        var session = WorkoutSession(setCounts: [])
        XCTAssertTrue(session.isEmpty)
        XCTAssertTrue(session.isFinished)
        XCTAssertEqual(session.progressText, "Aucun exercice")
        XCTAssertNil(session.completeSet())
        session.nextExercise()
        XCTAssertTrue(session.isFinished)

        let zero = WorkoutSession(setCounts: [0, -2])
        XCTAssertTrue(zero.isEmpty)
        XCTAssertTrue(zero.isFinished)
    }

    func testResumesAfterDoneSets() {
        let workout = WorkoutTestData.strength()
        // Squat (exercice 1) : séries 1 et 2 déjà faites ; une série d'un autre exercice est ignorée.
        let done = [
            WorkoutTestData.set(11, 1, reps: 10, load: 16),
            WorkoutTestData.set(11, 2, reps: 9, load: 16),
            WorkoutTestData.set(99, 1, reps: 5, load: nil),
        ]
        var session = WorkoutSession(workout: workout, doneSets: done)
        XCTAssertEqual(session.setCounts, [3, 2])
        XCTAssertEqual(session.exerciseIndex, 0)
        XCTAssertEqual(session.setNumber, 3)
        session.completeSet()
        XCTAssertEqual(session.exerciseIndex, 1)

        // Toutes les séries déjà faites : séance terminée d'emblée.
        let all = WorkoutSession(setCounts: [1], completed: [WorkoutSession.SetPosition(exerciseIndex: 0, setNumber: 1)])
        XCTAssertTrue(all.isFinished)
    }

    func testOutOfBoundsCompletedIgnored() {
        let session = WorkoutSession(setCounts: [2], completed: [
            WorkoutSession.SetPosition(exerciseIndex: 0, setNumber: 5),
            WorkoutSession.SetPosition(exerciseIndex: 3, setNumber: 1),
        ])
        XCTAssertTrue(session.completed.isEmpty)
        XCTAssertEqual(session.setNumber, 1)
    }

    // MARK: - Préremplissage

    func testPrefillUsesPlannedValuesFirst() {
        let values = WorkoutSetInput.prefill(for: WorkoutTestData.squat, doneSets: [])
        XCTAssertEqual(values, WorkoutSetInput.Values(reps: 10, loadKg: 16))
        let bodyweight = WorkoutSetInput.prefill(for: WorkoutTestData.pushUp, doneSets: [])
        XCTAssertEqual(bodyweight, WorkoutSetInput.Values(reps: 12, loadKg: nil))
    }

    func testPrefillUsesLastEnteredSet() {
        let done = [
            WorkoutTestData.set(11, 1, reps: 10, load: 16, at: 0),
            WorkoutTestData.set(11, 2, reps: 8, load: 17.5, at: 120),
            WorkoutTestData.set(12, 1, reps: 15, load: nil, at: 300),
        ]
        let values = WorkoutSetInput.prefill(for: WorkoutTestData.squat, doneSets: done)
        XCTAssertEqual(values, WorkoutSetInput.Values(reps: 8, loadKg: 17.5))
        XCTAssertEqual(WorkoutSetInput.loadText(values.loadKg), "17,5")
        XCTAssertEqual(WorkoutSetInput.loadText(nil), "")
        XCTAssertEqual(WorkoutSetInput.repsText(8), "8")
    }

    // MARK: - Saisie

    func testValidInputs() throws {
        XCTAssertEqual(try WorkoutSetInput.validate(reps: "12", load: "62,5"), .init(reps: 12, loadKg: 62.5))
        XCTAssertEqual(try WorkoutSetInput.validate(reps: " 8 ", load: "80.0"), .init(reps: 8, loadKg: 80))
        // 0 répétition (série ratée) et poids du corps acceptés.
        XCTAssertEqual(try WorkoutSetInput.validate(reps: "0", load: ""), .init(reps: 0, loadKg: nil))
        XCTAssertEqual(try WorkoutSetInput.validate(reps: "100", load: "500"), .init(reps: 100, loadKg: 500))
        XCTAssertEqual(try WorkoutSetInput.validate(reps: "5", load: "0"), .init(reps: 5, loadKg: 0))
    }

    func testAbsurdInputsRefused() {
        XCTAssertThrowsError(try WorkoutSetInput.validate(reps: "", load: "20")) {
            XCTAssertEqual($0 as? WorkoutSetInputError, .repsMissing)
        }
        XCTAssertThrowsError(try WorkoutSetInput.validate(reps: "101", load: "20")) {
            XCTAssertEqual($0 as? WorkoutSetInputError, .repsInvalid)
        }
        XCTAssertThrowsError(try WorkoutSetInput.validate(reps: "-1", load: "20")) {
            XCTAssertEqual($0 as? WorkoutSetInputError, .repsInvalid)
        }
        XCTAssertThrowsError(try WorkoutSetInput.validate(reps: "8,5", load: "20")) {
            XCTAssertEqual($0 as? WorkoutSetInputError, .repsInvalid)
        }
        XCTAssertThrowsError(try WorkoutSetInput.validate(reps: "10", load: "500,5")) {
            XCTAssertEqual($0 as? WorkoutSetInputError, .loadInvalid)
        }
        XCTAssertThrowsError(try WorkoutSetInput.validate(reps: "10", load: "-5")) {
            XCTAssertEqual($0 as? WorkoutSetInputError, .loadInvalid)
        }
        XCTAssertThrowsError(try WorkoutSetInput.validate(reps: "10", load: "lourd")) {
            XCTAssertEqual($0 as? WorkoutSetInputError, .loadInvalid)
        }
        XCTAssertThrowsError(try WorkoutSetInput.validate(reps: "10", load: "20,3")) {
            XCTAssertEqual($0 as? WorkoutSetInputError, .loadStep)
        }
    }

    func testErrorMessagesInFrench() {
        XCTAssertEqual(WorkoutSetInputError.repsInvalid.errorDescription, "Les répétitions vont de 0 à 100.")
        XCTAssertEqual(WorkoutSetInputError.loadInvalid.errorDescription,
                       "La charge va de 0 à 500 kg (laisse vide au poids du corps).")
    }

    func testBoundsMatchDatabase() {
        // Mêmes bornes que les CHECK de workout_sets_done (migration 20261223000000).
        XCTAssertEqual(WorkoutSetInput.repsRange, 0...100)
        XCTAssertEqual(WorkoutSetInput.loadRange, 0...500)
    }
}
