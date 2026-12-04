import SwiftUI
import Foundation
import GRDB

@MainActor
@Observable
class TodayViewModel {
   enum AutoSaveField: Hashable {
      case mood
      case painLevel
      case energyLevel
      case hydration
      case sleep
      case isFlareDay
      case weather
      case notes
      case medicationAdherence
      case symptomRatings
   }

   enum SaveState: Equatable {
      case saved
      case saving
      case failed
   }

   // MARK: - Dependencies
   private let logsRepository: LogsRepositoryProtocol
   private let symptomsRepository: SymptomsRepositoryProtocol
   private let settingsRepository: UserSettingsRepositoryProtocol
   private let medicationRepository: MedicationRepositoryProtocol
   private let bowelMovementRepository: BowelMovementRepositoryProtocol
   private let cycleRepository: CycleRepositoryProtocol
   private let customMetricsRepository: (any CustomMetricsRepositoryProtocol)?
   private let toastManager: ToastManaging

   // MARK: - State
   var settings: UserSettings = .default
   private(set) var customDefinitions: [CustomMetricDefinition] = []
   private(set) var customValues: [String: CustomDailyValue] = [:]
   private var customBaseline: [String: CustomDailyValue] = [:]
   private var modifiedCustomIDs: Set<String> = []
   var hasPendingChanges: Bool { !modifiedAutoSaveFields.isEmpty || !modifiedCustomIDs.isEmpty }


   var selectedDate: Date = AppClock.now
   var logData: LogData = LogData()

   var yesterdayLog: DailyLog? = nil
   var cycleEntry: Cycle? = nil
   var currentCycleDay: Int? = nil
   var isPeriodActive = false
   private(set) var trackedSymptoms: [TrackedSymptom] = []
   private(set) var trackedMedications: [TrackedMedication] = []
   private var medicationsByID: [Int64: TrackedMedication] = [:]
   /// A just-today dose removed from the screen, kept until Undo or the bar goes away.
   /// Survives a day change and the app moving to the background because it lives here,
   /// and the removal itself is already written to that day's log.
   private(set) var pendingJustTodayRemoval: PendingJustTodayRemoval?
   private(set) var pendingDailyMark: PendingDailyMark?
   private var removalDismissTask: Task<Void, Never>?
   private(set) var loadError: RepositoryError?
   private(set) var saveError: RepositoryError?
   private(set) var hasLoadedData = false
   private(set) var saveState: SaveState = .saved
   var isSaving: Bool { saveState == .saving }
   private var autoSaveTask: Task<Void, Never>?
   private var isLoadingLogData = false
   private var hasLoadedLogData = false
   private var loadedDate = AppClock.now
   private var autoSaveBaseline = AutoSaveSnapshot(logData: LogData())
   private var modifiedAutoSaveFields: Set<AutoSaveField> = []

   // MARK: - Initialization

   /// Convenience initializer using production singletons
   convenience init() {
      self.init(
         logsRepository: LogsRepo.shared,
         symptomsRepository: SymptomsRepo.shared,
         settingsRepository: UserSettingsRepo.shared,
         medicationRepository: MedicationRepository.shared,
         bowelMovementRepository: BowelMovementRepo.shared,
         cycleRepository: CycleRepo.shared,
         toastManager: ToastManager.shared,
         customMetricsRepository: CustomMetricsRepo.shared
      )
   }

   /// Designated initializer with full dependency injection
   init(
      logsRepository: LogsRepositoryProtocol,
      symptomsRepository: SymptomsRepositoryProtocol,
      settingsRepository: UserSettingsRepositoryProtocol,
      medicationRepository: MedicationRepositoryProtocol,
      bowelMovementRepository: BowelMovementRepositoryProtocol,
      cycleRepository: CycleRepositoryProtocol,
      toastManager: ToastManaging,
      customMetricsRepository: (any CustomMetricsRepositoryProtocol)? = nil
   ) {
      self.logsRepository = logsRepository
      self.symptomsRepository = symptomsRepository
      self.settingsRepository = settingsRepository
      self.medicationRepository = medicationRepository
      self.bowelMovementRepository = bowelMovementRepository
      self.cycleRepository = cycleRepository
      self.toastManager = toastManager
      self.customMetricsRepository = customMetricsRepository
   }

   /// Preview factory with mock dependencies and configurable state
   static func preview(
      settings: UserSettings = .default,
      logData: LogData? = nil
   ) -> TodayViewModel {
      let container = MockDependencyContainer()
      let vm = TodayViewModel(
         logsRepository: container.logsRepository,
         symptomsRepository: container.symptomsRepository,
         settingsRepository: container.settingsRepository,
         medicationRepository: container.medicationRepository,
         bowelMovementRepository: container.bowelMovementRepository,
         cycleRepository: container.cycleRepository,
         toastManager: container.toastManager
      )
      vm.settings = settings
      if let data = logData {
         vm.logData = data
      }
      return vm
   }
   
   var currentMoodSymbol: String {
      logData.mood.map(CloveSymbols.mood(for:)) ?? CloveSymbols.mood
   }
   
   func load() {
      do {
         settings = try settingsRepository.loadSettings() ?? .default
      } catch {
         loadError = repositoryError(error, operation: .read, resource: "settings")
         return
      }
      loadLogData(for: selectedDate)
      if loadError == nil {
         loadYesterdayLog()
      }
   }
   
