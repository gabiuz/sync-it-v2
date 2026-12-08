import CoreLocation
import Flutter
import HealthKit
import Photos
import UIKit
import UniformTypeIdentifiers

final class IncomingFilesCoordinator: NSObject, FlutterStreamHandler {
  static let shared = IncomingFilesCoordinator()

  private let methodChannelName = "com.gabiuz.gpx_lab/incoming_files"
  private let eventChannelName = "com.gabiuz.gpx_lab/incoming_files_events"
  private let supportedExtensions: Set<String> = ["gpx", "tcx", "fit", "kml"]
  private let maxIncomingFiles = 20
  private let maxIncomingFileBytes = 50 * 1024 * 1024 // 50 MB
  private let maxBatchBytes = 100 * 1024 * 1024 // 100 MB
  private let initialReadTimeoutSeconds: TimeInterval = 15.0

  private let ioQueue = DispatchQueue(label: "com.gabiuz.gpx_lab.incoming_io", qos: .userInitiated)
  private let initialGroup = DispatchGroup()
  private var initialBatch: [String: Any]?
  private var eventSink: FlutterEventSink?
  private var isRegistered = false

  func register(with messenger: FlutterBinaryMessenger) {
    guard !isRegistered else { return }
    isRegistered = true

    let methodChannel = FlutterMethodChannel(
      name: methodChannelName,
      binaryMessenger: messenger
    )
    methodChannel.setMethodCallHandler { [weak self] call, result in
      guard let self else {
        result(nil)
        return
      }
      if call.method == "getInitialIncomingSources" {
        var didRespond = false
        let timeoutWork = DispatchWorkItem {
          guard !didRespond else { return }
          didRespond = true
          result(nil)
        }
        DispatchQueue.main.asyncAfter(
          deadline: .now() + self.initialReadTimeoutSeconds,
          execute: timeoutWork
        )
        self.initialGroup.notify(queue: .main) {
          timeoutWork.cancel()
          guard !didRespond else { return }
          didRespond = true
          let payload = self.initialBatch
          self.initialBatch = nil
          result(payload)
        }
      } else {
        result(FlutterMethodNotImplemented)
      }
    }

    let eventChannel = FlutterEventChannel(
      name: eventChannelName,
      binaryMessenger: messenger
    )
    eventChannel.setStreamHandler(self)
  }

  func handleIncomingUrls(_ urls: [URL]) {
    guard !urls.isEmpty else { return }
    let hasActiveSink = (eventSink != nil)
    let group = initialGroup
    if !hasActiveSink {
      group.enter()
    }
    ioQueue.async { [weak self] in
      guard let self else {
        if !hasActiveSink {
          group.leave()
        }
        return
      }
      let batch = self.extractBatch(from: urls)
      DispatchQueue.main.async {
        if let batch {
          if let sink = self.eventSink {
            sink(batch)
          } else {
            self.mergeInitialBatch(batch)
          }
        }
        if !hasActiveSink {
          group.leave()
        }
      }
    }
  }

  private func mergeInitialBatch(_ batch: [String: Any]) {
    guard var existing = initialBatch else {
      initialBatch = batch
      return
    }
    var existingFiles = (existing["files"] as? [[String: Any]]) ?? []
    var existingErrors = (existing["errors"] as? [String]) ?? []
    let newFiles = (batch["files"] as? [[String: Any]]) ?? []
    let newErrors = (batch["errors"] as? [String]) ?? []
    existingErrors.append(contentsOf: newErrors)

    var totalBatchBytes = existingFiles.reduce(0) { sum, file in
      sum + ((file["bytes"] as? FlutterStandardTypedData)?.data.count ?? 0)
    }

    for file in newFiles {
      if existingFiles.count >= maxIncomingFiles {
        existingErrors.append(
          "Too many shared files. GPX Lab supports up to \(maxIncomingFiles) files at once."
        )
        break
      }
      let fileName = (file["fileName"] as? String) ?? "shared_activity"
      let fileSize = (file["bytes"] as? FlutterStandardTypedData)?.data.count ?? 0
      if totalBatchBytes + fileSize > maxBatchBytes {
        existingErrors.append(
          "Shared file \"\(fileName)\" exceeds the 100 MB total batch size limit."
        )
        continue
      }
      totalBatchBytes += fileSize
      existingFiles.append(file)
    }

    existing["files"] = existingFiles
    existing["errors"] = existingErrors
    initialBatch = existing
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    eventSink = events
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    eventSink = nil
    return nil
  }

