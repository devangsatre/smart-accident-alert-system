package com.accident.alert.dto;

import jakarta.validation.constraints.DecimalMin;
import jakarta.validation.constraints.NotNull;
import lombok.AllArgsConstructor;
import lombok.Getter;
import lombok.NoArgsConstructor;
import lombok.Setter;

/**
 * Accident Report Request DTO
 * Used for: POST /api/accident/report
 *
 * Sent by the mobile app when sensors detect a crash.
 * Includes raw sensor readings + GPS + computed impact magnitude.
 */
@Getter
@Setter
@NoArgsConstructor
@AllArgsConstructor
public class AccidentReportRequest {

    @NotNull(message = "Driver ID is required")
    private Long driverId;

    // Raw accelerometer readings (m/s²) from mobile / MPU6050
    private Double accelerometerX;
    private Double accelerometerY;
    private Double accelerometerZ;

    // Raw gyroscope readings (rad/s)
    private Double gyroscopeX;
    private Double gyroscopeY;
    private Double gyroscopeZ;

    // Impact force magnitude pre-calculated on mobile: sqrt(ax²+ay²+az²)
    @NotNull(message = "Impact magnitude is required")
    @DecimalMin(value = "0.0", message = "Impact magnitude must be positive")
    private Double impactMagnitude;

    // GPS coordinates at exact moment of accident
    @NotNull(message = "Latitude is required")
    private Double latitude;

    @NotNull(message = "Longitude is required")
    private Double longitude;

    private String locationAddress;

    // ---- False-positive detection signals (optional, sent by mobile app) ----

    // True if the app detected a near-zero-G free-fall phase just before impact
    // (classic signature of a dropped/thrown phone, not a vehicle crash)
    private Boolean freeFallDetected;

    // GPS speed (km/h) just before the impact spike
    private Double preImpactSpeedKmh;

    // GPS speed (km/h) shortly after the impact spike
    private Double postImpactSpeedKmh;
}
