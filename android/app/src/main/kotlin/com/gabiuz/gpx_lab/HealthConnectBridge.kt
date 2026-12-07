package com.gabiuz.gpx_lab

import android.content.pm.PackageManager
import androidx.activity.result.ActivityResultLauncher
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.PermissionController
import androidx.health.connect.client.contracts.ExerciseRouteRequestContract
import androidx.health.connect.client.permission.HealthPermission
import androidx.health.connect.client.records.ActiveCaloriesBurnedRecord
import androidx.health.connect.client.records.DistanceRecord
import androidx.health.connect.client.records.ExerciseRoute
import androidx.health.connect.client.records.ExerciseRouteResult
import androidx.health.connect.client.records.ExerciseSessionRecord
import androidx.health.connect.client.records.HeartRateRecord
import androidx.health.connect.client.records.Record
import androidx.health.connect.client.records.StepsCadenceRecord
import androidx.health.connect.client.records.StepsRecord
import androidx.health.connect.client.records.TotalCaloriesBurnedRecord
import androidx.health.connect.client.records.metadata.DataOrigin
import androidx.health.connect.client.request.AggregateRequest
import androidx.health.connect.client.request.ReadRecordsRequest
import androidx.health.connect.client.time.TimeRangeFilter
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.TimeoutCancellationException
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import kotlinx.coroutines.withTimeoutOrNull
import java.time.Instant
import java.time.temporal.ChronoUnit
import kotlin.reflect.KClass

class HealthConnectBridge(private val activity: FlutterFragmentActivity) {
    companion object {
        const val CHANNEL_NAME = "com.gabiuz.gpx_lab/health"
        private const val PROVIDER_PACKAGE = "com.google.android.apps.healthdata"
        private const val MAX_QUERY_PAGES = 50
        private const val MAX_RECORDS_PER_QUERY = 100_000
        private const val MAX_ROUTE_POINTS = 100_000
        private const val MAX_TIME_SPAN_MS = 7L * 24 * 60 * 60 * 1000 // 7 days
        private const val READ_TIMEOUT_MS = 30_000L
        private const val ROUTE_CONSENT_TIMEOUT_MS = 60_000L

        private val REQUIRED_PERMISSIONS: Set<String> = setOf(
            HealthPermission.getReadPermission(ExerciseSessionRecord::class),
            HealthPermission.getReadPermission(HeartRateRecord::class),
            HealthPermission.getReadPermission(StepsRecord::class),
            HealthPermission.getReadPermission(DistanceRecord::class),
            HealthPermission.getReadPermission(TotalCaloriesBurnedRecord::class),
            HealthPermission.getReadPermission(ActiveCaloriesBurnedRecord::class),
        )

        private val BIOMETRICS_PERMISSIONS: Set<String> = setOf(
            HealthPermission.getReadPermission(HeartRateRecord::class),
            HealthPermission.getReadPermission(StepsRecord::class),
            HealthPermission.getReadPermission(TotalCaloriesBurnedRecord::class),
            HealthPermission.getReadPermission(ActiveCaloriesBurnedRecord::class),
        )
    }

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private var permissionRequestInFlight: Boolean = false
    private var pendingPermissionResult: MethodChannel.Result? = null
    private var pendingPermissionSet: Set<String> = REQUIRED_PERMISSIONS
    private var pendingRequireAllPermissions: Boolean = true
    private var pendingRouteDeferred: CompletableDeferred<ExerciseRoute?>? = null
    private lateinit var permissionLauncher: ActivityResultLauncher<Set<String>>
    private lateinit var exerciseRouteLauncher: ActivityResultLauncher<String>

    fun registerActivityResultLauncher() {
        val contract = PermissionController.createRequestPermissionResultContract()
        permissionLauncher = activity.registerForActivityResult(contract) { granted ->
            val result = pendingPermissionResult
            val expected = pendingPermissionSet
            val requireAll = pendingRequireAllPermissions
            pendingPermissionResult = null
            permissionRequestInFlight = false
            if (result != null) {
                val satisfied = if (requireAll) {
                    granted.containsAll(expected)
                } else {
                    granted.any { it in expected }
                }
                result.success(if (satisfied) "granted" else "denied")
            }
        }
        exerciseRouteLauncher = activity.registerForActivityResult(
            ExerciseRouteRequestContract()
        ) { route ->
            val deferred = pendingRouteDeferred
            pendingRouteDeferred = null
            deferred?.complete(route)
        }
    }