   func loadLogData(for date: Date) {
      if hasLoadedLogData,
         !Calendar.current.isDate(date, inSameDayAs: loadedDate),
         !flushPendingChanges(showFailureFeedback: true) {
         selectedDate = loadedDate
         return
      }
      if hasLoadedLogData,
         loadError == nil,
         Calendar.current.isDate(date, inSameDayAs: loadedDate) {
         selectedDate = loadedDate
         refreshCustomMetrics()
         reloadTrackedMedications(persistingToday: false)
         if !modifiedAutoSaveFields.contains(.sleep) {
            do {
               logData.sleep = try logsRepository.loadLog(for: loadedDate)?.sleep
               autoSaveBaseline.update([.sleep], from: logData)
            } catch { loadError = repositoryError(error, operation: .read, resource: "sleep") }
         }
         return
      }

      let previousDate = loadedDate
      let hadLoadedData = hasLoadedLogData

      let loadedLog: DailyLog?
      let loadedSymptoms: [TrackedSymptom]
      let loadedDefinitions: [CustomMetricDefinition]
      let loadedValues: [CustomDailyValue]
      do {
         loadedLog = try logsRepository.loadLog(for: date)
         loadedSymptoms = try symptomsRepository.loadTrackedSymptoms()
         loadedDefinitions = try customMetricsRepository?.definitions() ?? []
         loadedValues = try customMetricsRepository?.values(on: date) ?? []
      } catch {
         loadError = repositoryError(error, operation: .read, resource: "health data")
         if hadLoadedData {
            selectedDate = previousDate
         }
         return
      }

      autoSaveTask?.cancel()
      isLoadingLogData = true
      defer { isLoadingLogData = false }
      self.selectedDate = date
      loadedDate = date
      trackedSymptoms = loadedSymptoms
      customDefinitions = loadedDefinitions
      customValues = Dictionary(uniqueKeysWithValues: loadedValues.map { ($0.metricID, $0) })
      customBaseline = customValues
      modifiedCustomIDs.removeAll()

      // Load bowel movements for this date (externally, not in LogData)
      let bowelMovements = bowelMovementRepository.getBowelMovementsForDate(date)

      // Load cycle entry for this date (externally, not in LogData)
      loadCycleEntry(for: date)

      if let data = loadedLog {
         self.logData = LogData(from: data, bowelMovements: bowelMovements)
      } else {
         // No existing data for this date, create new LogData with default values
         self.logData = LogData()
         self.logData.bowelMovements = bowelMovements
      }

      // Ensure symptom ratings match current tracked symptoms
      syncSymptomRatingsWithTrackedSymptoms()

      // Every day gets the active medication checklist so a dose can be logged
      // late. Past days keep the adherence that was stored, including meds later
      // stopped or deleted; the added rows are display state until checked.
      trackedMedications = medicationRepository.getTrackedMedications()
      rebuildMedicationIndex()
      syncMedicationAdherenceWithTrackedMedications()

      // Form defaults and tracked-item synchronization are display state, not user edits.
      autoSaveBaseline = AutoSaveSnapshot(logData: logData)
      modifiedAutoSaveFields.removeAll()
      saveState = .saved
      hasLoadedLogData = true
      hasLoadedData = true
      loadError = nil
   }
   
   func loadSettings() {
      do {
         self.settings = try settingsRepository.loadSettings() ?? .default
         loadError = nil
      } catch {
         loadError = repositoryError(error, operation: .read, resource: "settings")
      }
   }
   
   func loadTrackedSymptoms() {
      do {
         trackedSymptoms = try symptomsRepository.loadTrackedSymptoms()
         syncSymptomRatingsWithTrackedSymptoms()
         loadError = nil
      } catch {
         loadError = repositoryError(error, operation: .read, resource: "tracked symptoms")
      }
   }
   
   private func syncSymptomRatingsWithTrackedSymptoms() {
      let currentTrackedSymptoms = trackedSymptoms
      let trackedSymptomIds = Set(currentTrackedSymptoms.compactMap { $0.id })
      var updatedRatings: [SymptomRatingVM] = []

      // For each tracked symptom, retain an existing answer or create an
      // explicitly unanswered control for this day.
      for symptom in currentTrackedSymptoms {
         if let existingRating = logData.symptomRatings.first(where: { $0.symptomId == symptom.id }) {
            // Keep existing rating but update name and isBinary in case they changed
            var updatedRating = existingRating
            updatedRating.symptomName = symptom.name
            updatedRating.isBinary = symptom.isBinary
            updatedRatings.append(updatedRating)
         } else {
            // Showing a tracked symptom must not invent an observation.
            updatedRatings.append(SymptomRatingVM(
               symptomId: symptom.id ?? 0,
               symptomName: symptom.name,
               ratingDouble: nil,
               isBinary: symptom.isBinary
            ))
         }
      }

      // Keep any one-time symptoms (symptoms not in the tracked symptoms list)
      let oneTimeSymptoms = logData.symptomRatings.filter { !trackedSymptomIds.contains($0.symptomId) }
      updatedRatings.append(contentsOf: oneTimeSymptoms)

      self.logData.symptomRatings = updatedRatings
   }
   
   /// Adds active medications onto the viewed day's checklist so any day can be checked off.
   /// Today also refreshes stored names. Past days keep their stored rows exactly as logged
   /// and only gain rows for active medications they don't already list.
   /// Never removes an adherence row.
   private func syncMedicationAdherenceWithTrackedMedications() {
      let isToday = isViewingToday
      var adherence = logData.medicationAdherence
      for medication in trackedMedications {
         guard let medicationId = medication.id else { continue }
         if let index = adherence.firstIndex(where: { $0.medicationId == medicationId }) {
            guard isToday else { continue }
            adherence[index].medicationName = medication.name
            adherence[index].isAsNeeded = medication.isAsNeeded
         } else if isToday || !adherence.contains(where: { $0.hasSameName(as: medication.name) }) {
            adherence.append(MedicationAdherence(
               medicationId: medicationId,
               medicationName: medication.name,
               wasTaken: false,
               isAsNeeded: medication.isAsNeeded,
               dosage: medication.dosage
            ))
         }
      }
      logData.medicationAdherence = adherence
   }

   private func rebuildMedicationIndex() {
      let records = trackedMedications + medicationRepository.getStoppedMedications()
      medicationsByID = Dictionary(uniqueKeysWithValues: records.compactMap { medication in
         medication.id.map { ($0, medication) }
      })
   }

