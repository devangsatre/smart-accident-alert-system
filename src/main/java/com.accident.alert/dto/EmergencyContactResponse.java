package com.accident.alert.dto;


import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Getter;
import lombok.NoArgsConstructor;
import lombok.Setter;

import java.time.LocalDateTime;

/**
 * Emergency Contact Response DTO
 * Returned after adding or fetching emergency contacts.
 */
@Getter
@Setter
@NoArgsConstructor
@AllArgsConstructor
@Builder
public class EmergencyContactResponse {

    private Long id;
    private Long driverId;
    private String contactName;
    private String contactPhone;
    private String contactEmail;
    private String relationship;
    private Integer priority;
    private Boolean isActive;
    private LocalDateTime addedAt;
}