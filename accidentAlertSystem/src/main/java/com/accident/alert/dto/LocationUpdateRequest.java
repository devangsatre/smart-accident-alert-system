package com.accident.alert.dto;

import jakarta.validation.constraints.DecimalMax;
import jakarta.validation.constraints.DecimalMin;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import lombok.AllArgsConstructor;
import lombok.Getter;
import lombok.NoArgsConstructor;
import lombok.Setter;

/**
 * Location Update Request DTO
 * Used for: POST /api/location/update
 *
 * Mobile app sends this periodically (e.g. every 5 seconds while driving).
 * Also sent immediately when an accident is detected so the
 * latest GPS coordinates are always available for emergency alerts.
 */
@Getter
@Setter
@NoArgsConstructor
@AllArgsConstructor
public class LocationUpdateRequest {

    @NotNull(message = "Driver ID is required")
    private Long driverId;

    @NotNull(message = "Latitude is required")
    @DecimalMin(value = "-90.0", message = "Latitude must be >= -90")
    @DecimalMax(value = "90.0",  message = "Latitude must be <= 90")
    private Double latitude;

    @NotNull(message = "Longitude is required")
    @DecimalMin(value = "-180.0", message = "Longitude must be >= -180")
    @DecimalMax(value = "180.0",  message = "Longitude must be <= 180")
    private Double longitude;

    private Double altitude;          // Metres above sea level

    @DecimalMin(value = "0.0", message = "Speed cannot be negative")
    private Double speedKmh;          // Current speed from GPS

    private Double accuracyMeters;    // GPS accuracy radius

    private Double heading;           // Direction: 0–360 degrees

    private String address;           // Reverse-geocoded address from mobile

    @NotBlank(message = "Device ID is required")
    private String deviceId;
}
