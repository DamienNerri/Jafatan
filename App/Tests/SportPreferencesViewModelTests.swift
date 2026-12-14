import XCTest
import JafatanCore
@testable import Jafatan

@MainActor
final class SportPreferencesViewModelTests: XCTestCase {

    /// Enregistre les préférences reçues ; peut simuler un échec.
    private final class SaveRecorder {
        struct SaveError: Error {}
        var saved: [SportPreferences] = []
        var fail = false

        func save(_ preferences: SportPreferences) throws {
            if fail { throw SaveError() }
            saved.append(preferences)
        }
    }

    private func addActivity(_ viewModel: SportPreferencesViewModel, _ day: Weekday, _ name: String, _ minutes: Int) {
        viewModel.newActivityWeekday = day
        viewModel.newActivityName = name
        viewModel.newActivityMinutes = minutes
        viewModel.addFixedActivity()
    }

    func testStartsWithValidDefaults() {
        let viewModel = SportPreferencesViewModel()
        XCTAssertEqual(viewModel.level, .beginner)
        XCTAssertEqual(viewModel.sessionsPerWeek, 3)
        XCTAssertEqual(viewModel.sessionMinutes, 45)
        XCTAssertEqual(viewModel.equipment, [.bodyweight])
        XCTAssertEqual(viewModel.dislikedExercises, [])
        XCTAssertEqual(viewModel.fixedActivities, [])
        XCTAssertEqual(viewModel.injuries, "")
        XCTAssertNil(viewModel.validationError)
        XCTAssertNil(viewModel.errorMessage)
        XCTAssertNotNil(viewModel.preferences)
    }

    func testPrefillsFromExistingPreferences() {
        let existing = Fixtures.sport()
        let viewModel = SportPreferencesViewModel(existing: existing)
        XCTAssertEqual(viewModel.level, .intermediate)
        XCTAssertEqual(viewModel.sessionsPerWeek, 4)
        XCTAssertEqual(viewModel.equipment, [.dumbbells, .bench])
        XCTAssertEqual(viewModel.dislikedExercises, ["burpees"])
        XCTAssertEqual(viewModel.fixedActivities.map(\.name), ["Piscine"])
        XCTAssertEqual(viewModel.injuries, "Genou droit fragile")
        XCTAssertEqual(viewModel.preferences, existing)
    }

    func testOutOfRangeValuesGiveClearMessages() {
        let recorder = SaveRecorder()
        let viewModel = SportPreferencesViewModel(save: recorder.save)

        viewModel.sessionsPerWeek = 0
        XCTAssertNil(viewModel.submit())
        XCTAssertEqual(viewModel.errorMessage, "Choisis entre 1 et 7 séances par semaine.")
        XCTAssertEqual(viewModel.levelStepError, viewModel.errorMessage)
        XCTAssertNil(viewModel.weekStepError)

        viewModel.sessionsPerWeek = 8
        XCTAssertEqual(viewModel.validationError, .sessionsPerWeekOutOfRange)

        viewModel.sessionsPerWeek = 7
        viewModel.sessionMinutes = 5
        XCTAssertNil(viewModel.submit())
        XCTAssertEqual(viewModel.errorMessage, "Une séance dure entre 10 et 180 minutes.")

        viewModel.sessionMinutes = 30
        viewModel.toggle(.bodyweight)
        XCTAssertNil(viewModel.submit())
        XCTAssertEqual(viewModel.errorMessage, "Choisis au moins un équipement : le poids du corps, ça compte !")
        XCTAssertEqual(viewModel.weekStepError, viewModel.errorMessage)
        XCTAssertNil(viewModel.levelStepError)

        viewModel.injuries = String(repeating: "a", count: 201)
        viewModel.toggle(.kettlebell)
        XCTAssertEqual(viewModel.weekStepError, "Résume tes douleurs en 200 caractères maximum.")

        XCTAssertTrue(recorder.saved.isEmpty)
    }

    func testAddingDislikedExercisesTrimsAndIgnoresDuplicates() {
        let viewModel = SportPreferencesViewModel()
        viewModel.newDislikedExercise = "  Burpees "
        viewModel.addDislikedExercise()
        XCTAssertEqual(viewModel.dislikedExercises, ["Burpees"])
        XCTAssertEqual(viewModel.newDislikedExercise, "")

        viewModel.newDislikedExercise = "burpees"
        viewModel.addDislikedExercise()
        XCTAssertEqual(viewModel.dislikedExercises, ["Burpees"])

        viewModel.newDislikedExercise = "   "
        viewModel.addDislikedExercise()
        XCTAssertEqual(viewModel.dislikedExercises, ["Burpees"])

        viewModel.newDislikedExercise = String(repeating: "x", count: 51)
        viewModel.addDislikedExercise()
        XCTAssertEqual(viewModel.dislikedExercises, ["Burpees"])
        XCTAssertEqual(viewModel.dislikedExerciseError, "Un exercice tient en 50 caractères maximum.")

        viewModel.removeDislikedExercise("Burpees")
        XCTAssertEqual(viewModel.dislikedExercises, [])
        XCTAssertNil(viewModel.dislikedExerciseError)
    }