    fun attach(messenger: BinaryMessenger) {
        MethodChannel(messenger, CHANNEL_NAME).setMethodCallHandler { call, result ->
            when (call.method) {
                "checkAvailability" -> handleCheckAvailability(result)
                "requestPermissions" -> handleRequestPermissions(
                    result = result,
                    permissions = REQUIRED_PERMISSIONS,
                    requireAll = true,
                )
                "requestBiometricsPermissions" -> handleRequestPermissions(
                    result = result,
                    permissions = BIOMETRICS_PERMISSIONS,
                    requireAll = false,
                )
                "listRecentWorkouts" -> handleListRecentWorkouts(call, result)
                "readWorkoutPayload" -> handleReadWorkoutPayload(call, result)
                "readBiometrics" -> handleReadBiometrics(call, result)
                else -> result.notImplemented()
            }
        }
    }

    fun dispose() {
        val pending = pendingPermissionResult
        pendingPermissionResult = null
        permissionRequestInFlight = false
        pending?.success("denied")
        pendingRouteDeferred?.complete(null)
        pendingRouteDeferred = null
        scope.cancel()
    }

    private suspend fun requestExerciseRoute(sessionId: String): ExerciseRoute? =
        withContext(Dispatchers.Main.immediate) {
            pendingRouteDeferred?.complete(null)
            val deferred = CompletableDeferred<ExerciseRoute?>()
            pendingRouteDeferred = deferred
            try {
                exerciseRouteLauncher.launch(sessionId)
                withTimeoutOrNull(ROUTE_CONSENT_TIMEOUT_MS) {
                    deferred.await()
                }
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                null
            } finally {
                if (pendingRouteDeferred === deferred) {
                    pendingRouteDeferred = null
                }
            }
        }

    private suspend fun <T : Record> readAllRecords(
        client: HealthConnectClient,
        recordType: KClass<T>,
        timeRangeFilter: TimeRangeFilter,
        dataOriginFilter: Set<DataOrigin> = emptySet(),
        maxPages: Int = MAX_QUERY_PAGES,
        maxRecords: Int = MAX_RECORDS_PER_QUERY,
        ascendingOrder: Boolean = true,
        allowSecurityException: Boolean = false,
    ): List<T> {
        val all = mutableListOf<T>()
        var pageToken: String? = null
        var pageCount = 0
        do {
            val response = try {
                client.readRecords(
                    ReadRecordsRequest(
                        recordType = recordType,
                        timeRangeFilter = timeRangeFilter,
                        dataOriginFilter = dataOriginFilter,
                        ascendingOrder = ascendingOrder,
                        pageToken = pageToken,
                    )
                )
            } catch (e: CancellationException) {
                throw e
            } catch (e: SecurityException) {
                if (allowSecurityException) {
                    return emptyList()
                }
                throw e
            }
            val remaining = maxRecords - all.size
            if (remaining <= 0) break
            if (response.records.size > remaining) {
                all.addAll(response.records.subList(0, remaining))
                break
            }
            all.addAll(response.records)
            pageToken = response.pageToken
            pageCount++
        } while (pageToken != null && pageCount < maxPages && all.size < maxRecords)
        return all
    }

    private fun handleCheckAvailability(result: MethodChannel.Result) {
        val status = HealthConnectClient.getSdkStatus(activity, PROVIDER_PACKAGE)
        when (status) {
            HealthConnectClient.SDK_AVAILABLE -> result.success("available")
            HealthConnectClient.SDK_UNAVAILABLE_PROVIDER_UPDATE_REQUIRED ->
                result.success("updateRequired")
            else -> result.success("unavailable")
        }
    }

