package com.accident.alert.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Getter;
import lombok.NoArgsConstructor;
import lombok.Setter;

import java.time.LocalDateTime;

/**
 * Location Response DTO
 * Returned after updating or fetching driver location.
 */
@Getter
@Setter
@NoArgsConstructor
@AllArgsConstructor
@Builder
public class LocationResponse {

    private Long id;
    private Long driverId;
    private Double latitude;
    private Double longitude;
    private Double altitude;
    private Double speedKmh;
    private Double accuracyMeters;
    private String address;
    private LocalDateTime recordedAt;
}