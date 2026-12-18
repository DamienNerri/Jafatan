import Foundation
import XCTest
@testable import JafatanCore

final class WorkoutFeedbackTests: XCTestCase {

    private func validate(
        difficulty: Int = 3,
        fatigue: Int = 3,
        enjoyment: Int = 4,
        pain: Bool = false,
        painArea: String = "",
        painExerciseIds: Set<Int> = [],
        comment: String = ""
    ) throws -> WorkoutFeedback {
        try WorkoutFeedbackInput.validate(
            workoutId: 1,
            difficulty: difficulty,
            fatigue: fatigue,
            enjoyment: enjoyment,
            pain: pain,
            painArea: painArea,
            painExerciseIds: painExerciseIds,
            exerciseIds: [11, 12],
            comment: comment
        )
    }

    func testValidFeedbackTrimsTexts() throws {
        let feedback = try validate(pain: true, painArea: "  Genou droit ", painExerciseIds: [12, 11],
                                    comment: "  Belle séance ! ")
        XCTAssertEqual(feedback, WorkoutFeedback(workoutId: 1, difficulty: 3, fatigue: 3, enjoyment: 4,
                                                 pain: true, painArea: "Genou droit",
                                                 painExerciseIds: [11, 12], comment: "Belle séance !"))
    }

    func testScaleBounds() throws {
        XCTAssertNoThrow(try validate(difficulty: 1, fatigue: 5, enjoyment: 1))
        for (d, f, e) in [(0, 3, 3), (6, 3, 3), (3, 0, 3), (3, 6, 3), (3, 3, 0), (3, 3, 6)] {
            XCTAssertThrowsError(try validate(difficulty: d, fatigue: f, enjoyment: e)) { error in
                XCTAssertEqual(error as? WorkoutFeedbackInputError, .scaleInvalid)
            }
        }
    }

    func testPainNeedsAreaOrExercise() throws {
        XCTAssertThrowsError(try validate(pain: true, painArea: "   ")) { error in
            XCTAssertEqual(error as? WorkoutFeedbackInputError, .painDetailsMissing)
        }
        // Un exercice d'une autre séance ne compte pas.
        XCTAssertThrowsError(try validate(pain: true, painExerciseIds: [99])) { error in
            XCTAssertEqual(error as? WorkoutFeedbackInputError, .painDetailsMissing)
        }
        XCTAssertEqual(try validate(pain: true, painExerciseIds: [11, 99]).painExerciseIds, [11])
        XCTAssertNil(try validate(pain: true, painExerciseIds: [11]).painArea)
        XCTAssertEqual(try validate(pain: true, painArea: "Dos").painExerciseIds, [])
    }

    func testNoPainIgnoresAreaAndExercises() throws {
        let feedback = try validate(pain: false, painArea: "Genou", painExerciseIds: [11], comment: "   ")
        XCTAssertNil(feedback.painArea)
        XCTAssertEqual(feedback.painExerciseIds, [])
        XCTAssertNil(feedback.comment)
    }

    func testTextLengths() throws {
        XCTAssertNoThrow(try validate(pain: true, painArea: String(repeating: "a", count: 80)))
        XCTAssertThrowsError(try validate(pain: true, painArea: String(repeating: "a", count: 81))) { error in
            XCTAssertEqual(error as? WorkoutFeedbackInputError, .painAreaTooLong)
        }
        XCTAssertNoThrow(try validate(comment: String(repeating: "é", count: 500)))
        XCTAssertThrowsError(try validate(comment: String(repeating: "a", count: 501))) { error in
            XCTAssertEqual(error as? WorkoutFeedbackInputError, .commentTooLong)
        }
    }

    func testMessagesInFrench() {
        XCTAssertEqual(WorkoutFeedbackInputError.scaleInvalid.errorDescription, "Note chaque ressenti de 1 à 5.")
        XCTAssertEqual(WorkoutFeedbackInputError.painDetailsMissing.errorDescription,
                       "Dis-nous où tu as mal, ou coche l'exercice concerné.")
    }

    func testEncodesNullsForSupabase() throws {
        let data = try JSONEncoder().encode(WorkoutFeedback(workoutId: 1, difficulty: 2, fatigue: 3, enjoyment: 4))
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        XCTAssertEqual(json?["workout_id"] as? Int, 1)
        XCTAssertTrue(json?["pain_area"] is NSNull)
        XCTAssertTrue(json?["comment"] is NSNull)
        XCTAssertEqual(json?["pain_exercise_ids"] as? [Int], [])
        XCTAssertEqual(try JSONDecoder().decode(WorkoutFeedback.self, from: data),
                       WorkoutFeedback(workoutId: 1, difficulty: 2, fatigue: 3, enjoyment: 4))
    }
}