  private func extractBatch(from urls: [URL]) -> [String: Any]? {
    guard !urls.isEmpty else { return nil }
    if urls.count > maxIncomingFiles {
      return [
        "files": [[String: Any]](),
        "errors": [
          "Too many shared files (\(urls.count)). GPX Lab supports up to \(maxIncomingFiles) files at once."
        ]
      ]
    }

    var files: [[String: Any]] = []
    var errors: [String] = []
    var totalBatchBytes = 0

    for url in urls {
      let fileName = url.lastPathComponent.isEmpty ? "shared_activity" : url.lastPathComponent
      let ext = url.pathExtension.lowercased()
      if !ext.isEmpty && !supportedExtensions.contains(ext) {
        errors.append(
          "Unsupported file type \"\(fileName)\". GPX Lab only supports .gpx, .tcx, .fit, and .kml files."
        )
        continue
      }

      let accessing = url.startAccessingSecurityScopedResource()
      defer {
        if accessing {
          url.stopAccessingSecurityScopedResource()
        }
      }

      if let values = try? url.resourceValues(forKeys: [.fileSizeKey]),
         let fileSize = values.fileSize {
        if fileSize > maxIncomingFileBytes {
          errors.append("Shared file \"\(fileName)\" exceeds the 50 MB size limit.")
          continue
        }
        if totalBatchBytes + fileSize > maxBatchBytes {
          errors.append("Shared file \"\(fileName)\" exceeds the 100 MB total batch size limit.")
          continue
        }
      }

      let remainingBatchBytes = maxBatchBytes - totalBatchBytes
      if remainingBatchBytes <= 0 {
        errors.append("Shared file \"\(fileName)\" exceeds the 100 MB total batch size limit.")
        continue
      }
      let maxForFile = min(maxIncomingFileBytes, remainingBatchBytes)

      do {
        guard let data = try readBoundedData(from: url, maxBytes: maxForFile) else {
          if maxForFile < maxIncomingFileBytes {
            errors.append("Shared file \"\(fileName)\" exceeds the 100 MB total batch size limit.")
          } else {
            errors.append("Shared file \"\(fileName)\" exceeds the 50 MB size limit.")
          }
          continue
        }
        totalBatchBytes += data.count
        files.append([
          "fileName": fileName,
          "bytes": FlutterStandardTypedData(bytes: data)
        ])
      } catch {
        errors.append("Unable to read shared file \"\(fileName)\".")
      }
    }

    if files.isEmpty && errors.isEmpty {
      return nil
    }
    return [
      "files": files,
      "errors": errors
    ]
  }

  private func readBoundedData(from url: URL, maxBytes: Int) throws -> Data? {
    let handle = try FileHandle(forReadingFrom: url)
    defer {
      try? handle.close()
    }
    let data = try handle.read(upToCount: maxBytes + 1) ?? Data()
    if data.count > maxBytes {
      return nil
    }
    return data
  }
}

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    if let url = launchOptions?[.url] as? URL, url.isFileURL {
      IncomingFilesCoordinator.shared.handleIncomingUrls([url])
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  override func application(
    _ app: UIApplication,
    open url: URL,
    options: [UIApplication.OpenURLOptionsKey: Any] = [:]
  ) -> Bool {
    guard url.isFileURL else {
      return super.application(app, open: url, options: options)
    }
    IncomingFilesCoordinator.shared.handleIncomingUrls([url])
    return true
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    IncomingFilesCoordinator.shared.register(with: engineBridge.applicationRegistrar.messenger())
    HealthKitBridge.shared.register(with: engineBridge.applicationRegistrar.messenger())
    StickerImageBridge.shared.register(with: engineBridge.applicationRegistrar.messenger())
  }
}

final class HealthKitBridge {
  static let shared = HealthKitBridge()

  private let channelName = "com.gabiuz.gpx_lab/health"
  private let healthStore = HKHealthStore()
  private let maxSamplesPerQuery = 100_000
  private let maxRoutePoints = 100_000
  private let maxTimeSpanMs: Int = 7 * 24 * 60 * 60 * 1000 // 7 days
  private let queryTimeoutSeconds: TimeInterval = 30.0
  private var isRegistered = false

  private var readTypes: Set<HKObjectType> {
    var types: Set<HKObjectType> = [
      HKObjectType.workoutType(),
      HKSeriesType.workoutRoute(),
    ]
    let quantityIds: [HKQuantityTypeIdentifier] = [
      .heartRate,
      .stepCount,
      .distanceWalkingRunning,
      .distanceCycling,
      .distanceSwimming,
      .activeEnergyBurned,
    ]
    for id in quantityIds {
      if let qtyType = HKObjectType.quantityType(forIdentifier: id) {
        types.insert(qtyType)
      }
    }
    return types
  }

  private var biometricsReadTypes: Set<HKObjectType> {
    var types: Set<HKObjectType> = []
    let quantityIds: [HKQuantityTypeIdentifier] = [
      .heartRate,
      .stepCount,
      .activeEnergyBurned,
    ]
    for id in quantityIds {
      if let qtyType = HKObjectType.quantityType(forIdentifier: id) {
        types.insert(qtyType)
      }
    }
    return types
  }