   /// Reloads the tracked list. Today's checklist gains any newly active meds.
   /// A past day's checklist is built when the day loads, so a medication added
   /// while viewing it starts on today. Existing adherence rows are kept on every day.
   func reloadTrackedMedications(persistingToday: Bool) {
      trackedMedications = medicationRepository.getTrackedMedications()
      rebuildMedicationIndex()
      guard isViewingToday else { return }
      let medicationEditPending = modifiedAutoSaveFields.contains(.medicationAdherence)
      let adoptIntoBaseline = !persistingToday && !medicationEditPending
      if adoptIntoBaseline {
         isLoadingLogData = true
      }
      syncMedicationAdherenceWithTrackedMedications()
      if adoptIntoBaseline {
         autoSaveBaseline.update([.medicationAdherence], from: logData)
         modifiedAutoSaveFields.remove(.medicationAdherence)
         isLoadingLogData = false
      }
   }
   
   func loadYesterdayLog() {
      let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: AppClock.now) ?? AppClock.now
      do {
         self.yesterdayLog = try logsRepository.loadLog(for: yesterday)
      } catch {
         loadError = repositoryError(error, operation: .read, resource: "yesterday's log")
      }
   }

   func retryLoad() {
      load()
   }
   
   func saveLog(showFeedback: Bool = true) {
      // Prevent duplicate saves
      guard !isSaving else { return }
      autoSaveTask?.cancel()
      saveState = .saving

      // Extract medication names that were marked as taken
      let medicationsTaken = settings.trackMeds ?
         logData.medicationAdherence
            .filter { $0.wasTaken }
            .map { $0.medicationName } : []

      let log = DailyLog(
         date: loadedDate,
         mood: settings.trackMood ? Self.rating(from: logData.mood) : nil,
         painLevel: settings.trackPain ? Self.rating(from: logData.painLevel) : nil,
         energyLevel: settings.trackEnergy ? Self.rating(from: logData.energyLevel) : nil,
         waterIntake: settings.trackHydration && logData.waterIntake > 0 ? logData.waterIntake : nil,
         meals: settings.trackMeals ? logData.meals : [],
         activities: settings.trackActivities ? logData.activities : [],
         medicationsTaken: medicationsTaken,
         medicationAdherence: settings.trackMeds ? logData.medicationAdherence : [],
         notes: settings.trackNotes ? logData.notes : nil,
         isFlareDay: logData.isFlareDay,
         weather: settings.trackWeather ? logData.weather : nil,
         symptomRatings: settings.trackSymptoms ? logData.symptomRatings.compactMap { $0.toModel() } : [],
         sleep: logData.sleep
      )

      do {
         try persistCheckIn(log: modifiedAutoSaveFields.isEmpty && !modifiedCustomIDs.isEmpty ? nil : log)
         customBaseline = customValues
         modifiedCustomIDs.removeAll()
         autoSaveBaseline = AutoSaveSnapshot(logData: logData)
         modifiedAutoSaveFields.removeAll()
         saveState = .saved
         saveError = nil
         if showFeedback {
            let message = "Log saved successfully"
            toastManager.showToast(message: message, color: CloveColors.success, icon: Image(systemName: "checkmark.circle"))
         }

         // Check for rating prompt opportunity
         if showFeedback { Task {
            await AppReviewManager.shared.promptForReviewIfEligible()
         } }
      } catch {
         saveState = .failed
         saveError = repositoryError(error, operation: .write, resource: "daily log")
         if showFeedback {
            toastManager.showToast(message: "Changes couldn't be saved. Tap Retry.", color: CloveColors.error)
         }
      }

   }

   /// Schedules a save for a field the user changed after input settles.
   /// Loaded defaults are compared with the initial form snapshot and are never persisted by
   /// merely opening the Today view.
   func scheduleAutoSave(for field: AutoSaveField) {
      guard !isLoadingLogData else { return }

      if autoSaveBaseline.matches(field, in: logData) {
         modifiedAutoSaveFields.remove(field)
      } else {
         modifiedAutoSaveFields.insert(field)
      }

      autoSaveTask?.cancel()
      guard hasPendingChanges else {
         saveState = .saved
         return
      }

      saveState = .saving

      autoSaveTask = Task { [weak self] in
         try? await Task.sleep(nanoseconds: 600_000_000)
         guard !Task.isCancelled else { return }
         self?.autoSaveTask = nil
         self?.saveModifiedFields()
      }
   }

   @discardableResult
   private func saveModifiedFields() -> Bool {
      guard hasPendingChanges else {
         saveState = .saved
         return true
      }
      saveState = .saving

      let fieldsToSave = modifiedAutoSaveFields
      var log: DailyLog
      do {
         log = fieldsToSave.isEmpty ? DailyLog(date: loadedDate) : (try logsRepository.loadLog(for: loadedDate) ?? DailyLog(date: loadedDate))
      } catch {
         saveState = .failed
         saveError = repositoryError(error, operation: .read, resource: "daily log before saving")
         return false
      }

      for field in fieldsToSave {
         switch field {
         case .mood:
            log.mood = settings.trackMood ? Self.rating(from: logData.mood) : nil
         case .painLevel:
            log.painLevel = settings.trackPain ? Self.rating(from: logData.painLevel) : nil
         case .energyLevel:
            log.energyLevel = settings.trackEnergy ? Self.rating(from: logData.energyLevel) : nil
         case .hydration:
            log.waterIntake = settings.trackHydration && logData.waterIntake > 0 ? logData.waterIntake : nil
         case .sleep:
            log.sleep = logData.sleep
         case .isFlareDay:
            log.isFlareDay = logData.isFlareDay
         case .weather:
            log.weather = settings.trackWeather ? logData.weather : nil
         case .notes:
            log.notes = settings.trackNotes ? logData.notes : nil
         case .medicationAdherence:
            let adherence = settings.trackMeds ? logData.medicationAdherence : []
            log.medicationAdherenceJSON = Self.encodeJSON(adherence)
            log.medicationsTaken = adherence.filter(\.wasTaken).map(\.medicationName)
         case .symptomRatings:
            let ratings = settings.trackSymptoms ? logData.symptomRatings.compactMap { $0.toModel() } : []
            log.symptomRatingsJSON = Self.encodeJSON(ratings)
         }
      }

      do {
         try persistCheckIn(log: fieldsToSave.isEmpty ? nil : log)
         customBaseline = customValues
         modifiedCustomIDs.removeAll()
         autoSaveBaseline.update(fieldsToSave, from: logData)
         modifiedAutoSaveFields.subtract(fieldsToSave)
         saveState = modifiedAutoSaveFields.isEmpty ? .saved : .saving
         saveError = nil
         return true
      } catch {
         saveState = .failed
         saveError = repositoryError(error, operation: .write, resource: "daily log")
         return false
      }
   }

   func refreshCustomMetrics() {
      do {
         let definitions = try customMetricsRepository?.definitions() ?? []
         let stored = try customMetricsRepository?.values(on: loadedDate) ?? []
         let byID = Dictionary(uniqueKeysWithValues: stored.map { ($0.metricID, $0) })
         customDefinitions = definitions
         for id in Set(customValues.keys).union(byID.keys) where !modifiedCustomIDs.contains(id) {
            customValues[id] = byID[id]
            customBaseline[id] = byID[id]
         }
         loadSettings()
      } catch { loadError = repositoryError(error, operation: .read, resource: "custom metrics") }
   }

   func setCustomValue(_ value: CustomDailyValue?, for id: String) {
      guard hasLoadedLogData else { return }
      customValues[id] = value
      let previous = customBaseline[id]
      if previous?.numberValue == value?.numberValue && previous?.booleanValue == value?.booleanValue && previous?.durationMinutes == value?.durationMinutes {
         modifiedCustomIDs.remove(id)
      } else { modifiedCustomIDs.insert(id) }
      autoSaveTask?.cancel()
      guard hasPendingChanges else { saveState = .saved; return }
      saveState = .saving
      autoSaveTask = Task { [weak self] in
         try? await Task.sleep(nanoseconds: 600_000_000)
         guard !Task.isCancelled else { return }
         self?.autoSaveTask = nil
         self?.saveModifiedFields()
      }
   }

   private func persistCheckIn(log: DailyLog?) throws {
      if let customMetricsRepository {
         try customMetricsRepository.persist(values: modifiedCustomIDs.compactMap { customValues[$0] },
             clearedIDs: Set(modifiedCustomIDs.filter { customValues[$0] == nil }), on: loadedDate, log: log)
      } else {
         guard modifiedCustomIDs.isEmpty else { throw CustomMetricError.missingDefinition }
         if let log { try logsRepository.persistLog(log) }
      }
   }

   func saveHydration() {
      scheduleAutoSave(for: .hydration)
   }

   func retrySave() {
      autoSaveTask?.cancel()
      autoSaveTask = nil
      if !saveModifiedFields() {
         toastManager.showToast(message: "Still unable to save. Your changes remain on screen.", color: CloveColors.error)
      }
   }

   @discardableResult
   func flushPendingChanges(showFailureFeedback: Bool = false) -> Bool {
      autoSaveTask?.cancel()
      autoSaveTask = nil
      guard hasPendingChanges else { return saveState != .failed }
      let saved = saveModifiedFields()
      if !saved, showFailureFeedback {
         toastManager.showToast(
            message: "Changes couldn't be saved. Return to Today and tap Retry.",
            color: CloveColors.error,
            icon: Image(systemName: "exclamationmark.triangle")
         )
      }
      return saved
   }

   private static func rating(from value: Double?) -> Int? {
      guard let value, value.isFinite else { return nil }
      return min(10, max(0, Int(value.rounded())))
   }

   private static func encodeJSON<Value: Encodable>(_ value: Value) -> String {
      guard let data = try? JSONEncoder().encode(value),
            let json = String(data: data, encoding: .utf8) else {
         return "[]"
      }
      return json
   }

   private func repositoryError(
      _ error: Error,
      operation: RepositoryOperation,
      resource: String
   ) -> RepositoryError {
      if let repositoryError = error as? RepositoryError {
         return repositoryError
      }
      return RepositoryError(operation: operation, resource: resource, underlyingError: error)
   }
   
   // MARK: - Medication tracking

   var isViewingToday: Bool {
      AppClock.isDateInToday(loadedDate)
   }

   enum MedicationScheduleChoice: Equatable {
      case everyDay
      case asNeeded
      case justToday
   }

   enum MedicationAddResult: Equatable {
      case saved
      case loggedForThisDay
      case alreadyTracking(String)
      case offerResume(id: Int64, name: String)
      case failed
   }

   var dailyMedicationEntries: [MedicationAdherence] {
      visibleMedicationEntries.filter { !$0.isJustToday && !$0.isAsNeeded }
   }

   var asNeededMedicationEntries: [MedicationAdherence] {
      visibleMedicationEntries.filter { !$0.isJustToday && $0.isAsNeeded }
   }

   var justTodayMedicationEntries: [MedicationAdherence] {
      visibleMedicationEntries.filter(\.isJustToday)
   }

   /// True when this day still has an every-day medication that is not marked taken.
   var canMarkAllDailyMedications: Bool {
      dailyMedicationEntries.contains { !$0.wasTaken }
   }

   var takenDailyMedicationCount: Int {
      dailyMedicationEntries.filter(\.wasTaken).count
   }

   var totalDailyMedicationCount: Int {
      dailyMedicationEntries.count
   }

   var medicationUndoMessage: String? {
      if let pendingDailyMark {
         return "Marked \(pendingDailyMark.count) as taken."
      }
      if pendingJustTodayRemoval != nil {
         return "Removed."
      }
      return nil
   }

   var medicationUndoToken: UUID? {
      pendingDailyMark?.token ?? pendingJustTodayRemoval?.token
   }

   var medicationUndoStaysUntilDismissed: Bool {
      pendingDailyMark?.staysUntilDismissed == true || pendingJustTodayRemoval?.staysUntilDismissed == true
   }

   /// Today shows active medications plus just-today entries. Stopped and deleted
   /// meds stay in the stored log but are hidden. Past days show every stored entry
   /// plus the active medications added to their checklist on load.
   var visibleMedicationEntries: [MedicationAdherence] {
      guard isViewingToday else { return logData.medicationAdherence }
      var visible: [MedicationAdherence] = []
      for medication in trackedMedications {
         guard let id = medication.id,
               let entry = logData.medicationAdherence.first(where: { $0.medicationId == id }) else { continue }
         visible.append(entry)
      }
      visible.append(contentsOf: logData.medicationAdherence.filter(\.isJustToday))
      return visible
   }

   func medicationRecord(id: Int64) -> TrackedMedication? {
      medicationsByID[id]
   }

   func dosageLabel(for entry: MedicationAdherence) -> String {
      if let dosage = medicationsByID[entry.medicationId]?.dosage.trimmingCharacters(in: .whitespacesAndNewlines),
         !dosage.isEmpty {
         return dosage
      }
      return entry.dosage?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
   }

   func instructionsLabel(for entry: MedicationAdherence) -> String {
      guard !entry.isJustToday else { return "" }
      return medicationsByID[entry.medicationId]?.instructions.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
   }

   func detailSummary(for entry: MedicationAdherence) -> String {
      let parts = [dosageLabel(for: entry), instructionsLabel(for: entry)].filter { !$0.isEmpty }
      return parts.joined(separator: " · ")
   }

   func toggleMedicationTaken(_ entry: MedicationAdherence) {
      guard let index = logData.medicationAdherence.firstIndex(where: { matches($0, entry) }) else { return }
      logData.medicationAdherence[index].wasTaken.toggle()
   }

   func addMedication(
      name: String,
      dosage: String,
      instructions: String = "",
      schedule: MedicationScheduleChoice
   ) -> MedicationAddResult {
      let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
      let trimmedDosage = dosage.trimmingCharacters(in: .whitespacesAndNewlines)
      let trimmedInstructions = instructions.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !trimmed.isEmpty else { return .failed }

      if schedule == .justToday {
         if logData.medicationAdherence.contains(where: { $0.hasSameName(as: trimmed) }) {
            return .alreadyTracking(trimmed)
         }
         logData.medicationAdherence.append(MedicationAdherence(
            medicationId: MedicationAdherence.oneTimeMedicationID,
            medicationName: trimmed,
            wasTaken: true,
            isAsNeeded: true,
            dosage: trimmedDosage
         ))
         return .loggedForThisDay
      }

      if let active = medicationRepository.getTrackedMedications().first(where: { $0.hasSameName(as: trimmed) }) {
         return .alreadyTracking(active.name)
      }
      if let stopped = medicationRepository.getStoppedMedications().first(where: { $0.hasSameName(as: trimmed) }),
         let id = stopped.id {
         return .offerResume(id: id, name: stopped.name)
      }

      let asNeeded = schedule == .asNeeded
      let medication = TrackedMedication(
         name: trimmed,
         dosage: trimmedDosage,
         instructions: trimmedInstructions,
         isAsNeeded: asNeeded
      )
      guard let id = medicationRepository.insertMedicationWithHistory(
         medication,
         changeType: "added",
         oldValue: nil,
         newValue: trimmed
      ) else { return .failed }
      adoptJustTodayEntry(named: trimmed, medicationID: id, isAsNeeded: asNeeded, dosage: trimmedDosage)
      reloadTrackedMedications(persistingToday: true)
      return .saved
   }

   func confirmResume(id: Int64, dosage: String, instructions: String = "", asNeeded: Bool) -> Bool {
      guard let existing = medicationRepository.getMedication(id: id) else { return false }
      guard medicationRepository.resumeTracking(id: id) else { return false }
      let trimmedDosage = dosage.trimmingCharacters(in: .whitespacesAndNewlines)
      let trimmedInstructions = instructions.trimmingCharacters(in: .whitespacesAndNewlines)
      let finalDosage = trimmedDosage.isEmpty ? existing.dosage : trimmedDosage
      let finalInstructions = trimmedInstructions.isEmpty ? existing.instructions : trimmedInstructions
      if finalDosage != existing.dosage || finalInstructions != existing.instructions || asNeeded != existing.isAsNeeded {
         guard medicationRepository.updateMedication(
            id: id,
            name: existing.name,
            dosage: finalDosage,
            instructions: finalInstructions,
            isAsNeeded: asNeeded
         ) else { return false }
      }
      adoptJustTodayEntry(named: existing.name, medicationID: id, isAsNeeded: asNeeded, dosage: finalDosage)
      reloadTrackedMedications(persistingToday: true)
      return true
   }

   func makeJustTodayMedicationDaily(name: String) -> MedicationAddResult {
      guard isViewingToday else { return .failed }
      guard let entry = logData.medicationAdherence.first(where: {
         $0.isJustToday && $0.hasSameName(as: name)
      }) else { return .failed }
      let dosage = entry.dosage ?? ""

      if let active = medicationRepository.getTrackedMedications().first(where: { $0.hasSameName(as: name) }),
         let id = active.id {
         if active.isAsNeeded {
            guard medicationRepository.updateMedication(
               id: id,
               name: active.name,
               dosage: dosage.isEmpty ? active.dosage : dosage,
               instructions: active.instructions,
               isAsNeeded: false
            ) else { return .failed }
         }
         adoptJustTodayEntry(named: active.name, medicationID: id, isAsNeeded: false, dosage: dosage)
         reloadTrackedMedications(persistingToday: true)
         return .saved
      }

      if let stopped = medicationRepository.getStoppedMedications().first(where: { $0.hasSameName(as: name) }),
         let id = stopped.id {
         return .offerResume(id: id, name: stopped.name)
      }

      let medication = TrackedMedication(name: entry.medicationName, dosage: dosage, isAsNeeded: false)
      guard let id = medicationRepository.insertMedicationWithHistory(
         medication,
         changeType: "added",
         oldValue: nil,
         newValue: entry.medicationName
      ) else { return .failed }
      adoptJustTodayEntry(named: entry.medicationName, medicationID: id, isAsNeeded: false, dosage: dosage)
      reloadTrackedMedications(persistingToday: true)
      return .saved
   }

   func updateTrackedMedication(
      id: Int64,
      name: String,
      dosage: String,
      instructions: String,
      isAsNeeded: Bool
   ) -> Bool {
      let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !trimmed.isEmpty else { return false }
      if medicationRepository.getTrackedMedications().contains(where: {
         $0.id != id && $0.hasSameName(as: trimmed)
      }) {
         return false
      }
      guard medicationRepository.updateMedication(
         id: id,
         name: trimmed,
         dosage: dosage.trimmingCharacters(in: .whitespacesAndNewlines),
         instructions: instructions.trimmingCharacters(in: .whitespacesAndNewlines),
         isAsNeeded: isAsNeeded
      ) else { return false }
      reloadTrackedMedications(persistingToday: true)
      return true
   }

   func stopTrackingMedication(id: Int64) -> Bool {
      guard medicationRepository.stopTracking(id: id) else { return false }
      reloadTrackedMedications(persistingToday: false)
      return true
   }

   func resumeTrackingMedication(id: Int64) -> Bool {
      guard medicationRepository.resumeTracking(id: id) else { return false }
      reloadTrackedMedications(persistingToday: true)
      return true
   }

   func deleteMedication(id: Int64) -> Bool {
      guard medicationRepository.deleteMedication(id: id) else { return false }
      reloadTrackedMedications(persistingToday: false)
      return true
   }

   func updateJustTodayMedication(originalName: String, name: String, dosage: String) -> Bool {
      let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !trimmed.isEmpty,
            let index = logData.medicationAdherence.firstIndex(where: {
               $0.isJustToday && $0.medicationName == originalName
            }) else { return false }
      if logData.medicationAdherence.contains(where: {
         $0.hasSameName(as: trimmed) && !($0.isJustToday && $0.medicationName == originalName)
      }) {
         return false
      }
      logData.medicationAdherence[index].medicationName = trimmed
      let trimmedDosage = dosage.trimmingCharacters(in: .whitespacesAndNewlines)
      logData.medicationAdherence[index].dosage = trimmedDosage.isEmpty ? nil : trimmedDosage
      return true
   }

   /// Removes one just-today dose and keeps an exact copy so Undo can put it back,
   /// including the stored `medicationsTaken` list. The copy stays if the day changes.
   func removeJustTodayMedication(name: String, keepsUndoUntilDismissed: Bool) {
      guard let index = logData.medicationAdherence.firstIndex(where: {
         $0.isJustToday && $0.hasSameName(as: name)
      }) else { return }

      let memory = logData.medicationAdherence
      let stored = try? logsRepository.loadLog(for: loadedDate)
      let adherenceJSON: String
      let taken: [String]
      if let stored, stored.medicationAdherence == memory {
         adherenceJSON = stored.medicationAdherenceJSON
         taken = stored.medicationsTaken
      } else {
         adherenceJSON = Self.encodeJSON(memory)
         taken = memory.filter(\.wasTaken).map(\.medicationName)
      }

      var reduced = memory
      let entry = reduced.remove(at: index)
      adoptMedicationList(reduced)
      let removedTaken = reduced.filter(\.wasTaken).map(\.medicationName)
      guard writeMedicationRecord(
         on: loadedDate,
         adherenceJSON: Self.encodeJSON(reduced),
         medicationsTaken: removedTaken
      ) else {
         adoptMedicationList(memory)
         return
      }

      pendingDailyMark = nil
      pendingJustTodayRemoval = PendingJustTodayRemoval(
         token: UUID(),
         day: loadedDate,
         entry: entry,
         adherence: memory,
         adherenceJSON: adherenceJSON,
         medicationsTaken: taken,
         staysUntilDismissed: keepsUndoUntilDismissed
      )
      scheduleMedicationUndoDismissal(staysUntilDismissed: keepsUndoUntilDismissed)
   }

   /// Marks every untaken every-day medication on the day being viewed.
   /// As-needed and just-today doses are left alone. Returns how many were marked.
   @discardableResult
   func markAllDailyMedicationsTaken(keepsUndoUntilDismissed: Bool) -> Int {
      let untaken = dailyMedicationEntries.filter { !$0.wasTaken }
      guard !untaken.isEmpty else { return 0 }

      let memory = logData.medicationAdherence
      let record = storedMedicationRecord(matching: memory)
      var updated = memory
      for entry in untaken {
         guard let index = updated.firstIndex(where: {
            $0.medicationId == entry.medicationId && !$0.isJustToday && !$0.isAsNeeded && !$0.wasTaken
         }) else { continue }
         updated[index].wasTaken = true
      }
      var taken = record.medicationsTaken
      for entry in untaken where !taken.contains(entry.medicationName) {
         taken.append(entry.medicationName)
      }

      adoptMedicationList(updated)
      guard writeMedicationRecord(
         on: loadedDate,
         adherenceJSON: Self.encodeJSON(updated),
         medicationsTaken: taken
      ) else {
         adoptMedicationList(memory)
         return 0
      }

      pendingJustTodayRemoval = nil
      pendingDailyMark = PendingDailyMark(
         token: UUID(),
         day: loadedDate,
         count: untaken.count,
         adherence: memory,
         adherenceJSON: record.adherenceJSON,
         medicationsTaken: record.medicationsTaken,
         staysUntilDismissed: keepsUndoUntilDismissed
      )
      scheduleMedicationUndoDismissal(staysUntilDismissed: keepsUndoUntilDismissed)
      return untaken.count
   }

   func undoMarkAllDailyMedications() {
      guard let pending = pendingDailyMark else { return }
      removalDismissTask?.cancel()
      removalDismissTask = nil
      guard writeMedicationRecord(
         on: pending.day,
         adherenceJSON: pending.adherenceJSON,
         medicationsTaken: pending.medicationsTaken
      ) else { return }
      if Calendar.current.isDate(loadedDate, inSameDayAs: pending.day) {
         adoptMedicationList(pending.adherence)
      }
      pendingDailyMark = nil
   }

   func undoJustTodayRemoval() {
      guard let pending = pendingJustTodayRemoval else { return }
      removalDismissTask?.cancel()
      removalDismissTask = nil
      guard writeMedicationRecord(
         on: pending.day,
         adherenceJSON: pending.adherenceJSON,
         medicationsTaken: pending.medicationsTaken
      ) else { return }
      if Calendar.current.isDate(loadedDate, inSameDayAs: pending.day) {
         adoptMedicationList(pending.adherence)
      }
      pendingJustTodayRemoval = nil
   }

   func dismissJustTodayRemoval() {
      removalDismissTask?.cancel()
      removalDismissTask = nil
      pendingJustTodayRemoval = nil
      pendingDailyMark = nil
   }

   private func scheduleMedicationUndoDismissal(staysUntilDismissed: Bool) {
      removalDismissTask?.cancel()
      guard !staysUntilDismissed else { return }
      removalDismissTask = Task { @MainActor [weak self] in
         try? await Task.sleep(nanoseconds: 5_000_000_000)
         guard !Task.isCancelled else { return }
         self?.pendingJustTodayRemoval = nil
         self?.pendingDailyMark = nil
         self?.removalDismissTask = nil
      }
   }

   private func storedMedicationRecord(matching memory: [MedicationAdherence]) -> (adherenceJSON: String, medicationsTaken: [String]) {
      if let stored = try? logsRepository.loadLog(for: loadedDate), stored.medicationAdherence == memory {
         return (stored.medicationAdherenceJSON, stored.medicationsTaken)
      }
      return (Self.encodeJSON(memory), memory.filter(\.wasTaken).map(\.medicationName))
   }

   private func adoptMedicationList(_ adherence: [MedicationAdherence]) {
      isLoadingLogData = true
      logData.medicationAdherence = adherence
      autoSaveBaseline.update([.medicationAdherence], from: logData)
      modifiedAutoSaveFields.remove(.medicationAdherence)
      isLoadingLogData = false
   }

   private func writeMedicationRecord(
      on date: Date,
      adherenceJSON: String,
      medicationsTaken: [String]
   ) -> Bool {
      do {
         var log = try logsRepository.loadLog(for: date) ?? DailyLog(date: date)
         log.medicationAdherenceJSON = adherenceJSON
         log.medicationsTaken = medicationsTaken
         try logsRepository.persistLog(log)
         return true
      } catch {
         saveState = .failed
         saveError = repositoryError(error, operation: .write, resource: "medication log")
         return false
      }
   }

   private func adoptJustTodayEntry(named name: String, medicationID: Int64, isAsNeeded: Bool, dosage: String) {
      guard let existing = logData.medicationAdherence.first(where: {
         $0.isJustToday && $0.hasSameName(as: name)
      }) else { return }
      var adopted = existing
      adopted.medicationId = medicationID
      adopted.isAsNeeded = isAsNeeded
      adopted.medicationName = name
      if !dosage.isEmpty { adopted.dosage = dosage }
      logData.medicationAdherence.removeAll {
         $0.medicationId == medicationID || ($0.isJustToday && $0.hasSameName(as: name))
      }
      logData.medicationAdherence.append(adopted)
   }

   private func matches(_ lhs: MedicationAdherence, _ rhs: MedicationAdherence) -> Bool {
      if lhs.isJustToday || rhs.isJustToday {
         return lhs.isJustToday && rhs.isJustToday && lhs.medicationName == rhs.medicationName
      }
      return lhs.medicationId == rhs.medicationId
   }

   // MARK: - Symptom Management
   
   func addSymptom(name: String) {
      let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !trimmedName.isEmpty else { return }
      
      // Check if symptom already exists
      if trackedSymptoms.contains(where: { $0.name.lowercased() == trimmedName.lowercased() }) {
         toastManager.showToast(message: "Symptom already exists", color: CloveColors.error, icon: Image(systemName: "exclamationmark.triangle"))
         return
      }
      
      let symptom = TrackedSymptom(name: trimmedName)
      let success = symptomsRepository.saveSymptom(symptom)
      
      if success {
         loadTrackedSymptoms() // Refresh the list
         toastManager.showToast(message: "Symptom added successfully", color: CloveColors.success, icon: Image(systemName: "checkmark.circle"))
      } else {
         toastManager.showToast(message: "Failed to add symptom", color: CloveColors.error)
      }
   }
   
   func updateSymptom(id: Int64, newName: String, isBinary: Bool) {
      let trimmedName = newName.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !trimmedName.isEmpty else { return }

      // Check if another symptom already has this name
      if trackedSymptoms.contains(where: { $0.name.lowercased() == trimmedName.lowercased() && $0.id != id }) {
         toastManager.showToast(message: "Symptom name already exists", color: CloveColors.error, icon: Image(systemName: "exclamationmark.triangle"))
         return
      }

      let success = symptomsRepository.updateSymptom(id: id, name: trimmedName, isBinary: isBinary)

      if success {
         loadTrackedSymptoms() // Refresh the list
         toastManager.showToast(message: "Symptom updated successfully", color: CloveColors.success, icon: Image(systemName: "checkmark.circle"))
      } else {
         toastManager.showToast(message: "Failed to update symptom", color: CloveColors.error)
      }
   }
   
   func deleteSymptom(id: Int64) {
      let success = symptomsRepository.deleteSymptom(id: id)

      if success {
         loadTrackedSymptoms() // Refresh the list
         toastManager.showToast(message: "Symptom deleted", color: CloveColors.success, icon: Image(systemName: "checkmark.circle"))
      } else {
         toastManager.showToast(message: "Failed to delete symptom", color: CloveColors.error)
      }
   }

   // MARK: - Cycle Management

   func loadCycleEntry(for date: Date) {
      let entries = cycleRepository.getCyclesForDate(date)
      let allEntries = cycleRepository.getAllCycles()
      self.cycleEntry = entries.first
      self.currentCycleDay = cycleDay(on: date, from: allEntries)
      self.isPeriodActive = periodIsActive(on: date, from: allEntries)
   }

   private func cycleDay(on date: Date, from entries: [Cycle]) -> Int? {
      let calendar = Calendar.current
      let selectedDay = calendar.startOfDay(for: date)
      let eligibleStarts = entries.filter {
         $0.isStartOfCycle && calendar.startOfDay(for: $0.date) <= selectedDay
      }
      guard let latestStart = eligibleStarts.max(by: { $0.date < $1.date }) else { return nil }

      let startDay = calendar.startOfDay(for: latestStart.date)
      let elapsedDays = calendar.dateComponents([.day], from: startDay, to: selectedDay).day ?? -1
      let day = elapsedDays + 1
      return (1...90).contains(day) ? day : nil
   }

   private func periodIsActive(on date: Date, from entries: [Cycle]) -> Bool {
      let calendar = Calendar.current
      let selectedDay = calendar.startOfDay(for: date)
      let relevantEntries = entries.filter { calendar.startOfDay(for: $0.date) <= selectedDay }
      let startEntries = relevantEntries.filter { $0.isStartOfCycle }
      guard let latestStart = startEntries.max(by: { $0.date < $1.date }) else { return false }

      let startDay = calendar.startOfDay(for: latestStart.date)
      let elapsedDays = calendar.dateComponents([.day], from: startDay, to: selectedDay).day ?? -1
      guard (0...14).contains(elapsedDays) else { return false }

      return !relevantEntries.contains {
         ($0.isEndOfCycle == true || $0.flow == .noFlow) && calendar.startOfDay(for: $0.date) >= startDay
      }
   }

   func deleteCycleEntry() {
      guard let deletedEntry = cycleEntry, let id = deletedEntry.id else { return }
      if cycleRepository.delete(id: id) {
         loadCycleEntry(for: selectedDate)
         toastManager.showToast(
            message: "Cycle entry deleted",
            color: CloveColors.secondaryText,
            icon: Image(systemName: "trash"),
            duration: 8,
            actionTitle: "Undo"
         ) { [weak self] in
            guard self?.cycleRepository.save([deletedEntry]) == true else { return }
            self?.loadCycleEntry(for: deletedEntry.date)
         }
      } else {
         toastManager.showToast(
            message: "Failed to delete cycle entry",
            color: CloveColors.error
         )
      }
   }
}

