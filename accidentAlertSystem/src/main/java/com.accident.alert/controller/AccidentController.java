package com.accident.alert.controller;

import com.accident.alert.dto.AccidentDeliveryStatusResponse;
import com.accident.alert.dto.AccidentReportRequest;
import com.accident.alert.dto.AccidentResponse;
import com.accident.alert.dto.ApiResponse;
import com.accident.alert.dto.DriverResponseRequest;
import com.accident.alert.security.OwnershipGuard;
import com.accident.alert.service.AccidentService;
import com.accident.alert.service.DeliveryStatusService;
import jakarta.validation.Valid;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

import java.util.List;

/**
 * Accident REST Controller
 *
 * BASE URL: /api/accident
 *
 * Endpoints:
 *   POST  /api/accident/report          → Report a new accident (from sensors)
 *   POST  /api/accident/respond         → Driver responds "Are you OK?"
 *   GET   /api/accident/{id}            → Get accident by ID
 *   GET   /api/accident/history         → Get accident history (by driver)
 *   GET   /api/accident/all             → Get all accidents
 *   GET   /api/accident/unresolved      → Get active/unresolved accidents
 *   GET   /api/accident/confirmed       → Get accidents where alert was sent
 *   GET   /api/accident/{id}/deliveries → What was actually delivered, per channel
 *
 * <h2>Every response here is an {@link AccidentResponse}, never the entity</h2>
 *
 * <p>That is the fix for ANALYSIS.md F1. When this controller returned the JPA
 * {@code Accident}, Jackson had to walk its lazy {@code driver} association
 * after the transaction had closed ({@code spring.jpa.open-in-view=false}), so
 * every endpoint below answered 500. On the two write endpoints that failure
 * arrived <em>after</em> the accident row was committed and <em>after</em> the
 * emergency alert - SMS, email, WhatsApp and the ambulance call - had already
 * gone out. A client that retried on 5xx filed a second accident and placed a
 * second ambulance call for the same crash.
 *
 * <p>The mapping happens inside the service's transaction
 * ({@code AccidentMapper}), which is the only point at which the lazy driver can
 * still be read. This controller only picks the message and the status code.
 */
@Slf4j
@RestController
@RequestMapping("/api/accident")
@RequiredArgsConstructor
@CrossOrigin(origins = "*")
public class AccidentController {

    private final AccidentService accidentService;

    /** Decides which driver a request is allowed to act for (ANALYSIS.md F5). */
    private final OwnershipGuard ownershipGuard;

    /**
     * Says what the backend actually delivered for one accident.
     *
     * Read-only and safe to call after the fact, which is the point: the report
     * response is not a reliable witness (ANALYSIS.md F1), so the app's status
     * panel asks this instead of guessing from the report it made.
     */
    private final DeliveryStatusService deliveryStatusService;

    /**
     * POST /api/accident/report
     *
     * Called by the mobile app when sensors detect a crash.
     * This is THE most critical endpoint in the system.
     *
     * Request body:
     * {
     *   "clientRequestId": "6f1c…",        // optional idempotency key
     *   "driverId": 1,
     *   "accelerometerX": 2.5,
     *   "accelerometerY": -18.3,
     *   "accelerometerZ": 9.8,
     *   "gyroscopeX": 0.3,
     *   "gyroscopeY": -1.2,
     *   "gyroscopeZ": 0.1,
     *   "impactMagnitude": 18.6,           // G-force
     *   "latitude": 19.8762,
     *   "longitude": 75.3433,
     *   "locationAddress": "Jalna Road, Aurangabad, MH"
     * }
     *
     * Response includes severity + status:
     * - LOW/MEDIUM → status: CONFIRMING (mobile app should prompt driver)
     * - HIGH       → status: ALERT_SENT (emergency alert already dispatched)
     *
     * A retry carrying a {@code clientRequestId} that has already been seen
     * returns the original accident rather than filing a second one.
     */
    @PostMapping("/report")
    public ResponseEntity<ApiResponse<AccidentResponse>> reportAccident(
            @Valid @RequestBody AccidentReportRequest request) {

        // A report files an accident *against a driver*. Without this, any
        // account could file one in another driver's name - and with it, have
        // the system call an ambulance to that driver's contacts (ANALYSIS.md F5).
        //
        // The token's id is what the report is filed against, not the body's. A
        // body naming someone else is refused outright; rewriting the request
        // means the service has no path to the untrusted value at all.
        Long driverId = ownershipGuard.resolveDriver(request.getDriverId());
        request.setDriverId(driverId);

        log.info("POST /api/accident/report → Driver ID: {}, Impact: {}",
                driverId, request.getImpactMagnitude());

        AccidentResponse accident = accidentService.reportAccidentForApi(request);

        String message = switch (accident.getStatus()) {
            case ALERT_SENT  -> "🚨 HIGH severity! Emergency alert sent immediately.";
            case CONFIRMING  -> "⚠️ Accident detected. Driver confirmation required (ask 'Are you OK?').";
            default          -> "Accident recorded.";
        };

        return ResponseEntity
                .status(HttpStatus.CREATED)
                .body(ApiResponse.success(message, accident));
    }