  func register(with messenger: FlutterBinaryMessenger) {
    guard !isRegistered else { return }
    isRegistered = true

    let channel = FlutterMethodChannel(name: channelName, binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else {
        result(FlutterError(code: "DEALLOCATED", message: nil, details: nil))
        return
      }
      switch call.method {
      case "checkAvailability":
        result(HKHealthStore.isHealthDataAvailable() ? "available" : "unavailable")
      case "requestPermissions":
        self.handleRequestPermissions(types: self.readTypes, result: result)
      case "requestBiometricsPermissions":
        self.handleRequestPermissions(types: self.biometricsReadTypes, result: result)
      case "listRecentWorkouts":
        let args = call.arguments as? [String: Any]
        let lookbackDays = (args?["lookbackDays"] as? Int) ?? 30
        let limit = (args?["limit"] as? Int) ?? 50
        self.handleListRecentWorkouts(
          lookbackDays: max(1, min(365, lookbackDays)),
          limit: max(1, min(200, limit)),
          result: result
        )
      case "readWorkoutPayload":
        self.handleReadWorkoutPayload(arguments: call.arguments, result: result)
      case "readBiometrics":
        self.handleReadBiometrics(arguments: call.arguments, result: result)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func handleRequestPermissions(
    types: Set<HKObjectType>,
    result: @escaping FlutterResult
  ) {
    guard HKHealthStore.isHealthDataAvailable() else {
      result("unavailable")
      return
    }
    healthStore.requestAuthorization(toShare: [], read: types) { success, error in
      DispatchQueue.main.async {
        if let error {
          result(
            FlutterError(
              code: "HEALTH_PERMISSION_ERROR",
              message: error.localizedDescription,
              details: nil
            )
          )
          return
        }
        result(success ? "granted" : "denied")
      }
    }
  }

  private func handleListRecentWorkouts(lookbackDays: Int, limit: Int, result: @escaping FlutterResult) {
    guard HKHealthStore.isHealthDataAvailable() else {
      result([])
      return
    }

    let endDate = Date()
    let startDate = Calendar.current.date(byAdding: .day, value: -lookbackDays, to: endDate) ?? endDate
    let predicate = HKQuery.predicateForSamples(withStart: startDate, end: endDate, options: [])
    let sort = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)

    let stateLock = NSLock()
    var didFinish = false
    var activeQueries: [HKQuery] = []

    func trackQuery(_ q: HKQuery) -> Bool {
      stateLock.lock()
      if didFinish {
        stateLock.unlock()
        return false
      }
      activeQueries.append(q)
      stateLock.unlock()
      healthStore.execute(q)
      return true
    }

    func finishOnce(_ value: Any?) {
      stateLock.lock()
      if didFinish {
        stateLock.unlock()
        return
      }
      didFinish = true
      let queriesToStop = activeQueries
      stateLock.unlock()
      if value is FlutterError {
        for q in queriesToStop {
          healthStore.stop(q)
        }
      }
      DispatchQueue.main.async {
        result(value)
      }
    }

    let timeoutWork = DispatchWorkItem {
      finishOnce(
        FlutterError(
          code: "HEALTH_TIMEOUT",
          message: "Reading Apple Health workouts timed out.",
          details: nil
        )
      )
    }
    DispatchQueue.global(qos: .userInitiated).asyncAfter(
      deadline: .now() + queryTimeoutSeconds,
      execute: timeoutWork
    )

    let query = HKSampleQuery(
      sampleType: HKObjectType.workoutType(),
      predicate: predicate,
      limit: limit,
      sortDescriptors: [sort]
    ) { [weak self] _, samples, error in
      guard let self else {
        timeoutWork.cancel()
        finishOnce([])
        return
      }
      if let error {
        timeoutWork.cancel()
        finishOnce(FlutterError(code: "HEALTH_READ_ERROR", message: error.localizedDescription, details: nil))
        return
      }

      let workouts = (samples as? [HKWorkout]) ?? []
      if workouts.isEmpty {
        timeoutWork.cancel()
        finishOnce([[String: Any]]())
        return
      }

      var serialized = Array<[String: Any]?>(repeating: nil, count: workouts.count)
      var nextIndex = 0
      var remaining = workouts.count
      let maxConcurrentProbes = 4

      func scheduleNext() {
        stateLock.lock()
        if didFinish || nextIndex >= workouts.count {
          stateLock.unlock()
          return
        }
        let index = nextIndex
        nextIndex += 1
        stateLock.unlock()

        let workout = workouts[index]
        self.detectAvailableChannels(for: workout, trackQuery: trackQuery) { channels in
          let distanceMeters = workout.totalDistance?.doubleValue(for: .meter())
          let calories = workout.totalEnergyBurned?.doubleValue(for: .kilocalorie())
          var map: [String: Any] = [
            "id": workout.uuid.uuidString,
            "sportType": Self.sportName(for: workout.workoutActivityType),
            "startTimeMs": Int(workout.startDate.timeIntervalSince1970 * 1000.0),
            "endTimeMs": Int(workout.endDate.timeIntervalSince1970 * 1000.0),
            "sourceAppName": workout.sourceRevision.source.name,
            "availableChannels": channels,
          ]
          if let distanceMeters {
            map["distanceMeters"] = distanceMeters
          }
          if let calories {
            map["calories"] = Int(calories.rounded())
          }

          stateLock.lock()
          serialized[index] = map
          remaining -= 1
          let allDone = (remaining == 0)
          let resultItems = allDone ? serialized.compactMap { $0 } : nil
          stateLock.unlock()

          if let resultItems {
            timeoutWork.cancel()
            finishOnce(resultItems)
          } else {
            scheduleNext()
          }
        }
      }

      let initialWorkers = min(maxConcurrentProbes, workouts.count)
      for _ in 0..<initialWorkers {
        scheduleNext()
      }
    }

    _ = trackQuery(query)
  }

  private func detectAvailableChannels(
    for workout: HKWorkout,
    trackQuery: @escaping (HKQuery) -> Bool,
    completion: @escaping ([String]) -> Void
  ) {
    let group = DispatchGroup()
    let lock = NSLock()
    var channels: [String] = []

    if let d = workout.totalDistance?.doubleValue(for: .meter()), d > 0 {
      channels.append("distance")
    }

    let timePredicate = HKQuery.predicateForSamples(
      withStart: workout.startDate,
      end: workout.endDate,
      options: []
    )

    // Check GPS route presence.
    group.enter()
    let routeQuery = HKSampleQuery(
      sampleType: HKSeriesType.workoutRoute(),
      predicate: HKQuery.predicateForObjects(from: workout),
      limit: 1,
      sortDescriptors: nil
    ) { _, samples, error in
      if let nsError = error as NSError? {
        NSLog("GPX Lab HealthKit route probe failed: domain=%@ code=%d", nsError.domain, nsError.code)
      } else if let samples, !samples.isEmpty {
        lock.lock()
        channels.append("gps")
        lock.unlock()
      }
      group.leave()
    }
    if !trackQuery(routeQuery) {
      group.leave()
    }

    // Check Heart Rate presence.
    if let hrType = HKObjectType.quantityType(forIdentifier: .heartRate) {
      group.enter()
      let hrQuery = HKSampleQuery(
        sampleType: hrType,
        predicate: timePredicate,
        limit: 1,
        sortDescriptors: nil
      ) { _, samples, error in
        if let nsError = error as NSError? {
          NSLog("GPX Lab HealthKit heartRate probe failed: domain=%@ code=%d", nsError.domain, nsError.code)
        } else if let samples, !samples.isEmpty {
          lock.lock()
          channels.append("heartRate")
          lock.unlock()
        }
        group.leave()
      }
      if !trackQuery(hrQuery) {
        group.leave()
      }
    }

    // Check Step/Cadence presence.
    if let stepType = HKObjectType.quantityType(forIdentifier: .stepCount) {
      group.enter()
      let stepQuery = HKSampleQuery(
        sampleType: stepType,
        predicate: timePredicate,
        limit: 1,
        sortDescriptors: nil
      ) { _, samples, error in
        if let nsError = error as NSError? {
          NSLog("GPX Lab HealthKit cadence probe failed: domain=%@ code=%d", nsError.domain, nsError.code)
        } else if let samples, !samples.isEmpty {
          lock.lock()
          channels.append("cadence")
          lock.unlock()
        }
        group.leave()
      }
      if !trackQuery(stepQuery) {
        group.leave()
      }
    }

    group.notify(queue: .global(qos: .userInitiated)) {
      completion(channels)
    }
  }

  private func handleReadWorkoutPayload(arguments: Any?, result: @escaping FlutterResult) {
    guard HKHealthStore.isHealthDataAvailable() else {
      result(nil)
      return
    }
    guard
      let args = arguments as? [String: Any],
      let idString = args["id"] as? String,
      let startMs = args["startTimeMs"] as? Int,
      let endMs = args["endTimeMs"] as? Int
    else {
      result(FlutterError(code: "INVALID_ARGS", message: "Missing workout id or time range.", details: nil))
      return
    }
    guard endMs >= startMs && (endMs - startMs) <= maxTimeSpanMs else {
      result(FlutterError(code: "INVALID_ARGS", message: "Workout time range is invalid or exceeds 7 days.", details: nil))
      return
    }

    let startDate = Date(timeIntervalSince1970: Double(startMs) / 1000.0)
    let endDate = Date(timeIntervalSince1970: Double(endMs) / 1000.0)
    let timePredicate = HKQuery.predicateForSamples(withStart: startDate, end: endDate, options: [])

    let group = DispatchGroup()
    let stateLock = NSLock()
    var didFinish = false
    var firstError: Error?
    var executedQueries: [HKQuery] = []

    func recordError(_ error: Error?) {
      guard let error else { return }
      stateLock.lock()
      if firstError == nil {
        firstError = error
      }
      stateLock.unlock()
    }

    @discardableResult
    func executeTracked(_ query: HKQuery) -> Bool {
      stateLock.lock()
      if didFinish {
        stateLock.unlock()
        return false
      }
      executedQueries.append(query)
      stateLock.unlock()
      healthStore.execute(query)
      return true
    }

    func finishOnce(_ value: Any?) {
      stateLock.lock()
      if didFinish {
        stateLock.unlock()
        return
      }
      didFinish = true
      let queriesToStop = executedQueries
      stateLock.unlock()
      if value is FlutterError {
        for q in queriesToStop {
          healthStore.stop(q)
        }
      }
      DispatchQueue.main.async {
        result(value)
      }
    }

    let timeoutWork = DispatchWorkItem {
      finishOnce(
        FlutterError(
          code: "HEALTH_TIMEOUT",
          message: "Reading Apple Health workout timed out.",
          details: nil
        )
      )
    }
    DispatchQueue.global(qos: .userInitiated).asyncAfter(
      deadline: .now() + queryTimeoutSeconds,
      execute: timeoutWork
    )

    var routePoints: [[String: Any]] = []
    var hrSamples: [[String: Any]] = []
    var stepIntervals: [[String: Any]] = []
    var distanceSamples: [[String: Any]] = []
    var totalDistance: Double = 0
    var totalCalories: Double = 0

    // 1. Query workout route if UUID is valid.
    if let uuid = UUID(uuidString: idString) {
      group.enter()
      let workoutPredicate = HKQuery.predicateForObject(with: uuid)
      let workoutQuery = HKSampleQuery(
        sampleType: HKObjectType.workoutType(),
        predicate: workoutPredicate,
        limit: 1,
        sortDescriptors: nil
      ) { [weak self] _, samples, error in
        recordError(error)
        guard let self, let workout = samples?.first as? HKWorkout else {
          group.leave()
          return
        }
        let routePredicate = HKQuery.predicateForObjects(from: workout)
        let routeQuery = HKSampleQuery(
          sampleType: HKSeriesType.workoutRoute(),
          predicate: routePredicate,
          limit: 50,
          sortDescriptors: nil
        ) { [weak self] _, routeSamples, routeError in
          recordError(routeError)
          guard let self, let routes = routeSamples as? [HKWorkoutRoute], !routes.isEmpty else {
            group.leave()
            return
          }
          let routeGroup = DispatchGroup()
          for route in routes {
            routeGroup.enter()
            var leftRouteGroup = false
            let locQuery = HKWorkoutRouteQuery(route: route) { query, locations, done, locError in
              recordError(locError)
              var capped = false
              if let locations {
                let mapped: [[String: Any]] = locations.map { loc in
                  var pt: [String: Any] = [
                    "timestampMs": Int(loc.timestamp.timeIntervalSince1970 * 1000.0),
                    "latitude": loc.coordinate.latitude,
                    "longitude": loc.coordinate.longitude,
                  ]
                  if loc.verticalAccuracy >= 0 {
                    pt["elevationMeters"] = loc.altitude
                  }
                  return pt
                }
                stateLock.lock()
                let remaining = self.maxRoutePoints - routePoints.count
                if remaining > 0 {
                  routePoints.append(contentsOf: mapped.prefix(remaining))
                }
                capped = routePoints.count >= self.maxRoutePoints
                stateLock.unlock()
                if capped {
                  self.healthStore.stop(query)
                }
              }
              if done || capped || locError != nil {
                stateLock.lock()
                let shouldLeave = !leftRouteGroup
                leftRouteGroup = true
                stateLock.unlock()
                if shouldLeave {
                  routeGroup.leave()
                }
              }
            }
            if !executeTracked(locQuery) {
              routeGroup.leave()
            }
          }
          routeGroup.notify(queue: .global(qos: .userInitiated)) {
            group.leave()
          }
        }
        if !executeTracked(routeQuery) {
          group.leave()
        }
      }
      if !executeTracked(workoutQuery) {
        group.leave()
      }
    }

    // 2. Heart rate samples.
    if let hrType = HKObjectType.quantityType(forIdentifier: .heartRate) {
      group.enter()
      let hrUnit = HKUnit.count().unitDivided(by: .minute())
      let query = HKSampleQuery(
        sampleType: hrType,
        predicate: timePredicate,
        limit: maxSamplesPerQuery,
        sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)]
      ) { _, samples, error in
        recordError(error)
        let mapped: [[String: Any]] = ((samples as? [HKQuantitySample]) ?? []).map { s in
          [
            "timestampMs": Int(s.startDate.timeIntervalSince1970 * 1000.0),
            "bpm": Int(s.quantity.doubleValue(for: hrUnit).rounded()),
          ]
        }
        stateLock.lock()
        hrSamples.append(contentsOf: mapped)
        stateLock.unlock()
        group.leave()
      }
      if !executeTracked(query) {
        group.leave()
      }
    }

    // 3. Step intervals (for cadence derivation).
    if let stepType = HKObjectType.quantityType(forIdentifier: .stepCount) {
      group.enter()
      let query = HKSampleQuery(
        sampleType: stepType,
        predicate: timePredicate,
        limit: maxSamplesPerQuery,
        sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)]
      ) { _, samples, error in
        recordError(error)
        let mapped: [[String: Any]] = ((samples as? [HKQuantitySample]) ?? []).map { s in
          [
            "startTimeMs": Int(s.startDate.timeIntervalSince1970 * 1000.0),
            "endTimeMs": Int(s.endDate.timeIntervalSince1970 * 1000.0),
            "steps": Int(s.quantity.doubleValue(for: .count()).rounded()),
          ]
        }
        stateLock.lock()
        stepIntervals.append(contentsOf: mapped)
        stateLock.unlock()
        group.leave()
      }
      if !executeTracked(query) {
        group.leave()
      }
    }

    // 4. Distance samples (walking/running, cycling, swimming).
    let distanceIds: [HKQuantityTypeIdentifier] = [
      .distanceWalkingRunning,
      .distanceCycling,
      .distanceSwimming,
    ]
    for id in distanceIds {
      if let distType = HKObjectType.quantityType(forIdentifier: id) {
        group.enter()
        let query = HKSampleQuery(
          sampleType: distType,
          predicate: timePredicate,
          limit: maxSamplesPerQuery,
          sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)]
        ) { _, samples, error in
          recordError(error)
          var localSum = 0.0
          let mapped: [[String: Any]] = ((samples as? [HKQuantitySample]) ?? []).map { s in
            let meters = s.quantity.doubleValue(for: .meter())
            localSum += meters
            return [
              "startTimeMs": Int(s.startDate.timeIntervalSince1970 * 1000.0),
              "endTimeMs": Int(s.endDate.timeIntervalSince1970 * 1000.0),
              "distanceMeters": meters,
            ]
          }
          stateLock.lock()
          distanceSamples.append(contentsOf: mapped)
          totalDistance += localSum
          stateLock.unlock()
          group.leave()
        }
        if !executeTracked(query) {
          group.leave()
        }
      }
    }

    // 5. Active calories burned.
    if let calType = HKObjectType.quantityType(forIdentifier: .activeEnergyBurned) {
      group.enter()
      let query = HKSampleQuery(
        sampleType: calType,
        predicate: timePredicate,
        limit: maxSamplesPerQuery,
        sortDescriptors: nil
      ) { _, samples, error in
        recordError(error)
        let sum = ((samples as? [HKQuantitySample]) ?? []).reduce(0.0) { acc, s in
          acc + s.quantity.doubleValue(for: .kilocalorie())
        }
        stateLock.lock()
        totalCalories += sum
        stateLock.unlock()
        group.leave()
      }
      if !executeTracked(query) {
        group.leave()
      }
    }

    group.notify(queue: .global(qos: .userInitiated)) {
      timeoutWork.cancel()
      stateLock.lock()
      let capturedError = firstError
      let capturedRoute = routePoints
      let capturedHr = hrSamples
      let capturedSteps = stepIntervals
      let capturedDist = distanceSamples
      let capturedTotalDist = totalDistance
      let capturedTotalCal = totalCalories
      stateLock.unlock()

      if let capturedError {
        finishOnce(
          FlutterError(
            code: "HEALTH_READ_ERROR",
            message: capturedError.localizedDescription,
            details: nil
          )
        )
        return
      }

      var payload: [String: Any] = [
        "routePoints": capturedRoute,
        "heartRateSamples": capturedHr,
        "cadenceSamples": [[String: Any]](),
        "stepIntervals": capturedSteps,
        "distanceSamples": capturedDist,
      ]
      if capturedTotalDist > 0 {
        payload["totalDistanceMeters"] = capturedTotalDist
      }
      if capturedTotalCal > 0 {
        payload["totalCalories"] = Int(capturedTotalCal.rounded())
      }
      finishOnce(payload)
    }
  }

  private func handleReadBiometrics(arguments: Any?, result: @escaping FlutterResult) {
    guard HKHealthStore.isHealthDataAvailable() else {
      result(nil)
      return
    }
    guard
      let args = arguments as? [String: Any],
      let startMs = args["startTimeMs"] as? Int,
      let endMs = args["endTimeMs"] as? Int
    else {
      result(FlutterError(code: "INVALID_ARGS", message: "Missing biometrics time range.", details: nil))
      return
    }
    guard endMs >= startMs && (endMs - startMs) <= maxTimeSpanMs else {
      result(FlutterError(code: "INVALID_ARGS", message: "Biometrics time range is invalid or exceeds 7 days.", details: nil))
      return
    }

    let startDate = Date(timeIntervalSince1970: Double(startMs) / 1000.0)
    let endDate = Date(timeIntervalSince1970: Double(endMs) / 1000.0)
    let timePredicate = HKQuery.predicateForSamples(withStart: startDate, end: endDate, options: [])

    let group = DispatchGroup()
    let stateLock = NSLock()
    var didFinish = false
    var firstError: Error?
    var executedQueries: [HKQuery] = []

    func recordError(_ error: Error?) {
      guard let error else { return }
      stateLock.lock()
      if firstError == nil {
        firstError = error
      }
      stateLock.unlock()
    }

    @discardableResult
    func executeTracked(_ query: HKQuery) -> Bool {
      stateLock.lock()
      if didFinish {
        stateLock.unlock()
        return false
      }
      executedQueries.append(query)
      stateLock.unlock()
      healthStore.execute(query)
      return true
    }

    func finishOnce(_ value: Any?) {
      stateLock.lock()
      if didFinish {
        stateLock.unlock()
        return
      }
      didFinish = true
      let queriesToStop = executedQueries
      stateLock.unlock()
      if value is FlutterError {
        for q in queriesToStop {
          healthStore.stop(q)
        }
      }
      DispatchQueue.main.async {
        result(value)
      }
    }

    let timeoutWork = DispatchWorkItem {
      finishOnce(
        FlutterError(
          code: "HEALTH_TIMEOUT",
          message: "Reading Apple Health biometrics timed out.",
          details: nil
        )
      )
    }
    DispatchQueue.global(qos: .userInitiated).asyncAfter(
      deadline: .now() + queryTimeoutSeconds,
      execute: timeoutWork
    )

    var hrSamples: [[String: Any]] = []
    var stepIntervals: [[String: Any]] = []
    var totalCalories: Double = 0

    if let hrType = HKObjectType.quantityType(forIdentifier: .heartRate) {
      group.enter()
      let unit = HKUnit.count().unitDivided(by: .minute())
      let query = HKSampleQuery(
        sampleType: hrType,
        predicate: timePredicate,
        limit: maxSamplesPerQuery,
        sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)]
      ) { _, samples, error in
        recordError(error)
        let mapped: [[String: Any]] = ((samples as? [HKQuantitySample]) ?? []).map { s in
          [
            "timestampMs": Int(s.startDate.timeIntervalSince1970 * 1000.0),
            "bpm": Int(s.quantity.doubleValue(for: unit).rounded()),
          ]
        }
        stateLock.lock()
        hrSamples.append(contentsOf: mapped)
        stateLock.unlock()
        group.leave()
      }
      if !executeTracked(query) {
        group.leave()
      }
    }

    if let stepType = HKObjectType.quantityType(forIdentifier: .stepCount) {
      group.enter()
      let query = HKSampleQuery(
        sampleType: stepType,
        predicate: timePredicate,
        limit: maxSamplesPerQuery,
        sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)]
      ) { _, samples, error in
        recordError(error)
        let mapped: [[String: Any]] = ((samples as? [HKQuantitySample]) ?? []).map { s in
          [
            "startTimeMs": Int(s.startDate.timeIntervalSince1970 * 1000.0),
            "endTimeMs": Int(s.endDate.timeIntervalSince1970 * 1000.0),
            "steps": Int(s.quantity.doubleValue(for: .count()).rounded()),
          ]
        }
        stateLock.lock()
        stepIntervals.append(contentsOf: mapped)
        stateLock.unlock()
        group.leave()
      }
      if !executeTracked(query) {
        group.leave()
      }
    }

    if let calType = HKObjectType.quantityType(forIdentifier: .activeEnergyBurned) {
      group.enter()
      let query = HKSampleQuery(
        sampleType: calType,
        predicate: timePredicate,
        limit: maxSamplesPerQuery,
        sortDescriptors: nil
      ) { _, samples, error in
        recordError(error)
        let sum = ((samples as? [HKQuantitySample]) ?? []).reduce(0.0) { acc, s in
          acc + s.quantity.doubleValue(for: .kilocalorie())
        }
        stateLock.lock()
        totalCalories += sum
        stateLock.unlock()
        group.leave()
      }
      if !executeTracked(query) {
        group.leave()
      }
    }

    group.notify(queue: .global(qos: .userInitiated)) {
      timeoutWork.cancel()
      stateLock.lock()
      let capturedError = firstError
      let capturedHr = hrSamples
      let capturedSteps = stepIntervals
      let capturedTotalCal = totalCalories
      stateLock.unlock()

      if let capturedError {
        finishOnce(
          FlutterError(
            code: "HEALTH_READ_ERROR",
            message: capturedError.localizedDescription,
            details: nil
          )
        )
        return
      }

      var payload: [String: Any] = [
        "heartRateSamples": capturedHr,
        "cadenceSamples": [[String: Any]](),
        "stepIntervals": capturedSteps,
      ]
      if capturedTotalCal > 0 {
        payload["totalCalories"] = Int(capturedTotalCal.rounded())
      }
      finishOnce(payload)
    }
  }

  private static func sportName(for type: HKWorkoutActivityType) -> String {
    switch type {
    case .running:
      return "HKWorkoutActivityTypeRunning"
    case .cycling:
      return "HKWorkoutActivityTypeCycling"
    case .walking:
      return "HKWorkoutActivityTypeWalking"
    case .hiking:
      return "HKWorkoutActivityTypeHiking"
    case .swimming:
      return "HKWorkoutActivityTypeSwimming"
    default:
      return "HKWorkoutActivityTypeOther"
    }
  }
}

