package com.accident.alert.service;

import com.accident.alert.dto.AccidentReportRequest;
import com.accident.alert.dto.DriverResponse;
import com.accident.alert.dto.DriverResponseRequest;
import com.accident.alert.entity.Accident;
import com.accident.alert.entity.Accident.AccidentSeverity;
import com.accident.alert.entity.Accident.AccidentStatus;
import com.accident.alert.entity.Driver;
import com.accident.alert.repository.AccidentRepository;
import com.accident.alert.repository.DriverRepository;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.LocalDateTime;
import java.util.List;

/**
 * Accident Service
 *
 * COMPLETE FLOW:
 *
 * ┌─────────────────────────────────────────────────────────────────┐
 * │  Sensor detects crash → POST /api/accident/report               │
 * │                                                                 │
 * │  Severity = HIGH?                                               │
 * │    YES, no false-positive signals → Skip confirmation           │
 * │                                    → SMS + Email + Ambulance    │
 * │    YES, but false positive suspected (free-fall / speed         │
 * │         mismatch) → 1 rapid "Are you OK?" prompt (~5s)          │
 * │    NO  → Ask driver "Are you OK?" (up to 3 times)                │
 * │                                                                 │
 * │          Driver says "I AM OK"?                                 │
 * │            YES → Send SMS + Email (info only, NO ambulance)     │
 * │            NO  → Send SMS + Email + Ambulance Call              │
 * │                                                                 │
 * │          No response after allowed attempts?                    │
 * │            → Send SMS + Email + Ambulance Call                  │
 * └─────────────────────────────────────────────────────────────────┘
 *
 * False-positive detection covers cases like the phone falling off the
 * dashboard/seat, or being thrown from the vehicle — see
 * {@link AccidentSeverityService#evaluateFalsePositive}. This is
 * SUSPICION SCORING, not a definitive fake-accident detector — driver
 * confirmation is always the final safety net; a suspicious event is
 * never silently discarded.
 */
@Slf4j
@Service
@RequiredArgsConstructor
public class AccidentService {

    private final AccidentRepository accidentRepository;
    private final DriverRepository driverRepository;
    private final AccidentSeverityService severityService;
    private final AlertService alertService;

    @Value("${accident.confirmation.attempts:3}")
    private int maxConfirmationAttempts;

    // ================================================================
    //  1. REPORT ACCIDENT
    // ================================================================

