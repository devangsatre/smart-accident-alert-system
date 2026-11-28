package com.accident.alert.dto;


import com.accident.alert.entity.EmergencyContact;
import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Getter;
import lombok.NoArgsConstructor;
import lombok.Setter;

import java.time.LocalDateTime;

/**
 * Emergency Contact Response DTO
 * Returned after adding or fetching emergency contacts.
 *
 * <h2>Why the controller returns this and not the entity (ANALYSIS.md F1)</h2>
 *
 * {@link EmergencyContact} holds a {@code FetchType.LAZY} {@code @ManyToOne} to
 * {@code Driver}, and {@code spring.jpa.open-in-view=false} closes the session
 * before Jackson runs. Serialising the entity therefore threw
 * {@code could not initialize proxy [Driver#1] - no Session} and answered 500.
 * The list endpoint only appeared to work while the driver had no contacts.
 *
 * {@code driverId} is read from the proxy's identifier, which does not need a
 * database round trip.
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

    /** Copies the scalar fields of {@code contact}, without touching the proxy. */
    public static EmergencyContactResponse from(EmergencyContact contact) {
        if (contact == null) {
            return null;
        }

        return EmergencyContactResponse.builder()
                .id(contact.getId())
                .driverId(contact.getDriver() == null ? null : contact.getDriver().getId())
                .contactName(contact.getContactName())
                .contactPhone(contact.getContactPhone())
                .contactEmail(contact.getContactEmail())
                .relationship(contact.getRelationship())
                .priority(contact.getPriority())
                .isActive(contact.getIsActive())
                .addedAt(contact.getAddedAt())
                .build();
    }
}
