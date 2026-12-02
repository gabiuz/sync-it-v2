import CoreLocation
import Flutter
import HealthKit
import UIKit

final class IncomingFilesCoordinator: NSObject, FlutterStreamHandler {
  static let shared = IncomingFilesCoordinator()

  private let methodChannelName = "com.gabiuz.gpx_lab/incoming_files"
  private let eventChannelName = "com.gabiuz.gpx_lab/incoming_files_events"
  private let supportedExtensions: Set<String> = ["gpx", "tcx", "fit", "kml"]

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
      if call.method == "getInitialIncomingSources" {
        let payload = self?.initialBatch
        self?.initialBatch = nil
        result(payload)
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
    guard let batch = extractBatch(from: urls) else { return }
    if let sink = eventSink {
      sink(batch)
    } else {
      initialBatch = batch
    }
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
    var files: [[String: Any]] = []
    var errors: [String] = []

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

      do {
        let data = try Data(contentsOf: url)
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
}

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    if let url = launchOptions?[.url] as? URL {
      IncomingFilesCoordinator.shared.handleIncomingUrls([url])
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  override func application(
    _ app: UIApplication,
    open url: URL,
    options: [UIApplication.OpenURLOptionsKey: Any] = [:]
  ) -> Bool {
    IncomingFilesCoordinator.shared.handleIncomingUrls([url])
    return true
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    IncomingFilesCoordinator.shared.register(with: engineBridge.applicationRegistrar.messenger())
    HealthKitBridge.shared.register(with: engineBridge.applicationRegistrar.messenger())
  }
}

final class HealthKitBridge {
  static let shared = HealthKitBridge()

  private let channelName = "com.gabiuz.gpx_lab/health"
  private let healthStore = HKHealthStore()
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
        self.handleListRecentWorkouts(lookbackDays: max(1, min(365, lookbackDays)), result: result)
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
    healthStore.requestAuthorization(toShare: [], read: types) { success, _ in
      DispatchQueue.main.async {
        result(success ? "granted" : "denied")
      }
    }
  }

  private func handleListRecentWorkouts(lookbackDays: Int, result: @escaping FlutterResult) {
    guard HKHealthStore.isHealthDataAvailable() else {
      result([])
      return
    }

    let endDate = Date()
    let startDate = Calendar.current.date(byAdding: .day, value: -lookbackDays, to: endDate) ?? endDate
    let predicate = HKQuery.predicateForSamples(withStart: startDate, end: endDate, options: [])
    let sort = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)

    let query = HKSampleQuery(
      sampleType: HKObjectType.workoutType(),
      predicate: predicate,
      limit: 50,
      sortDescriptors: [sort]
    ) { _, samples, error in
      if let error {
        DispatchQueue.main.async {
          result(FlutterError(code: "HEALTH_READ_ERROR", message: error.localizedDescription, details: nil))
        }
        return
      }

      let workouts = (samples as? [HKWorkout]) ?? []
      let listGroup = DispatchGroup()
      let listLock = NSLock()
      var serialized = Array<[String: Any]?>(repeating: nil, count: workouts.count)

      for (index, workout) in workouts.enumerated() {
        listGroup.enter()
        self.detectAvailableChannels(for: workout) { channels in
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
          listLock.lock()
          serialized[index] = map
          listLock.unlock()
          listGroup.leave()
        }
      }

      listGroup.notify(queue: .main) {
        result(serialized.compactMap { $0 })
      }
    }

    healthStore.execute(query)
  }

  private func detectAvailableChannels(
    for workout: HKWorkout,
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
    ) { _, samples, _ in
      if let samples, !samples.isEmpty {
        lock.lock()
        channels.append("gps")
        lock.unlock()
      }
      group.leave()
    }
    healthStore.execute(routeQuery)

    // Check Heart Rate presence.
    if let hrType = HKObjectType.quantityType(forIdentifier: .heartRate) {
      group.enter()
      let hrQuery = HKSampleQuery(
        sampleType: hrType,
        predicate: timePredicate,
        limit: 1,
        sortDescriptors: nil
      ) { _, samples, _ in
        if let samples, !samples.isEmpty {
          lock.lock()
          channels.append("heartRate")
          lock.unlock()
        }
        group.leave()
      }
      healthStore.execute(hrQuery)
    }