    private fun handleRequestPermissions(
        result: MethodChannel.Result,
        permissions: Set<String>,
        requireAll: Boolean,
    ) {
        if (permissionRequestInFlight) {
            result.error(
                "PERMISSION_IN_PROGRESS",
                "A Health Connect permission request is already in progress.",
                null,
            )
            return
        }
        val status = HealthConnectClient.getSdkStatus(activity, PROVIDER_PACKAGE)
        if (status != HealthConnectClient.SDK_AVAILABLE) {
            result.success("unavailable")
            return
        }

        permissionRequestInFlight = true
        pendingPermissionResult = result
        pendingPermissionSet = permissions
        pendingRequireAllPermissions = requireAll

        val client = HealthConnectClient.getOrCreate(activity)
        scope.launch {
            try {
                val granted = withTimeout(READ_TIMEOUT_MS) {
                    withContext(Dispatchers.IO) {
                        client.permissionController.getGrantedPermissions()
                    }
                }
                val satisfied = if (requireAll) {
                    granted.containsAll(permissions)
                } else {
                    granted.any { it in permissions }
                }
                if (satisfied) {
                    val pending = pendingPermissionResult
                    pendingPermissionResult = null
                    permissionRequestInFlight = false
                    pending?.success("granted")
                    return@launch
                }
                if (pendingPermissionResult == null) {
                    permissionRequestInFlight = false
                    return@launch
                }
                permissionLauncher.launch(permissions)
            } catch (_: TimeoutCancellationException) {
                val pending = pendingPermissionResult
                pendingPermissionResult = null
                permissionRequestInFlight = false
                pending?.error(
                    "HEALTH_TIMEOUT",
                    "Checking Health Connect permissions timed out.",
                    null,
                )
            } catch (e: CancellationException) {
                val pending = pendingPermissionResult
                pendingPermissionResult = null
                permissionRequestInFlight = false
                pending?.success("denied")
                throw e
            } catch (e: Exception) {
                val pending = pendingPermissionResult
                pendingPermissionResult = null
                permissionRequestInFlight = false
                pending?.error("HEALTH_PERMISSION_ERROR", e.message, null)
            }
        }
    }