    /**
     * Report a new accident detected by mobile/IoT sensors.
     * This is the main entry point when a crash is detected.
     */
    @Transactional
    public Accident reportAccident(AccidentReportRequest request) {
        log.info("🔴 Accident reported for Driver ID: {} | Impact: {} m/s²",
                request.getDriverId(), request.getImpactMagnitude());

        // Validate driver exists
        Driver driver = driverRepository.findById(request.getDriverId())
                .orElseThrow(() -> new RuntimeException("Driver not found: " + request.getDriverId()));

        // Calculate impact (use provided value, or recompute from raw sensor data)
        double impact = request.getImpactMagnitude();
        if (impact <= 0 && request.getAccelerometerX() != null) {
            impact = severityService.computeImpactMagnitude(
                    request.getAccelerometerX(),
                    request.getAccelerometerY(),
                    request.getAccelerometerZ()
            );
        }

        // Determine severity
        AccidentSeverity severity = severityService.calculateSeverity(impact);
        log.info("   Severity calculated: {} (impact={})", severity, impact);

        // Evaluate false-positive suspicion signals (free-fall, speed context).
        // This is SUSPICION SCORING, not proof — missing signals are treated
        // neutrally, so behavior is unchanged if the mobile app doesn't send them yet.
        AccidentSeverityService.FalsePositiveResult fpResult = severityService.evaluateFalsePositive(request);
        if (fpResult.suspected()) {
            log.warn("⚠️ Possible false positive (score={}): {}", fpResult.score(), fpResult.reasonSummary());
        }

        // Build and save accident record
        Accident accident = Accident.builder()
                .driver(driver)
                .accelerometerX(request.getAccelerometerX())
                .accelerometerY(request.getAccelerometerY())
                .accelerometerZ(request.getAccelerometerZ())
                .gyroscopeX(request.getGyroscopeX())
                .gyroscopeY(request.getGyroscopeY())
                .gyroscopeZ(request.getGyroscopeZ())
                .impactMagnitude(impact)
                .severity(severity)
                .latitude(request.getLatitude())
                .longitude(request.getLongitude())
                .locationAddress(request.getLocationAddress())
                .status(AccidentStatus.DETECTED)
                .confirmationAttempts(0)
                .driverResponded(false)
                .alertSent(false)
                .freeFallDetected(request.getFreeFallDetected())
                .preImpactSpeedKmh(request.getPreImpactSpeedKmh())
                .postImpactSpeedKmh(request.getPostImpactSpeedKmh())
                .falsePositiveSuspected(fpResult.suspected())
                .falsePositiveScore(fpResult.score())
                .falsePositiveReason(fpResult.suspected() ? fpResult.reasonSummary() : null)
                .maxConfirmationAttempts(maxConfirmationAttempts)
                .build();

        accident = accidentRepository.save(accident);

        // ---- SEVERITY DECISION LOGIC ----
        if (severityService.requiresImmediateAlert(severity) && !fpResult.suspected()) {
            // HIGH severity, no false-positive signals → skip confirmation → full emergency alert
            log.warn("⚡ HIGH severity! Skipping confirmation → SMS + Email + Ambulance Call.");
            accident = triggerFullEmergencyAlert(accident);

        } else if (severityService.requiresImmediateAlert(severity)) {
            // HIGH severity, but looks like a possible phone drop/throw →
            // do NOT skip confirmation, but don't make the driver wait long either:
            // one quick, short-timeout "Are you OK?" prompt as a safety net.
            accident.setMaxConfirmationAttempts(1);
            accident.setStatus(AccidentStatus.CONFIRMING);
            accident = accidentRepository.save(accident);
            log.warn("🔎 HIGH severity but false positive suspected (score={}, {}). Doing 1 rapid confirmation ({}s) instead of skipping.",
                    fpResult.score(), fpResult.reasonSummary(), severityService.getRapidConfirmationTimeoutSeconds());

        } else {
            // LOW / MEDIUM → ask driver "Are you OK?" first
            accident.setStatus(AccidentStatus.CONFIRMING);
            accident = accidentRepository.save(accident);
            log.info("🔔 Accident ID {} → Asking driver 'Are you OK?' (max {} attempts)",
                    accident.getId(), accident.getMaxConfirmationAttempts());
        }

        return accident;
    }

    // ================================================================
    //  2. DRIVER RESPONSE — "Are you OK?"
    // ================================================================

