package com.accident.alert.controller;

import com.accident.alert.dto.AccidentReportRequest;
import com.accident.alert.dto.ApiResponse;
import com.accident.alert.dto.DriverResponseRequest;
import com.accident.alert.entity.Accident;
import com.accident.alert.service.AccidentService;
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
 */
@Slf4j
@RestController
@RequestMapping("/api/accident")
@RequiredArgsConstructor
@CrossOrigin(origins = "*")
public class AccidentController {

    private final AccidentService accidentService;

    /**
     * POST /api/accident/report
     *
     * Called by the mobile app when sensors detect a crash.
     * This is THE most critical endpoint in the system.
     *
     * Request body:
     * {
     *   "driverId": 1,
     *   "accelerometerX": 2.5,
     *   "accelerometerY": -18.3,
     *   "accelerometerZ": 9.8,
     *   "gyroscopeX": 0.3,
     *   "gyroscopeY": -1.2,
     *   "gyroscopeZ": 0.1,
     *   "impactMagnitude": 18.6,
     *   "latitude": 19.8762,
     *   "longitude": 75.3433,
     *   "locationAddress": "Jalna Road, Aurangabad, MH"
     * }
     *
     * Response includes severity + status:
     * - LOW/MEDIUM → status: CONFIRMING (mobile app should prompt driver)
     * - HIGH       → status: ALERT_SENT (emergency alert already dispatched)
     */
    @PostMapping("/report")
    public ResponseEntity<ApiResponse<Accident>> reportAccident(
            @Valid @RequestBody AccidentReportRequest request) {

        log.info("POST /api/accident/report → Driver ID: {}, Impact: {}",
                request.getDriverId(), request.getImpactMagnitude());

        Accident accident = accidentService.reportAccident(request);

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
     *   (a) Driver taps "I am OK" → driverIsOk: true
     *   (b) Driver taps "I need help" → driverIsOk: false
     *   (c) Confirmation timeout expired (no response) → driverIsOk: false
     *
     * After 3 failed attempts → system auto-sends emergency alert.
     *
     * Request body:
     * {
     *   "accidentId": 5,
     *   "driverIsOk": false
     * }
     */
    @PostMapping("/respond")
    public ResponseEntity<ApiResponse<Accident>> driverRespond(
            @Valid @RequestBody DriverResponseRequest request) {

        log.info("POST /api/accident/respond → Accident ID: {}, Driver OK: {}",
                request.getAccidentId(), request.getDriverIsOk());

        Accident accident = accidentService.processDriverResponse(request);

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
    public ResponseEntity<ApiResponse<Accident>> getAccidentById(@PathVariable Long id) {
        log.info("GET /api/accident/{}", id);
        Accident accident = accidentService.getAccidentById(id);
        return ResponseEntity.ok(ApiResponse.success("Accident found", accident));
    }

    /**
     * GET /api/accident/history?driverId=1
     * Get accident history for a specific driver.
     * Returns list ordered by most recent first.
     */
    @GetMapping("/history")
    public ResponseEntity<ApiResponse<List<Accident>>> getAccidentHistory(
            @RequestParam Long driverId) {

        log.info("GET /api/accident/history?driverId={}", driverId);
        List<Accident> accidents = accidentService.getAccidentHistoryByDriver(driverId);
        return ResponseEntity.ok(ApiResponse.success(
                "Found " + accidents.size() + " accident(s) for driver " + driverId, accidents));
    }

    /**
     * GET /api/accident/all
     * Get all accidents in the system (admin/monitoring).
     */
    @GetMapping("/all")
    public ResponseEntity<ApiResponse<List<Accident>>> getAllAccidents() {
        log.info("GET /api/accident/all");
        List<Accident> accidents = accidentService.getAllAccidents();
        return ResponseEntity.ok(ApiResponse.success("Total accidents: " + accidents.size(), accidents));
    }

    /**
     * GET /api/accident/unresolved
     * Get accidents currently being processed (DETECTED or CONFIRMING).
     * Useful for a monitoring dashboard.
     */
    @GetMapping("/unresolved")
    public ResponseEntity<ApiResponse<List<Accident>>> getUnresolvedAccidents() {
        log.info("GET /api/accident/unresolved");
        List<Accident> accidents = accidentService.getUnresolvedAccidents();
        return ResponseEntity.ok(ApiResponse.success(accidents.size() + " unresolved accident(s)", accidents));
    }

    /**
     * GET /api/accident/confirmed
     * Get all accidents where an emergency alert was sent.
     */
    @GetMapping("/confirmed")
    public ResponseEntity<ApiResponse<List<Accident>>> getConfirmedAccidents() {
        log.info("GET /api/accident/confirmed");
        List<Accident> accidents = accidentService.getConfirmedAccidents();
        return ResponseEntity.ok(ApiResponse.success("Confirmed accidents: " + accidents.size(), accidents));
    }
}