    private fun handleListRecentWorkouts(call: MethodCall, result: MethodChannel.Result) {
        val status = HealthConnectClient.getSdkStatus(activity, PROVIDER_PACKAGE)
        if (status != HealthConnectClient.SDK_AVAILABLE) {
            result.success(emptyList<Map<String, Any?>>())
            return
        }

        val lookbackDays = (call.argument<Int>("lookbackDays") ?: 30).coerceIn(1, 365)
        val limit = (call.argument<Int>("limit") ?: 50).coerceIn(1, 200)
        val end = Instant.now()
        val start = end.minus(lookbackDays.toLong(), ChronoUnit.DAYS)
        val client = HealthConnectClient.getOrCreate(activity)

        scope.launch {
            try {
                val workouts = withTimeout(READ_TIMEOUT_MS) {
                    withContext(Dispatchers.IO) {
                        val sessions = readAllRecords(
                            client = client,
                            recordType = ExerciseSessionRecord::class,
                            timeRangeFilter = TimeRangeFilter.between(start, end),
                            maxPages = 10,
                            maxRecords = limit,
                            ascendingOrder = false,
                        )

                        sessions.map { session ->
                        val window = TimeRangeFilter.between(session.startTime, session.endTime)
                        val originFilter = setOf(session.metadata.dataOrigin)
                        val aggregate = try {
                            client.aggregate(
                                AggregateRequest(
                                    metrics = setOf(
                                        DistanceRecord.DISTANCE_TOTAL,
                                        TotalCaloriesBurnedRecord.ENERGY_TOTAL,
                                        ActiveCaloriesBurnedRecord.ACTIVE_CALORIES_TOTAL,
                                        HeartRateRecord.BPM_AVG,
                                        StepsRecord.COUNT_TOTAL,
                                    ),
                                    timeRangeFilter = window,
                                    dataOriginFilter = originFilter,
                                )
                            )
                        } catch (e: CancellationException) {
                            throw e
                        } catch (_: Exception) {
                            null
                        }

                        val distanceMeters = aggregate?.get(DistanceRecord.DISTANCE_TOTAL)?.inMeters
                        val totalKcal = aggregate?.get(TotalCaloriesBurnedRecord.ENERGY_TOTAL)?.inKilocalories
                            ?: aggregate?.get(ActiveCaloriesBurnedRecord.ACTIVE_CALORIES_TOTAL)?.inKilocalories
                        val hasHr = aggregate?.get(HeartRateRecord.BPM_AVG) != null
                        val hasSteps = (aggregate?.get(StepsRecord.COUNT_TOTAL) ?: 0L) > 0L
                        val routeLocations = (session.exerciseRouteResult as? ExerciseRouteResult.Data)
                            ?.exerciseRoute?.route.orEmpty()
                        val hasRoute = routeLocations.isNotEmpty() ||
                            session.exerciseRouteResult is ExerciseRouteResult.ConsentRequired
                        val hasElevation = routeLocations.any { it.altitude != null }

                        val channels = mutableListOf<String>()
                        if (hasRoute) channels.add("gps")
                        if (hasElevation) channels.add("elevation")
                        if (distanceMeters != null && distanceMeters > 0.0) channels.add("distance")
                        if (hasHr) channels.add("heartRate")
                        if (hasSteps) channels.add("cadence")

                        mapOf<String, Any?>(
                            "id" to session.metadata.id,
                            "title" to session.title,
                            "sportType" to session.exerciseType.toString(),
                            "startTimeMs" to session.startTime.toEpochMilli(),
                            "endTimeMs" to session.endTime.toEpochMilli(),
                            "distanceMeters" to distanceMeters,
                            "calories" to totalKcal?.toInt(),
                            "sourceAppName" to resolveAppLabel(session.metadata.dataOrigin.packageName),
                            "availableChannels" to channels,
                        )
                    }
                    }
                }
                result.success(workouts)
            } catch (_: TimeoutCancellationException) {
                result.error("HEALTH_TIMEOUT", "Reading Health Connect workouts timed out.", null)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                result.error("HEALTH_READ_ERROR", e.message, null)
            }
        }
    }

