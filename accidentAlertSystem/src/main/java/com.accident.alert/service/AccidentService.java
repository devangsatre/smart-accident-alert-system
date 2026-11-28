package com.accident.alert.service;

import com.accident.alert.dto.AccidentMapper;
import com.accident.alert.dto.AccidentReportRequest;
import com.accident.alert.dto.AccidentResponse;
import com.accident.alert.dto.DriverResponse;
import com.accident.alert.dto.DriverResponseRequest;
import com.accident.alert.entity.Accident;
import com.accident.alert.entity.Accident.AccidentSeverity;
import com.accident.alert.entity.Accident.AccidentStatus;
import com.accident.alert.entity.Driver;
import com.accident.alert.exception.AccidentAlertException;
import com.accident.alert.exception.ResourceNotFoundException;
import com.accident.alert.repository.AccidentRepository;
import com.accident.alert.repository.DriverRepository;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.LocalDateTime;
import java.util.List;
import java.util.Optional;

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

    /**
     * Flattens the entity into the DTO the API returns.
     *
     * <p>Mapping happens inside the transactional methods at the bottom of this
     * class, not in the controller, because that is the only point at which the
     * lazy {@code driver} association can still be read. Doing it after the
     * transaction had closed is exactly ANALYSIS.md F1: a 500 returned
     * <em>after</em> the accident was committed and the ambulance called.
     */
    private final AccidentMapper accidentMapper;

    @Value("${accident.confirmation.attempts:3}")
    private int maxConfirmationAttempts;

    /**
     * How long a driver has to answer before the SERVER escalates on its own.
     *
     * <p>This is ANALYSIS.md finding F2. The property already existed and was
     * already mirrored by the client, but nothing on the server read it: an
     * accident left CONFIRMING only if the phone posted TIMEOUT. If the driver
     * is unconscious, the phone was destroyed in the crash, the OS killed the
     * app or the network dropped, no alert was ever sent - precisely the
     * scenario this system exists for.
     *
     * <p>Generous on purpose. The comment on the client constant already
     * observed that 30 seconds is shorter than the ambulance dispatch it gates,
     * and an injured driver may need longer still to reach the phone. The phone
     * keeps its own countdown so the common case is fast; this is the backstop
     * for when the phone cannot speak at all.
     */
    @Value("${accident.confirmation.timeout-seconds:30}")
    private long confirmationTimeoutSeconds;

    // ================================================================
    //  1. REPORT ACCIDENT
    // ================================================================

    /**
     * Report a new accident detected by mobile/IoT sensors.
     * This is the main entry point when a crash is detected.
     */
    /**
     * Report a new accident detected by mobile/IoT sensors.
     *
     * <p><strong>Idempotent on {@code clientRequestId}.</strong> A resubmitted
     * report carrying a key that has already been seen returns the accident
     * recorded for it, with no second row and no second emergency dispatch.
     * ANALYSIS.md F1 made this necessary rather than optional: the report
     * endpoint could answer 500 <em>after</em> committing the accident and
     * <em>after</em> the ambulance had been called, so a client that retried on
     * 5xx filed a duplicate accident and dialled a second ambulance.
     */
    @Transactional
    public Accident reportAccident(AccidentReportRequest request) {
        String requestId = normaliseRequestId(request.getClientRequestId());

        if (requestId != null) {
            Optional<Accident> alreadyReported = accidentRepository.findByClientRequestId(requestId);
            if (alreadyReported.isPresent()) {
                log.info("↩️ Duplicate accident report ignored (clientRequestId={}); "
                                + "returning the accident already filed for it (ID {}).",
                        requestId, alreadyReported.get().getId());
                return alreadyReported.get();
            }
        }

        log.info("🔴 Accident reported for Driver ID: {} | Impact: {} G",
                request.getDriverId(), request.getImpactMagnitude());

        // Validate driver exists (F3: a 404, not a 500)
        Driver driver = driverRepository.findById(request.getDriverId())
                .orElseThrow(() -> new ResourceNotFoundException(
                        "Driver", "id", request.getDriverId()));

        double impact = resolveImpact(request);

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
                .clientRequestId(requestId)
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
            accident = openConfirmationWindow(
                    accident, severityService.getRapidConfirmationTimeoutSeconds());
            log.warn("🔎 HIGH severity but false positive suspected (score={}, {}). Doing 1 rapid confirmation ({}s) instead of skipping.",
                    fpResult.score(), fpResult.reasonSummary(), severityService.getRapidConfirmationTimeoutSeconds());

        } else {
            // LOW / MEDIUM → ask driver "Are you OK?" first
            accident = openConfirmationWindow(accident, confirmationTimeoutSeconds);
            log.info("🔔 Accident ID {} → Asking driver 'Are you OK?' (max {} attempts)",
                    accident.getId(), accident.getMaxConfirmationAttempts());
        }

        return accident;
    }

    /**
     * Chooses the impact number to classify.
     *
     * <p>The value the client sends wins when it is positive: the client
     * classified against the same unit and the same thresholds (ANALYSIS.md F6
     * is about that contract being stated once, in both places). The
     * recompute-from-axes path stays reachable for a client that sends 0 plus
     * raw readings - before this change it was only reachable for an exact
     * zero, which made it effectively dead code.
     */
    private double resolveImpact(AccidentReportRequest request) {
        Double provided = request.getImpactMagnitude();

        if (provided != null && provided > 0) {
            return provided;
        }

        if (request.getAccelerometerX() != null
                && request.getAccelerometerY() != null
                && request.getAccelerometerZ() != null) {
            return severityService.computeImpactMagnitude(
                    request.getAccelerometerX(),
                    request.getAccelerometerY(),
                    request.getAccelerometerZ());
        }

        return provided == null ? 0.0 : provided;
    }

    /**
     * Puts {@code accident} into CONFIRMING and records when the SERVER will
     * stop waiting for an answer (ANALYSIS.md F2).
     *
     * <p>The deadline is refreshed on every entry into the window, including
     * the "ask again" path after a TIMEOUT, so the sweeper always compares
     * against the current prompt rather than the first one.
     */
    private Accident openConfirmationWindow(Accident accident, long timeoutSeconds) {
        accident.setStatus(AccidentStatus.CONFIRMING);
        accident.setConfirmationDeadline(LocalDateTime.now().plusSeconds(timeoutSeconds));
        log.debug("Confirmation window for accident {} closes at {} ({}s)",
                accident.getId(), accident.getConfirmationDeadline(), timeoutSeconds);
        return accidentRepository.save(accident);
    }

    /**
     * Trims a client idempotency key, treating blank as absent.
     *
     * <p>Blank must not become an empty string in a unique column: two
     * separate reports without a key would then collide on {@code ""} and the
     * second would be silently discarded as a duplicate of the first.
     */
    private static String normaliseRequestId(String raw) {
        if (raw == null) {
            return null;
        }
        String trimmed = raw.trim();
        return trimmed.isEmpty() ? null : trimmed;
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
                .orElseThrow(() -> new ResourceNotFoundException(
                        "Accident", "id", request.getAccidentId()));

        // Guard: only process if still in confirmation phase.
        //
        // Returning the accident unchanged rather than throwing is deliberate.
        // The phone and the server-side sweeper can legitimately race here, and
        // "your answer arrived a moment too late" must not be presented as an
        // error to a driver who has just tapped "I am OK".
        if (accident.getStatus() != AccidentStatus.CONFIRMING) {
            log.warn("Driver response ignored. Accident {} already in status: {}",
                    accident.getId(), accident.getStatus());
            return accident;
        }

        DriverResponse response = request.resolveResponse();
        if (response == null) {
            throw new AccidentAlertException(
                    "Driver response is required (set 'response' to OK/NEED_HELP/TIMEOUT, "
                            + "or the legacy 'driverIsOk')");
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
                accident.setConfirmationDeadline(null);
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
                    // 🔄 Still within attempts — keep asking, with a fresh
                    // server-side deadline so the sweeper gives this prompt its
                    // full window rather than the previous one's leftovers.
                    log.info("🔄 Timeout on attempt {}/{} — asking again. Accident ID: {}",
                            attempts, attemptsAllowed, accident.getId());
                    accident.setNotes("Timeout. Waiting for driver response. Attempt " + attempts
                            + " of " + attemptsAllowed + ".");
                    accident = openConfirmationWindow(accident, confirmationTimeoutSeconds);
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
    /**
     * The only place an emergency is dispatched, and it is one-shot.
     *
     * <p>An accident already CONFIRMED, ALERT_SENT or DRIVER_OK is returned
     * untouched. That guard is what makes a race safe: the phone can post
     * NEED_HELP at the same instant the sweeper expires the same accident, and
     * only one of them dispatches. {@link AlertService} additionally refuses to
     * contact the same recipient twice on the same channel for the same
     * accident, which covers a second call that somehow gets this far.
     */
    @Transactional
    public Accident triggerFullEmergencyAlert(Accident accident) {
        if (accident == null) {
            return null;
        }

        AccidentStatus current = accident.getStatus();
        if (current == AccidentStatus.CONFIRMED
                || current == AccidentStatus.ALERT_SENT
                || current == AccidentStatus.DRIVER_OK) {
            log.warn("↩️ Emergency alert already dispatched for accident {} (status {}); not repeating.",
                    accident.getId(), current);
            return accident;
        }

        log.warn("🚨 Triggering FULL EMERGENCY ALERT for Accident ID: {}", accident.getId());

        accident.setStatus(AccidentStatus.CONFIRMED);
        accident.setConfirmationDeadline(null);
        accident = accidentRepository.save(accident);

        // SMS + Email + WhatsApp + Ambulance Call
        alertService.sendFullEmergencyAlert(accident);

        accident.setAlertSent(true);
        accident.setAlertSentAt(LocalDateTime.now());
        accident.setStatus(AccidentStatus.ALERT_SENT);
        if (accident.getResolvedAt() == null) {
            accident.setResolvedAt(LocalDateTime.now());
        }

        return accidentRepository.save(accident);
    }

    // ================================================================
    //  4. SERVER-SIDE CONFIRMATION TIMEOUT (ANALYSIS.md F2)
    // ================================================================

    /**
     * Escalates every CONFIRMING accident whose server deadline has passed.
     *
     * <p>This is the method the system was missing. Before it, an accident sat
     * in CONFIRMING indefinitely unless the phone posted TIMEOUT - and in the
     * crash this system exists for, the phone may be destroyed, out of battery
     * or offline. Called on a schedule by {@code ConfirmationTimeoutSweeper}.
     *
     * @return how many accidents were escalated
     */
    @Transactional
    public int escalateExpiredConfirmations() {
        List<Accident> expired = accidentRepository.findByStatusAndConfirmationDeadlineBefore(
                AccidentStatus.CONFIRMING, LocalDateTime.now());

        int escalated = 0;

        for (Accident accident : expired) {
            log.warn("⏰ Confirmation deadline passed for accident {} with no driver answer. "
                            + "Escalating from the server, without waiting for the client.",
                    accident.getId());

            accident.setNotes("No driver response before the server-side deadline. "
                    + "Escalated by the confirmation timeout sweeper.");
            accidentRepository.save(accident);

            triggerFullEmergencyAlert(accident);
            escalated++;
        }

        return escalated;
    }

    // ================================================================
    //  4. QUERIES
    // ================================================================

    public Accident getAccidentById(Long id) {
        return accidentRepository.findById(id)
                .orElseThrow(() -> new ResourceNotFoundException("Accident", "id", id));
    }

    /**
     * The accident, when it exists.
     *
     * <p>For callers that must tell "no such accident" from "the read failed"
     * without catching an exception.
     */
    public Optional<Accident> findAccident(Long id) {
        return id == null ? Optional.empty() : accidentRepository.findById(id);
    }

    public List<Accident> getAccidentHistoryByDriver(Long driverId) {
        if (!driverRepository.existsById(driverId)) {
            throw new ResourceNotFoundException("Driver", "id", driverId);
        }
        return accidentRepository.findByDriverIdOrderByDetectedAtDesc(driverId);
    }

    public List<Accident> getAllAccidents() {
        return accidentRepository.findAll();
    }

    public List<Accident> getUnresolvedAccidents() {
        return accidentRepository.findUnresolvedAccidents();
    }

    /**
     * Accidents where the full emergency alert was dispatched.
     *
     * <p>Kept under its existing name so the endpoint contract does not move.
     * It reads {@code alertSent = true}, which a DRIVER_OK accident never sets -
     * only an information message went out for those, and ANALYSIS.md F10
     * recorded that the name had implied otherwise.
     */
    public List<Accident> getConfirmedAccidents() {
        return accidentRepository.findByAlertSentTrue();
    }

    // ================================================================
    //  5. DTO VIEWS (ANALYSIS.md F1 and F7)
    // ================================================================

    /**
     * The write endpoints, as the API returns them.
     *
     * <p>These wrap the entity-returning methods rather than replace them:
     * {@code triggerFullEmergencyAlert} and {@code escalateExpiredConfirmations}
     * work on entities internally, and changing their type would ripple through
     * the whole alerting path for no gain. What matters is <em>where</em> the
     * mapping happens - inside the transaction, while the session is still
     * open - and these methods are that place.
     *
     * <p><strong>Not</strong> {@code readOnly}. A report writes the accident row
     * and an alert writes delivery rows; marking the outer transaction
     * read-only puts Hibernate in manual-flush mode and the writes never reach
     * the database.
     */
    @Transactional
    public AccidentResponse reportAccidentForApi(AccidentReportRequest request) {
        return accidentMapper.toResponse(reportAccident(request));
    }

    /** The "Are you OK?" answer, as the API returns it. Writes - see above. */
    @Transactional
    public AccidentResponse processDriverResponseForApi(DriverResponseRequest request) {
        return accidentMapper.toResponse(processDriverResponse(request));
    }

    /** One accident, or a 404, as the API returns it. */
    @Transactional(readOnly = true)
    public AccidentResponse getAccidentResponseById(Long id) {
        return accidentMapper.toResponse(getAccidentById(id));
    }

    /** One driver's accident history, most recent first. */
    @Transactional(readOnly = true)
    public List<AccidentResponse> getAccidentResponsesByDriver(Long driverId) {
        return mapAll(getAccidentHistoryByDriver(driverId));
    }

    /** Every accident in the system. */
    @Transactional(readOnly = true)
    public List<AccidentResponse> getAllAccidentResponses() {
        return mapAll(getAllAccidents());
    }

    /** Accidents still inside a confirmation window. */
    @Transactional(readOnly = true)
    public List<AccidentResponse> getUnresolvedAccidentResponses() {
        return mapAll(getUnresolvedAccidents());
    }

    /**
     * One driver's accidents still inside a confirmation window.
     *
     * <p>The per-driver counterpart of {@link #getUnresolvedAccidentResponses}.
     * The endpoint uses this one: scoping in the query means other drivers' rows
     * are never read at all, so there is no in-memory filter to get wrong
     * (ANALYSIS.md F5).
     */
    @Transactional(readOnly = true)
    public List<AccidentResponse> getUnresolvedAccidentResponsesForDriver(Long driverId) {
        return mapAll(accidentRepository.findUnresolvedAccidentsByDriverId(driverId));
    }

    /**
     * One driver's accidents that dispatched a full emergency alert.
     *
     * @see #getUnresolvedAccidentResponsesForDriver for why this is scoped in
     *      the query
     */
    @Transactional(readOnly = true)
    public List<AccidentResponse> getConfirmedAccidentResponsesForDriver(Long driverId) {
        return mapAll(accidentRepository
                .findByDriverIdAndAlertSentTrueOrderByDetectedAtDesc(driverId));
    }

    /** Accidents for which the full emergency alert was dispatched. */
    @Transactional(readOnly = true)
    public List<AccidentResponse> getConfirmedAccidentResponses() {
        return mapAll(getConfirmedAccidents());
    }

    private List<AccidentResponse> mapAll(List<Accident> accidents) {
        return accidents.stream().map(accidentMapper::toResponse).toList();
    }
}
