package com.accident.alert.dto;


import com.accident.alert.entity.Accident.AccidentSeverity;
import com.accident.alert.entity.Accident.AccidentStatus;
import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Getter;
import lombok.NoArgsConstructor;
import lombok.Setter;

import java.time.LocalDateTime;

/**
 * Accident Response DTO
 * Returned after reporting or fetching accident details.
 */
@Getter
@Setter
@NoArgsConstructor
@AllArgsConstructor
@Builder
public class AccidentResponse {

    private Long id;
    private Long driverId;
    private String driverName;
    private String driverPhone;
    private Double impactMagnitude;
    private AccidentSeverity severity;
    private AccidentStatus status;
    private Integer confirmationAttempts;
    private Boolean driverResponded;
    private Double latitude;
    private Double longitude;
    private String locationAddress;
    private Boolean alertSent;
    private LocalDateTime alertSentAt;
    private LocalDateTime detectedAt;
    private LocalDateTime resolvedAt;
    private String notes;
}