    /**
     * POST /api/accident/respond
     *
     * Mobile app calls this when:
     *   (a) Driver taps "I am OK"        → response: OK
     *   (b) Driver taps "I need help"    → response: NEED_HELP
     *   (c) No answer within the window  → response: TIMEOUT
     *
     * The legacy {@code driverIsOk} boolean is still accepted, but it cannot
     * distinguish "need help" from "timeout" - use {@code response}.
     *
     * Request body:
     * {
     *   "accidentId": 5,
     *   "response": "NEED_HELP"
     * }
     *
     * Note that the server has its own confirmation deadline
     * ({@code confirmationDeadline} in the response): a TIMEOUT that never
     * arrives is escalated by {@code ConfirmationTimeoutSweeper} anyway.
     */
    @PostMapping("/respond")
    public ResponseEntity<ApiResponse<AccidentResponse>> driverRespond(
            @Valid @RequestBody DriverResponseRequest request) {

        log.info("POST /api/accident/respond → Accident ID: {}, response: {}, legacy driverIsOk: {}",
                request.getAccidentId(), request.getResponse(), request.getDriverIsOk());

        // The single most dangerous one to leave open: answering for someone
        // else's accident can say "driver is OK" and suppress the ambulance,
        // or say "need help" and place one.
        ownershipGuard.requireAccident(request.getAccidentId());

        AccidentResponse accident = accidentService.processDriverResponseForApi(request);

        String message = switch (accident.getStatus()) {
            case DRIVER_OK   -> "✅ Driver confirmed OK. Info SMS + Email sent to contacts. No ambulance called.";
            case ALERT_SENT  -> "🚨 Emergency alert sent! SMS + Email + Ambulance dispatched.";
            case CONFIRMING  -> "🔄 Attempt " + accident.getConfirmationAttempts() + "/"
                    + " recorded. Asking driver again.";
            default          -> "Response processed.";
        };

        return ResponseEntity.ok(ApiResponse.success(message, accident));
    }

    /**
     * GET /api/accident/{id}
     * Get full details of a specific accident.
     */
    @GetMapping("/{id}")
    public ResponseEntity<ApiResponse<AccidentResponse>> getAccidentById(@PathVariable Long id) {
        log.info("GET /api/accident/{}", id);

        // One accident carries the driver's name, phone and GPS position.
        ownershipGuard.requireAccident(id);

        AccidentResponse accident = accidentService.getAccidentResponseById(id);
        return ResponseEntity.ok(ApiResponse.success("Accident found", accident));
    }

    /**
     * GET /api/accident/history?driverId=1
     * Get accident history for a specific driver.
     * Returns list ordered by most recent first.
     */
    @GetMapping("/history")
    public ResponseEntity<ApiResponse<List<AccidentResponse>>> getAccidentHistory(
            @RequestParam Long driverId) {

        // A driver's whole crash history, with coordinates for each. Only the
        // caller's own history is served - the query parameter is checked, then
        // deliberately ignored in favour of the authenticated id.
        Long actingDriverId = ownershipGuard.resolveDriver(driverId);

        log.info("GET /api/accident/history?driverId={} (acting driver {})",
                driverId, actingDriverId);

        List<AccidentResponse> accidents =
                accidentService.getAccidentResponsesByDriver(actingDriverId);
        return ResponseEntity.ok(ApiResponse.success(
                "Found " + accidents.size() + " accident(s) for driver " + driverId, accidents));
    }

