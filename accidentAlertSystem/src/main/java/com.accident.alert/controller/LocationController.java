package com.accident.alert.controller;


import com.accident.alert.dto.ApiResponse;
import com.accident.alert.dto.LocationUpdateRequest;
import com.accident.alert.entity.Location;
import com.accident.alert.security.OwnershipGuard;
import com.accident.alert.service.LocationService;
import jakarta.validation.Valid;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

import java.util.List;

/**
 * Location REST Controller
 *
 * BASE URL: /api/location
 *
 * Endpoints:
 *   POST  /api/location/update          → Update real-time GPS location
 *   GET   /api/location/latest/{id}     → Get latest location of a driver
 *   GET   /api/location/history/{id}    → Get location history of a driver
 *   GET   /api/location/maps/{id}       → Get Google Maps link for driver
 */
@Slf4j
@RestController
@RequestMapping("/api/location")
@RequiredArgsConstructor
@CrossOrigin(origins = "*")
public class LocationController {

    private final LocationService locationService;

    /**
     * Decides which driver a request is allowed to act for.
     *
     * <p>ANALYSIS.md F5: this is the most directly dangerous leak in the
     * service. A location row is where a person physically is, and the history
     * endpoint is the path they drove. Before the guard, any registered account
     * could follow any driver in real time.
     */
    private final OwnershipGuard ownershipGuard;

    /**
     * POST /api/location/update
     *
     * Mobile app sends GPS location periodically (every 5 seconds).
     * Also called immediately when accident is detected.
     *
     * Request body:
     * {
     *   "driverId": 1,
     *   "latitude": 19.8762,
     *   "longitude": 75.3433,
     *   "altitude": 563.0,
     *   "speedKmh": 45.5,
     *   "accuracyMeters": 5.0,
     *   "heading": 180.0,
     *   "address": "Jalna Road, Aurangabad, Maharashtra",
     *   "deviceId": "MOBILE-ABC123"
     * }
     */
    @PostMapping("/update")
    public ResponseEntity<ApiResponse<Location>> updateLocation(
            @Valid @RequestBody LocationUpdateRequest request) {

        // Writing a location for another driver would plant false evidence of
        // where they were. The token's id is written, not the body's: the body
        // is only used to refuse a mismatch, so a location row can never be
        // attributed to a driver other than the one who authenticated.
        Long driverId = ownershipGuard.resolveDriver(request.getDriverId());
        request.setDriverId(driverId);

        log.debug("POST /api/location/update → Driver ID: {}, [{}, {}]",
                driverId, request.getLatitude(), request.getLongitude());

        Location location = locationService.updateLocation(request);
        return ResponseEntity.ok(ApiResponse.success("Location updated", location));
    }

    /**
     * GET /api/location/latest/{driverId}
     * Get the most recent GPS location of a driver.
     * Emergency services use this to locate the driver.
     */
    @GetMapping("/latest/{driverId}")
    public ResponseEntity<ApiResponse<Location>> getLatestLocation(@PathVariable Long driverId) {
        // The path id is checked, then discarded: the read is always for the
        // authenticated driver.
        Long actingDriverId = ownershipGuard.resolveDriver(driverId);
        log.info("GET /api/location/latest/{} (acting driver {})", driverId, actingDriverId);

        Location location = locationService.getLatestLocation(actingDriverId);
        return ResponseEntity.ok(ApiResponse.success("Latest location found", location));
    }

    /**
     * GET /api/location/history/{driverId}
     * Get full location history for a driver (most recent first).
     */
    @GetMapping("/history/{driverId}")
    public ResponseEntity<ApiResponse<List<Location>>> getLocationHistory(@PathVariable Long driverId) {
        // The full route somebody drove. Only ever the caller's own.
        Long actingDriverId = ownershipGuard.resolveDriver(driverId);
        log.info("GET /api/location/history/{} (acting driver {})", driverId, actingDriverId);

        List<Location> history = locationService.getLocationHistory(actingDriverId);
        return ResponseEntity.ok(ApiResponse.success(
                "Found " + history.size() + " location record(s)", history));
    }

    /**
     * GET /api/location/maps/{driverId}
     * Get a Google Maps link for the driver's current location.
     * This link is sent in SMS alerts to emergency contacts.
     */
    @GetMapping("/maps/{driverId}")
    public ResponseEntity<ApiResponse<String>> getGoogleMapsLink(@PathVariable Long driverId) {
        Long actingDriverId = ownershipGuard.resolveDriver(driverId);
        log.info("GET /api/location/maps/{} (acting driver {})", driverId, actingDriverId);

        Location location = locationService.getLatestLocation(actingDriverId);
        String mapsLink = locationService.buildGoogleMapsLink(location.getLatitude(), location.getLongitude());
        return ResponseEntity.ok(ApiResponse.success("Google Maps link generated", mapsLink));
    }
}