    /**
     * Process driver's response to the "Are you OK?" prompt.
     *
     * ✅ OK:
     *      → Send SMS + Email with accident info to all contacts
     *      → DO NOT call ambulance (driver is safe)
     *      → Status = DRIVER_OK
     *
     * ❌ NEED_HELP:
     *      → Send SMS + Email + WhatsApp + call Ambulance IMMEDIATELY
     *      → Does NOT wait for remaining confirmation attempts
     *      → Status = ALERT_SENT
     *
     * ⏰ TIMEOUT:
     *      → Counts as one used attempt
     *      → Attempts remain → keep waiting (status stays CONFIRMING)
     *      → Attempts exhausted → Send SMS + Email + WhatsApp + Ambulance
     *      → Status = ALERT_SENT
     *
     * NOTE: attempts allowed is PER-ACCIDENT (accident.getMaxConfirmationAttempts()),
     * not the global default — a suspicious HIGH-severity accident gets only 1 rapid
     * attempt, while a normal LOW/MEDIUM accident gets the usual 3.
     */
    @Transactional
    public Accident processDriverResponse(DriverResponseRequest request) {
        Accident accident = accidentRepository.findById(request.getAccidentId())
                .orElseThrow(() -> new RuntimeException("Accident not found: " + request.getAccidentId()));

        // Guard: only process if still in confirmation phase
        if (accident.getStatus() != AccidentStatus.CONFIRMING) {
            log.warn("Driver response ignored. Accident {} already in status: {}",
                    accident.getId(), accident.getStatus());
            return accident;
        }

        DriverResponse response = request.resolveResponse();
        if (response == null) {
            throw new IllegalArgumentException(
                    "Driver response is required (set 'response' to OK/NEED_HELP/TIMEOUT, or legacy 'driverIsOk')");
        }

        // Per-accident limit: normally the global default (3), but reduced to 1
        // for a rapid confirmation on a suspected-false-positive HIGH-severity case.
        int attemptsAllowed = accident.getMaxConfirmationAttempts() != null
                ? accident.getMaxConfirmationAttempts()
                : maxConfirmationAttempts;

        int attempts = accident.getConfirmationAttempts() + 1;
        accident.setConfirmationAttempts(attempts);

        switch (response) {

            case OK -> {
                // ✅ DRIVER IS OK → Info alert only, NO ambulance call
                log.info("✅ Driver confirmed OK on attempt {}/{} for Accident ID: {}",
                        attempts, attemptsAllowed, accident.getId());

                accident.setDriverResponded(true);
                accident.setStatus(AccidentStatus.DRIVER_OK);
                accident.setResolvedAt(LocalDateTime.now());
                accident.setNotes("Driver confirmed OK after " + attempts + " prompt(s). Info alert sent.");
                accident = accidentRepository.save(accident);

                // Send SMS + Email with accident info ONLY — no ambulance call
                alertService.sendInfoAlertOnly(accident);
            }

            case NEED_HELP -> {
                // ❌ DRIVER EXPLICITLY NEEDS HELP → escalate immediately,
                // regardless of how many confirmation attempts remain.
                log.warn("🆘 Driver explicitly requested help on attempt {}/{} for Accident ID: {}. Escalating now!",
                        attempts, attemptsAllowed, accident.getId());

                accident.setDriverResponded(true);
                accident.setNotes("Driver explicitly requested help on attempt " + attempts + ".");
                accident = accidentRepository.save(accident);
                accident = triggerFullEmergencyAlert(accident);
            }

            case TIMEOUT -> {
                if (attempts >= attemptsAllowed) {
                    // ⏰ NO RESPONSE after allowed attempts → full emergency alert
                    log.warn("❌ No driver response after {}/{} attempts for Accident ID: {}. Triggering full alert!",
                            attempts, attemptsAllowed, accident.getId());
                    accident.setNotes("No driver response after " + attemptsAllowed + " attempts (timeout).");
                    accident = accidentRepository.save(accident);
                    accident = triggerFullEmergencyAlert(accident);
                } else {
                    // 🔄 Still within attempts — keep asking
                    log.info("🔄 Timeout on attempt {}/{} — Still waiting for driver response. Accident ID: {}",
                            attempts, attemptsAllowed, accident.getId());
                    accident.setNotes("Timeout. Waiting for driver response. Attempt " + attempts
                            + " of " + attemptsAllowed + ".");
                    accident = accidentRepository.save(accident);
                }
            }
        }

        return accident;
    }

    // ================================================================
    //  3. ALERT TRIGGERS (internal)
    // ================================================================

    /**
     * FULL EMERGENCY ALERT:
     * → SMS + Email + WhatsApp to contacts + Ambulance auto-call
     *
     * Used when:
     *   - HIGH severity detected with no false-positive suspicion
     *   - Driver doesn't respond after allowed prompts
     *   - Driver explicitly says "I need help"
     */
    @Transactional
    public Accident triggerFullEmergencyAlert(Accident accident) {
        log.warn("🚨 Triggering FULL EMERGENCY ALERT for Accident ID: {}", accident.getId());

        accident.setStatus(AccidentStatus.CONFIRMED);
        accident = accidentRepository.save(accident);

        // SMS + Email + WhatsApp + Ambulance Call
        alertService.sendFullEmergencyAlert(accident);

        accident.setAlertSent(true);
        accident.setAlertSentAt(LocalDateTime.now());
        accident.setStatus(AccidentStatus.ALERT_SENT);
        accident.setResolvedAt(LocalDateTime.now());

        return accidentRepository.save(accident);
    }

    // ================================================================
    //  4. QUERIES
    // ================================================================

    public Accident getAccidentById(Long id) {
        return accidentRepository.findById(id)
                .orElseThrow(() -> new RuntimeException("Accident not found: " + id));
    }

    public List<Accident> getAccidentHistoryByDriver(Long driverId) {
        if (!driverRepository.existsById(driverId)) {
            throw new RuntimeException("Driver not found: " + driverId);
        }
        return accidentRepository.findByDriverIdOrderByDetectedAtDesc(driverId);
    }

    public List<Accident> getAllAccidents() {
        return accidentRepository.findAll();
    }

    public List<Accident> getUnresolvedAccidents() {
        return accidentRepository.findUnresolvedAccidents();
    }

    public List<Accident> getConfirmedAccidents() {
        return accidentRepository.findByAlertSentTrue();
    }
}