struct PendingJustTodayRemoval: Equatable {
   let token: UUID
   let day: Date
   let entry: MedicationAdherence
   let adherence: [MedicationAdherence]
   let adherenceJSON: String
   let medicationsTaken: [String]
   let staysUntilDismissed: Bool
}

struct PendingDailyMark: Equatable {
   let token: UUID
   let day: Date
   let count: Int
   let adherence: [MedicationAdherence]
   let adherenceJSON: String
   let medicationsTaken: [String]
   let staysUntilDismissed: Bool
}

private struct AutoSaveSnapshot {
   var mood: Double?
   var painLevel: Double?
   var energyLevel: Double?
   var waterIntake: Int
   var sleep: SleepPeriod?
   var isFlareDay: Bool
   var weather: String?
   var notes: String?
   var medicationAdherence: [MedicationAdherence]
   var symptomRatings: [SymptomRatingVM]

   init(logData: LogData) {
      mood = logData.mood
      painLevel = logData.painLevel
      energyLevel = logData.energyLevel
      waterIntake = logData.waterIntake
      sleep = logData.sleep
      isFlareDay = logData.isFlareDay
      weather = logData.weather
      notes = logData.notes
      medicationAdherence = logData.medicationAdherence
      symptomRatings = logData.symptomRatings
   }