    /**
     * GET /api/accident/all
     *
     * <p>Originally "every accident in the system (admin/monitoring)" - and with
     * no admin role in this service, that meant every registered driver could
     * read every other driver's name, phone and GPS track. Registration is open,
     * so the endpoint was a directory of everyone who had ever crashed
     * (ANALYSIS.md F5).
     *
     * <p>It now answers the caller's own accidents, which is the only set they
     * are allowed to see. The path and the response shape are unchanged, so
     * existing clients keep working; what changed is that the answer is no
     * longer a data breach.
     */
    @GetMapping("/all")
    public ResponseEntity<ApiResponse<List<AccidentResponse>>> getAllAccidents() {
        Long actingDriverId = ownershipGuard.currentDriverId();
        log.info("GET /api/accident/all → scoped to acting driver {}", actingDriverId);

        List<AccidentResponse> accidents =
                accidentService.getAccidentResponsesByDriver(actingDriverId);
        return ResponseEntity.ok(ApiResponse.success(
                "Total accidents: " + accidents.size(), accidents));
    }

    /**
     * GET /api/accident/unresolved
     *
     * <p>Originally "accidents currently being processed", across all drivers.
     * Same leak as {@link #getAllAccidents}: an in-flight accident carries the
     * driver's live GPS position, which is the most sensitive row in the system
     * (ANALYSIS.md F5). Scoped to the caller's own unresolved accidents.
     */
    @GetMapping("/unresolved")
    public ResponseEntity<ApiResponse<List<AccidentResponse>>> getUnresolvedAccidents() {
        Long actingDriverId = ownershipGuard.currentDriverId();
        log.info("GET /api/accident/unresolved → scoped to acting driver {}", actingDriverId);

        // Scoped in the query, not filtered afterwards: other drivers' rows are
        // never loaded into this process at all, so there is no filter whose
        // mistake would become a disclosure.
        List<AccidentResponse> accidents =
                accidentService.getUnresolvedAccidentResponsesForDriver(actingDriverId);

        return ResponseEntity.ok(ApiResponse.success(
                accidents.size() + " unresolved accident(s)", accidents));
    }

    /**
     * GET /api/accident/confirmed
     * Get all accidents where an emergency alert was sent.
     *
     * <p>Reads {@code alertSent = true}, which a DRIVER_OK accident never sets,
     * so "confirmed" here means a full emergency was dispatched - not merely
     * that the driver answered (ANALYSIS.md F10).
     */
    @GetMapping("/confirmed")
    public ResponseEntity<ApiResponse<List<AccidentResponse>>> getConfirmedAccidents() {
        Long actingDriverId = ownershipGuard.currentDriverId();
        log.info("GET /api/accident/confirmed → scoped to acting driver {}", actingDriverId);

        List<AccidentResponse> accidents =
                accidentService.getConfirmedAccidentResponsesForDriver(actingDriverId);

        return ResponseEntity.ok(ApiResponse.success(
                "Confirmed accidents: " + accidents.size(), accidents));
    }

    /**
     * GET /api/accident/{id}/deliveries
     *
     * What was actually delivered for one accident: one row per
     * (channel, recipient) attempt, with the outcome and the provider's reason.
     *
     * This is the endpoint the app's status panel reads after a report, because
     * the report response itself cannot be trusted to describe what happened -
     * see ANALYSIS.md F1. It answers the only question that matters once the
     * alert has gone out: *who has been told, and did it work?*
     *
     * Answers 404 in the standard envelope for an unknown accident, rather than
     * the 500 `AccidentService.getAccidentById` would produce. A client asking
     * about an accident it has just created needs to be able to tell "not found"
     * from "the status could not be read", and a 500 says neither.
     *
     * An accident with no recorded attempts yet is a 200 with an empty list -
     * the honest answer for a LOW-severity accident still waiting on the
     * driver, and deliberately not a 404.
     */
    @GetMapping("/{id}/deliveries")
    public ResponseEntity<ApiResponse<AccidentDeliveryStatusResponse>> getDeliveryStatus(
            @PathVariable Long id) {

        log.info("GET /api/accident/{}/deliveries", id);

        // Names and phone numbers of everyone who was contacted about this crash.
        ownershipGuard.requireAccident(id);

        return deliveryStatusService.statusFor(id)
                .map(status -> ResponseEntity.ok(ApiResponse.success(
                        status.getDeliveries().isEmpty()
                                ? "No delivery has been attempted for this accident yet"
                                : status.getDeliveries().size() + " delivery attempt(s) recorded",
                        status)))
                .orElseGet(() -> ResponseEntity.status(HttpStatus.NOT_FOUND)
                        .body(ApiResponse.error("Accident not found: " + id)));
    }
}