    private fun handleReadWorkoutPayload(call: MethodCall, result: MethodChannel.Result) {
        val status = HealthConnectClient.getSdkStatus(activity, PROVIDER_PACKAGE)
        if (status != HealthConnectClient.SDK_AVAILABLE) {
            result.success(null)
            return
        }

        val id = call.argument<String>("id")
        val startMs = call.argument<Long>("startTimeMs")
        val endMs = call.argument<Long>("endTimeMs")
        if (id == null || startMs == null || endMs == null) {
            result.error("INVALID_ARGS", "Missing workout id or time range.", null)
            return
        }
        if (endMs < startMs || (endMs - startMs) > MAX_TIME_SPAN_MS) {
            result.error("INVALID_ARGS", "Workout time range is invalid or exceeds 7 days.", null)
            return
        }

        val start = Instant.ofEpochMilli(startMs)
        val end = Instant.ofEpochMilli(endMs)
        val window = TimeRangeFilter.between(start, end)
        val client = HealthConnectClient.getOrCreate(activity)

        scope.launch {
            try {
                val payload = withTimeout(READ_TIMEOUT_MS + ROUTE_CONSENT_TIMEOUT_MS) {
                    withContext(Dispatchers.IO) {
                        val sessions = readAllRecords(
                            client = client,
                            recordType = ExerciseSessionRecord::class,
                            timeRangeFilter = TimeRangeFilter.between(
                                start.minusSeconds(1),
                                end.plusSeconds(1),
                            ),
                            maxPages = 5,
                            maxRecords = 100,
                        )
                        val matchedSession = sessions.firstOrNull { it.metadata.id == id }
                        val originFilter = matchedSession?.metadata?.dataOrigin
                            ?.let { setOf(it) } ?: emptySet()

                        val routePoints = mutableListOf<Map<String, Any?>>()
                        val routeLocations = when (val routeResult = matchedSession?.exerciseRouteResult) {
                            is ExerciseRouteResult.Data -> routeResult.exerciseRoute.route
                            is ExerciseRouteResult.ConsentRequired ->
                                requestExerciseRoute(id)?.route.orEmpty()
                            else -> emptyList()
                        }
                        for (loc in routeLocations.take(MAX_ROUTE_POINTS)) {
                            routePoints.add(
                                mapOf(
                                    "timestampMs" to loc.time.toEpochMilli(),
                                    "latitude" to loc.latitude,
                                    "longitude" to loc.longitude,
                                    "elevationMeters" to loc.altitude?.inMeters,
                                )
                            )
                        }

                        val hrSamples = readAllRecords(client, HeartRateRecord::class, window, originFilter)
                            .asSequence()
                            .flatMap { record ->
                                record.samples.asSequence().map { sample ->
                                    mapOf<String, Any?>(
                                        "timestampMs" to sample.time.toEpochMilli(),
                                        "bpm" to sample.beatsPerMinute.toInt(),
                                    )
                                }
                            }
                            .take(MAX_RECORDS_PER_QUERY)
                            .toList()

                        val cadenceSamples = readAllRecords(
                            client,
                            StepsCadenceRecord::class,
                            window,
                            originFilter,
                            allowSecurityException = true,
                        ).asSequence()
                            .flatMap { record ->
                                record.samples.asSequence().map { sample ->
                                    mapOf<String, Any?>(
                                        "timestampMs" to sample.time.toEpochMilli(),
                                        "rpm" to sample.rate.toInt(),
                                    )
                                }
                            }
                            .take(MAX_RECORDS_PER_QUERY)
                            .toList()

                        val stepIntervals = readAllRecords(client, StepsRecord::class, window, originFilter)
                            .map { record ->
                                mapOf<String, Any?>(
                                    "startTimeMs" to record.startTime.toEpochMilli(),
                                    "endTimeMs" to record.endTime.toEpochMilli(),
                                    "steps" to record.count.toInt(),
                                )
                            }

                        val distanceRecords = readAllRecords(client, DistanceRecord::class, window, originFilter)
                        var totalDistance = 0.0
                        val distanceSamples = distanceRecords.map { record ->
                            val meters = record.distance.inMeters
                            totalDistance += meters
                            mapOf<String, Any?>(
                                "startTimeMs" to record.startTime.toEpochMilli(),
                                "endTimeMs" to record.endTime.toEpochMilli(),
                                "distanceMeters" to meters,
                            )
                        }

                        var totalCalories = readAllRecords(
                            client,
                            TotalCaloriesBurnedRecord::class,
                            window,
                            originFilter,
                        ).sumOf { it.energy.inKilocalories }
                        if (totalCalories <= 0.0) {
                            totalCalories = readAllRecords(
                                client,
                                ActiveCaloriesBurnedRecord::class,
                                window,
                                originFilter,
                            ).sumOf { it.energy.inKilocalories }
                        }

                        mapOf<String, Any?>(
                            "routePoints" to routePoints,
                            "heartRateSamples" to hrSamples,
                            "cadenceSamples" to cadenceSamples,
                            "stepIntervals" to stepIntervals,
                            "distanceSamples" to distanceSamples,
                            "totalDistanceMeters" to if (totalDistance > 0.0) totalDistance else null,
                            "totalCalories" to if (totalCalories > 0.0) totalCalories.toInt() else null,
                        )
                    }
                }
                result.success(payload)
            } catch (_: TimeoutCancellationException) {
                result.error("HEALTH_TIMEOUT", "Reading Health Connect workout timed out.", null)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                result.error("HEALTH_PAYLOAD_ERROR", e.message, null)
            }
        }
    }