   func matches(_ field: TodayViewModel.AutoSaveField, in logData: LogData) -> Bool {
      switch field {
      case .mood: mood == logData.mood
      case .painLevel: painLevel == logData.painLevel
      case .energyLevel: energyLevel == logData.energyLevel
      case .hydration: waterIntake == logData.waterIntake
      case .sleep: sleep == logData.sleep
      case .isFlareDay: isFlareDay == logData.isFlareDay
      case .weather: weather == logData.weather
      case .notes: notes == logData.notes
      case .medicationAdherence: medicationAdherence == logData.medicationAdherence
      case .symptomRatings: symptomRatings == logData.symptomRatings
      }
   }

   mutating func update(_ fields: Set<TodayViewModel.AutoSaveField>, from logData: LogData) {
      for field in fields {
         switch field {
         case .mood: mood = logData.mood
         case .painLevel: painLevel = logData.painLevel
         case .energyLevel: energyLevel = logData.energyLevel
         case .hydration: waterIntake = logData.waterIntake
         case .sleep: sleep = logData.sleep
         case .isFlareDay: isFlareDay = logData.isFlareDay
         case .weather: weather = logData.weather
         case .notes: notes = logData.notes
         case .medicationAdherence: medicationAdherence = logData.medicationAdherence
         case .symptomRatings: symptomRatings = logData.symptomRatings
         }
      }
   }
}