    // Check Step/Cadence presence.
    if let stepType = HKObjectType.quantityType(forIdentifier: .stepCount) {
      group.enter()
      let stepQuery = HKSampleQuery(
        sampleType: stepType,
        predicate: timePredicate,
        limit: 1,
        sortDescriptors: nil
      ) { _, samples, _ in
        if let samples, !samples.isEmpty {
          lock.lock()
          channels.append("cadence")
          lock.unlock()
        }
        group.leave()
      }
      healthStore.execute(stepQuery)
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

    let startDate = Date(timeIntervalSince1970: Double(startMs) / 1000.0)
    let endDate = Date(timeIntervalSince1970: Double(endMs) / 1000.0)
    let timePredicate = HKQuery.predicateForSamples(withStart: startDate, end: endDate, options: [])

    let group = DispatchGroup()
    let lock = NSLock()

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
      ) { [weak self] _, samples, _ in
        guard let self, let workout = samples?.first as? HKWorkout else {
          group.leave()
          return
        }
        let routePredicate = HKQuery.predicateForObjects(from: workout)
        let routeQuery = HKSampleQuery(
          sampleType: HKSeriesType.workoutRoute(),
          predicate: routePredicate,
          limit: HKObjectQueryNoLimit,
          sortDescriptors: nil
        ) { [weak self] _, routeSamples, _ in
          guard let self, let routes = routeSamples as? [HKWorkoutRoute], !routes.isEmpty else {
            group.leave()
            return
          }
          let routeGroup = DispatchGroup()
          for route in routes {
            routeGroup.enter()
            let locQuery = HKWorkoutRouteQuery(route: route) { _, locations, done, _ in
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
                lock.lock()
                routePoints.append(contentsOf: mapped)
                lock.unlock()
              }
              if done {
                routeGroup.leave()
              }
            }
            self.healthStore.execute(locQuery)
          }
          routeGroup.notify(queue: .global(qos: .userInitiated)) {
            group.leave()
          }
        }
        self.healthStore.execute(routeQuery)
      }
      healthStore.execute(workoutQuery)
    }

    // 2. Heart rate samples.
    if let hrType = HKObjectType.quantityType(forIdentifier: .heartRate) {
      group.enter()
      let hrUnit = HKUnit.count().unitDivided(by: .minute())
      let query = HKSampleQuery(
        sampleType: hrType,
        predicate: timePredicate,
        limit: HKObjectQueryNoLimit,
        sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)]
      ) { _, samples, _ in
        let mapped: [[String: Any]] = ((samples as? [HKQuantitySample]) ?? []).map { s in
          [
            "timestampMs": Int(s.startDate.timeIntervalSince1970 * 1000.0),
            "bpm": Int(s.quantity.doubleValue(for: hrUnit).rounded()),
          ]
        }
        lock.lock()
        hrSamples.append(contentsOf: mapped)
        lock.unlock()
        group.leave()
      }
      healthStore.execute(query)
    }

    // 3. Step intervals (for cadence derivation).
    if let stepType = HKObjectType.quantityType(forIdentifier: .stepCount) {
      group.enter()
      let query = HKSampleQuery(
        sampleType: stepType,
        predicate: timePredicate,
        limit: HKObjectQueryNoLimit,
        sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)]
      ) { _, samples, _ in
        let mapped: [[String: Any]] = ((samples as? [HKQuantitySample]) ?? []).map { s in
          [
            "startTimeMs": Int(s.startDate.timeIntervalSince1970 * 1000.0),
            "endTimeMs": Int(s.endDate.timeIntervalSince1970 * 1000.0),
            "steps": Int(s.quantity.doubleValue(for: .count()).rounded()),
          ]
        }
        lock.lock()
        stepIntervals.append(contentsOf: mapped)
        lock.unlock()
        group.leave()
      }
      healthStore.execute(query)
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
          limit: HKObjectQueryNoLimit,
          sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)]
        ) { _, samples, _ in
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
          lock.lock()
          distanceSamples.append(contentsOf: mapped)
          totalDistance += localSum
          lock.unlock()
          group.leave()
        }
        healthStore.execute(query)
      }
    }

    // 5. Active calories burned.
    if let calType = HKObjectType.quantityType(forIdentifier: .activeEnergyBurned) {
      group.enter()
      let query = HKSampleQuery(
        sampleType: calType,
        predicate: timePredicate,
        limit: HKObjectQueryNoLimit,
        sortDescriptors: nil
      ) { _, samples, _ in
        let sum = ((samples as? [HKQuantitySample]) ?? []).reduce(0.0) { acc, s in
          acc + s.quantity.doubleValue(for: .kilocalorie())
        }
        lock.lock()
        totalCalories += sum
        lock.unlock()
        group.leave()
      }
      healthStore.execute(query)
    }

    group.notify(queue: .main) {
      var payload: [String: Any] = [
        "routePoints": routePoints,
        "heartRateSamples": hrSamples,
        "cadenceSamples": [[String: Any]](),
        "stepIntervals": stepIntervals,
        "distanceSamples": distanceSamples,
      ]
      if totalDistance > 0 {
        payload["totalDistanceMeters"] = totalDistance
      }
      if totalCalories > 0 {
        payload["totalCalories"] = Int(totalCalories.rounded())
      }
      result(payload)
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

    let startDate = Date(timeIntervalSince1970: Double(startMs) / 1000.0)
    let endDate = Date(timeIntervalSince1970: Double(endMs) / 1000.0)
    let timePredicate = HKQuery.predicateForSamples(withStart: startDate, end: endDate, options: [])

    let group = DispatchGroup()
    let lock = NSLock()

    var hrSamples: [[String: Any]] = []
    var stepIntervals: [[String: Any]] = []
    var totalCalories: Double = 0

    if let hrType = HKObjectType.quantityType(forIdentifier: .heartRate) {
      group.enter()
      let unit = HKUnit.count().unitDivided(by: .minute())
      let query = HKSampleQuery(
        sampleType: hrType,
        predicate: timePredicate,
        limit: HKObjectQueryNoLimit,
        sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)]
      ) { _, samples, _ in
        let mapped: [[String: Any]] = ((samples as? [HKQuantitySample]) ?? []).map { s in
          [
            "timestampMs": Int(s.startDate.timeIntervalSince1970 * 1000.0),
            "bpm": Int(s.quantity.doubleValue(for: unit).rounded()),
          ]
        }
        lock.lock()
        hrSamples.append(contentsOf: mapped)
        lock.unlock()
        group.leave()
      }
      healthStore.execute(query)
    }

    if let stepType = HKObjectType.quantityType(forIdentifier: .stepCount) {
      group.enter()
      let query = HKSampleQuery(
        sampleType: stepType,
        predicate: timePredicate,
        limit: HKObjectQueryNoLimit,
        sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)]
      ) { _, samples, _ in
        let mapped: [[String: Any]] = ((samples as? [HKQuantitySample]) ?? []).map { s in
          [
            "startTimeMs": Int(s.startDate.timeIntervalSince1970 * 1000.0),
            "endTimeMs": Int(s.endDate.timeIntervalSince1970 * 1000.0),
            "steps": Int(s.quantity.doubleValue(for: .count()).rounded()),
          ]
        }
        lock.lock()
        stepIntervals.append(contentsOf: mapped)
        lock.unlock()
        group.leave()
      }
      healthStore.execute(query)
    }

    if let calType = HKObjectType.quantityType(forIdentifier: .activeEnergyBurned) {
      group.enter()
      let query = HKSampleQuery(
        sampleType: calType,
        predicate: timePredicate,
        limit: HKObjectQueryNoLimit,
        sortDescriptors: nil
      ) { _, samples, _ in
        let sum = ((samples as? [HKQuantitySample]) ?? []).reduce(0.0) { acc, s in
          acc + s.quantity.doubleValue(for: .kilocalorie())
        }
        lock.lock()
        totalCalories += sum
        lock.unlock()
        group.leave()
      }
      healthStore.execute(query)
    }

    group.notify(queue: .main) {
      var payload: [String: Any] = [
        "heartRateSamples": hrSamples,
        "cadenceSamples": [[String: Any]](),
        "stepIntervals": stepIntervals,
      ]
      if totalCalories > 0 {
        payload["totalCalories"] = Int(totalCalories.rounded())
      }
      result(payload)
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