    func testAddingAndRemovingFixedActivities() {
        let viewModel = SportPreferencesViewModel()
        addActivity(viewModel, .tuesday, "  Piscine ", 60)
        XCTAssertEqual(viewModel.fixedActivities.map(\.name), ["Piscine"])
        XCTAssertEqual(viewModel.fixedActivities.first?.weekday, .tuesday)
        XCTAssertEqual(viewModel.newActivityName, "")
        XCTAssertNil(viewModel.fixedActivityError)

        addActivity(viewModel, .saturday, "Foot", 90)
        XCTAssertEqual(viewModel.preferences?.fixedActivities.count, 2)

        viewModel.removeFixedActivity(at: 0)
        XCTAssertEqual(viewModel.fixedActivities.map(\.name), ["Foot"])
        viewModel.removeFixedActivity(at: 5)
        XCTAssertEqual(viewModel.fixedActivities.count, 1)
    }

    func testFixedActivityErrorsAreClear() {
        let viewModel = SportPreferencesViewModel()
        addActivity(viewModel, .monday, "   ", 60)
        XCTAssertEqual(viewModel.fixedActivityError, "Donne un nom à ton activité, par exemple « Piscine ».")

        addActivity(viewModel, .monday, "Rando", 700)
        XCTAssertEqual(viewModel.fixedActivityError, "Une activité fixe dure entre 5 et 600 minutes.")
        XCTAssertEqual(viewModel.fixedActivities, [])
    }

    func testActivitiesOfOneDayCannotExceedTwentyFourHours() {
        let viewModel = SportPreferencesViewModel()
        addActivity(viewModel, .tuesday, "Rando", 600)
        addActivity(viewModel, .tuesday, "Vélo", 600)
        addActivity(viewModel, .tuesday, "Marche", 241)
        XCTAssertEqual(viewModel.fixedActivityError, "Mardi dépasse 24 h d'activités fixes : réduis une durée.")
        XCTAssertEqual(viewModel.fixedActivities.count, 2)
        // La saisie reste pour être corrigée.
        XCTAssertEqual(viewModel.newActivityName, "Marche")

        viewModel.newActivityMinutes = 240
        viewModel.addFixedActivity()
        XCTAssertNil(viewModel.fixedActivityError)
        XCTAssertEqual(viewModel.fixedActivities.count, 3)
        XCTAssertNil(viewModel.validationError)
    }

    func testDayOverflowMessageNamesTheDay() {
        XCTAssertEqual(
            SportPreferencesViewModel.message(for: .fixedActivitiesExceedDay(.sunday)),
            "Dimanche dépasse 24 h d'activités fixes : réduis une durée."
        )
    }

    func testSubmitCallsSave() throws {
        let recorder = SaveRecorder()
        let viewModel = SportPreferencesViewModel(save: recorder.save)
        viewModel.level = .advanced
        viewModel.toggle(.fullGym)
        viewModel.injuries = "  Épaule gauche  "
        let saved = try XCTUnwrap(viewModel.submit())
        XCTAssertEqual(recorder.saved, [saved])
        XCTAssertEqual(saved.level, .advanced)
        XCTAssertEqual(saved.equipment, [.fullGym, .bodyweight])
        XCTAssertEqual(saved.injuries, "Épaule gauche")
        XCTAssertNil(viewModel.errorMessage)
    }

    func testSubmitReportsSaveFailure() {
        let recorder = SaveRecorder()
        recorder.fail = true
        let viewModel = SportPreferencesViewModel(save: recorder.save)
        XCTAssertNil(viewModel.submit())
        XCTAssertEqual(viewModel.errorMessage, "Oups, impossible d'enregistrer tes préférences. Réessaie !")
    }

    // MARK: - Depuis l'accueil

    func testSavingFromHomeKeepsProfileAndSyncs() async throws {
        let user = AuthUser(id: UUID())
        let profile = Fixtures.profile(food: Fixtures.food())
        let store = InMemoryProfileStore()
        let remote = FakeRemoteProfileStore(row: Fixtures.row(profile, owner: user.id, updatedAt: Date(timeIntervalSince1970: 1_700_000_000)))
        let root = RootViewModel(store: store, remote: remote, auth: FakeAuthService(storedUser: user))
        await root.restoreSession()
        XCTAssertNil(root.profile?.sport)

        root.isEditingSport = true
        let viewModel = SportPreferencesViewModel(existing: root.profile?.sport, save: { try root.saveSportLocally($0) })
        viewModel.sessionsPerWeek = 5
        let saved = try XCTUnwrap(viewModel.submit())
        XCTAssertEqual(store.stored?.profile.sport, saved)
        XCTAssertEqual(store.stored?.pendingUpload, true)

        await root.didSaveSport()

        XCTAssertFalse(root.isEditingSport)
        XCTAssertEqual(root.profile, profile.with(sport: saved))
        XCTAssertEqual(root.profile?.food, Fixtures.food())
        XCTAssertEqual(remote.upsertedRows.last?.sportPreferences, SportPreferencesColumn.value(saved))
        XCTAssertEqual(store.stored?.pendingUpload, false)
        XCTAssertEqual(store.stored?.profile.sport, saved)
    }

    func testSavingFromHomeWithoutProfileFails() {
        let root = RootViewModel(store: InMemoryProfileStore(), remote: nil, auth: nil)
        let viewModel = SportPreferencesViewModel(save: { try root.saveSportLocally($0) })
        XCTAssertNil(viewModel.submit())
        XCTAssertNotNil(viewModel.errorMessage)
    }
}