    private fun handleReadBiometrics(call: MethodCall, result: MethodChannel.Result) {
        val status = HealthConnectClient.getSdkStatus(activity, PROVIDER_PACKAGE)
        if (status != HealthConnectClient.SDK_AVAILABLE) {
            result.success(null)
            return
        }

        val startMs = call.argument<Long>("startTimeMs")
        val endMs = call.argument<Long>("endTimeMs")
        if (startMs == null || endMs == null) {
            result.error("INVALID_ARGS", "Missing biometrics time range.", null)
            return
        }
        if (endMs < startMs || (endMs - startMs) > MAX_TIME_SPAN_MS) {
            result.error("INVALID_ARGS", "Biometrics time range is invalid or exceeds 7 days.", null)
            return
        }

        val start = Instant.ofEpochMilli(startMs)
        val end = Instant.ofEpochMilli(endMs)
        val window = TimeRangeFilter.between(start, end)
        val client = HealthConnectClient.getOrCreate(activity)

        scope.launch {
            try {
                val payload = withTimeout(READ_TIMEOUT_MS) {
                    withContext(Dispatchers.IO) {
                        val hrSamples = readAllRecords(
                            client,
                            HeartRateRecord::class,
                            window,
                            allowSecurityException = true,
                        ).asSequence()
                            .flatMap { record ->
                                record.samples.asSequence().map { sample ->
                                    mapOf<String, Any?>(
                                        "timestampMs" to sample.time.toEpochMilli(),
                                        "bpm" to sample.beatsPerMinute.toInt(),
                                    )
                                }
                            }
                            .take(MAX_RECORDS_PER_QUERY)
                            .toList()

                        val cadenceSamples = readAllRecords(
                            client,
                            StepsCadenceRecord::class,
                            window,
                            allowSecurityException = true,
                        ).asSequence()
                            .flatMap { record ->
                                record.samples.asSequence().map { sample ->
                                    mapOf<String, Any?>(
                                        "timestampMs" to sample.time.toEpochMilli(),
                                        "rpm" to sample.rate.toInt(),
                                    )
                                }
                            }
                            .take(MAX_RECORDS_PER_QUERY)
                            .toList()

                        val stepIntervals = readAllRecords(
                            client,
                            StepsRecord::class,
                            window,
                            allowSecurityException = true,
                        ).map { record ->
                            mapOf<String, Any?>(
                                "startTimeMs" to record.startTime.toEpochMilli(),
                                "endTimeMs" to record.endTime.toEpochMilli(),
                                "steps" to record.count.toInt(),
                            )
                        }

                        val aggregate = try {
                            client.aggregate(
                                AggregateRequest(
                                    metrics = setOf(
                                        TotalCaloriesBurnedRecord.ENERGY_TOTAL,
                                        ActiveCaloriesBurnedRecord.ACTIVE_CALORIES_TOTAL,
                                    ),
                                    timeRangeFilter = window,
                                )
                            )
                        } catch (e: CancellationException) {
                            throw e
                        } catch (_: Exception) {
                            null
                        }
                        val totalCalories = aggregate
                            ?.get(TotalCaloriesBurnedRecord.ENERGY_TOTAL)
                            ?.inKilocalories
                            ?: aggregate
                                ?.get(ActiveCaloriesBurnedRecord.ACTIVE_CALORIES_TOTAL)
                                ?.inKilocalories
                            ?: 0.0

                        mapOf<String, Any?>(
                            "heartRateSamples" to hrSamples,
                            "cadenceSamples" to cadenceSamples,
                            "stepIntervals" to stepIntervals,
                            "totalCalories" to if (totalCalories > 0.0) totalCalories.toInt() else null,
                        )
                    }
                }
                result.success(payload)
            } catch (_: TimeoutCancellationException) {
                result.error("HEALTH_TIMEOUT", "Reading Health Connect biometrics timed out.", null)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                result.error("HEALTH_BIOMETRICS_ERROR", e.message, null)
            }
        }
    }

    private fun resolveAppLabel(packageName: String): String {
        if (packageName == "com.huawei.health") return "Huawei Health"
        return try {
            val pm = activity.packageManager
            val appInfo = pm.getApplicationInfo(packageName, 0)
            pm.getApplicationLabel(appInfo).toString()
        } catch (_: PackageManager.NameNotFoundException) {
            packageName
        } catch (_: Exception) {
            packageName
        }
    }
}
