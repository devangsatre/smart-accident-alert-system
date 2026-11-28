package com.accident.alert.service;

import com.accident.alert.entity.Location;
import com.accident.alert.repository.LocationRepository;
import com.accident.alert.dto.LocationUpdateRequest;
import com.accident.alert.entity.Driver;
import com.accident.alert.repository.DriverRepository;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.List;

@Slf4j
@Service
@RequiredArgsConstructor
public class LocationService {
    private final LocationRepository locationRepository;
    private final DriverRepository driverRepository;

    // Keep only last N location records per driver to save DB space
    private static final int MAX_LOCATION_RECORDS = 100;

    /**
     * Update/store the latest GPS location for a driver.
     * Called by mobile app periodically or during accident.
     */
    @Transactional
    public Location updateLocation(LocationUpdateRequest request) {
        Driver driver = driverRepository.findById(request.getDriverId())
                .orElseThrow(() -> new RuntimeException("Driver not found: " + request.getDriverId()));

        Location location = Location.builder()
                .driver(driver)
                .latitude(request.getLatitude())
                .longitude(request.getLongitude())
                .altitude(request.getAltitude())
                .speedKmh(request.getSpeedKmh())
                .accuracyMeters(request.getAccuracyMeters())
                .heading(request.getHeading())
                .address(request.getAddress())
                .deviceId(request.getDeviceId())
                .build();

        Location saved = locationRepository.save(location);
        log.debug("Location updated for Driver {}: [{}, {}]",
                driver.getId(), request.getLatitude(), request.getLongitude());

        // Cleanup old records (keep DB lean)
        cleanupOldRecords(driver.getId());

        return saved;
    }

    /**
     * Get the latest known location for a driver.
     * Used to attach location to accident report if GPS data is missing.
     */
    public Location getLatestLocation(Long driverId) {
        if (!driverRepository.existsById(driverId)) {
            throw new RuntimeException("Driver not found: " + driverId);
        }
        return locationRepository.findTopByDriverIdOrderByRecordedAtDesc(driverId)
                .orElseThrow(() -> new RuntimeException("No location data found for Driver: " + driverId));
    }

    /**
     * Get location history for a driver (most recent first).
     */
    public List<Location> getLocationHistory(Long driverId) {
        if (!driverRepository.existsById(driverId)) {
            throw new RuntimeException("Driver not found: " + driverId);
        }
        return  locationRepository.findAllByDriverIdOrderByRecordedAtDesc(driverId);
    }

    /**
     * Build a Google Maps link from lat/lon coordinates.
     * Shared in SMS alert messages to emergency contacts.
     */
    public String buildGoogleMapsLink(Double latitude, Double longitude) {
        return String.format("https://maps.google.com/?q=%s,%s", latitude, longitude);
    }

    /**
     * Delete old location records, keep only last MAX_LOCATION_RECORDS per driver.
     */
    private void cleanupOldRecords(Long driverId) {
        List<Location> records = locationRepository.findAllByDriverIdOrderByRecordedAtDesc(driverId);
        if (records.size() > MAX_LOCATION_RECORDS) {
            List<Location> toDelete = records.subList(MAX_LOCATION_RECORDS, records.size());
            locationRepository.deleteAll(toDelete);
            log.debug("Cleaned up {} old location records for Driver {}", toDelete.size(), driverId);
        }
    }
}
