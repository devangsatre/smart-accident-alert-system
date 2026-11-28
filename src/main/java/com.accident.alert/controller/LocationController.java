package com.accident.alert.controller;


import com.accident.alert.dto.ApiResponse;
import com.accident.alert.dto.LocationUpdateRequest;
import com.accident.alert.entity.Location;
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

        log.debug("POST /api/location/update → Driver ID: {}, [{}, {}]",
                request.getDriverId(), request.getLatitude(), request.getLongitude());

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
        log.info("GET /api/location/latest/{}", driverId);
        Location location = locationService.getLatestLocation(driverId);
        return ResponseEntity.ok(ApiResponse.success("Latest location found", location));
    }

    /**
     * GET /api/location/history/{driverId}
     * Get full location history for a driver (most recent first).
     */
    @GetMapping("/history/{driverId}")
    public ResponseEntity<ApiResponse<List<Location>>> getLocationHistory(@PathVariable Long driverId) {
        log.info("GET /api/location/history/{}", driverId);
        List<Location> history = locationService.getLocationHistory(driverId);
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
        log.info("GET /api/location/maps/{}", driverId);
        Location location = locationService.getLatestLocation(driverId);
        String mapsLink = locationService.buildGoogleMapsLink(location.getLatitude(), location.getLongitude());
        return ResponseEntity.ok(ApiResponse.success("Google Maps link generated", mapsLink));
    }
}