final class StickerImageBridge {
  static let shared = StickerImageBridge()

  private let channelName = "com.gabiuz.gpx_lab/sticker_image"
  private let maxPngBytes = 25 * 1024 * 1024 // 25 MB
  private let fallbackFileName = "gpx_lab_sticker.png"
  private var isRegistered = false

  func register(with messenger: FlutterBinaryMessenger) {
    guard !isRegistered else { return }
    isRegistered = true

    let channel = FlutterMethodChannel(name: channelName, binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else {
        DispatchQueue.main.async {
          result(FlutterError(code: "DEALLOCATED", message: nil, details: nil))
        }
        return
      }
      switch call.method {
      case "saveImageToGallery":
        self.handleSaveImageToGallery(arguments: call.arguments, result: result)
      case "copyImageToClipboard":
        self.handleCopyImageToClipboard(arguments: call.arguments, result: result)
      default:
        DispatchQueue.main.async {
          result(FlutterMethodNotImplemented)
        }
      }
    }
  }

  private func handleSaveImageToGallery(arguments: Any?, result: @escaping FlutterResult) {
    guard let payload = validatePngArgs(arguments: arguments, result: result) else {
      return
    }
    let pngData = payload.pngData
    let safeName = payload.fileName

    PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
      switch status {
      case .authorized, .limited:
        PHPhotoLibrary.shared().performChanges({
          let options = PHAssetResourceCreationOptions()
          options.originalFilename = safeName
          let request = PHAssetCreationRequest.forAsset()
          request.addResource(with: .photo, data: pngData, options: options)
        }) { success, error in
          DispatchQueue.main.async {
            if let error {
              result(
                FlutterError(
                  code: "GALLERY_SAVE_ERROR",
                  message: error.localizedDescription,
                  details: nil
                )
              )
            } else if success {
              result("saved")
            } else {
              result(
                FlutterError(
                  code: "GALLERY_SAVE_ERROR",
                  message: "Unable to save sticker image to Photos.",
                  details: nil
                )
              )
            }
          }
        }
      case .denied, .restricted, .notDetermined:
        DispatchQueue.main.async {
          result("permission_denied")
        }
      @unknown default:
        DispatchQueue.main.async {
          result("permission_denied")
        }
      }
    }
  }

  private func handleCopyImageToClipboard(arguments: Any?, result: @escaping FlutterResult) {
    guard let payload = validatePngArgs(arguments: arguments, result: result) else {
      return
    }
    let pngData = payload.pngData
    DispatchQueue.main.async {
      UIPasteboard.general.setData(pngData, forPasteboardType: UTType.png.identifier)
      result(true)
    }
  }

  private func validatePngArgs(
    arguments: Any?,
    result: @escaping FlutterResult
  ) -> (fileName: String, pngData: Data)? {
    guard
      let args = arguments as? [String: Any],
      let typedData = args["pngBytes"] as? FlutterStandardTypedData
    else {
      DispatchQueue.main.async {
        result(
          FlutterError(
            code: "INVALID_ARGS",
            message: "pngBytes must be a non-empty byte array.",
            details: nil
          )
        )
      }
      return nil
    }
    let pngData = typedData.data
    guard !pngData.isEmpty else {
      DispatchQueue.main.async {
        result(
          FlutterError(
            code: "INVALID_ARGS",
            message: "pngBytes must be a non-empty byte array.",
            details: nil
          )
        )
      }
      return nil
    }
    guard pngData.count <= maxPngBytes else {
      DispatchQueue.main.async {
        result(
          FlutterError(
            code: "IMAGE_TOO_LARGE",
            message: "Sticker PNG exceeds the 25 MB size limit.",
            details: nil
          )
        )
      }
      return nil
    }
    let safeName = sanitizeFileName(args["fileName"] as? String)
    return (fileName: safeName, pngData: pngData)
  }

  private func sanitizeFileName(_ rawName: String?) -> String {
    let lastSegment = (rawName ?? "")
      .components(separatedBy: CharacterSet(charactersIn: "/\\"))
      .last ?? ""
    var cleaned = String(
      lastSegment.unicodeScalars.filter { scalar in
        scalar.value >= 0x20 && scalar.value != 0x7F
      }
    )
    while cleaned.contains("..") {
      cleaned = cleaned.replacingOccurrences(of: "..", with: "")
    }
    let allowed = CharacterSet(
      charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789._ -"
    )
    cleaned = cleaned.unicodeScalars.map { scalar in
      allowed.contains(scalar) ? String(scalar) : "_"
    }.joined()
    cleaned = cleaned.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
    if cleaned.isEmpty {
      return fallbackFileName
    }
    if cleaned.lowercased().hasSuffix(".png") {
      let stem = String(cleaned.dropLast(4))
        .trimmingCharacters(in: CharacterSet(charactersIn: ". "))
      return stem.isEmpty ? fallbackFileName : "\(stem).png"
    }
    return "\(cleaned).png"
  }
}
