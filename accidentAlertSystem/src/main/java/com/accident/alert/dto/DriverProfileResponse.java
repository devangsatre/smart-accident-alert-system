package com.accident.alert.dto;

import com.accident.alert.entity.Driver;
import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Getter;
import lombok.NoArgsConstructor;

import java.time.LocalDateTime;

/**
 * The driver's own profile, as {@code GET /api/driver/me} and
 * {@code PUT /api/driver/me} return it.
 *
 * <h2>Why a DTO rather than the entity</h2>
 *
 * {@code Driver} carries {@code @JsonIgnore} on {@code password} and on both
 * lazy collections, so returning it directly no longer breaks - but it still
 * makes the wire shape depend on JPA annotations. A dedicated DTO states
 * exactly which fields leave the server, which is what lets this endpoint
 * promise "no security-sensitive field is ever serialised" without a reader
 * having to check every annotation on the entity. It is the same reasoning the
 * emergency-contact endpoints already follow (ANALYSIS.md F1).
 *
 * <p>The field names match what {@code lib/models/driver_profile.dart} parses,
 * so the client maps this response without a translation layer.
 */
@Getter
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class DriverProfileResponse {

    /** Backend primary key. Read-only for the client. */
    private Long id;

    /** Full name. Editable. */
    private String name;

    /** Login email, unique. Never editable through the profile endpoint. */
    private String email;

    /** 10-digit phone number, unique. Editable. */
    private String phone;

    /** Device the account registered with. Never editable. */
    private String deviceId;

    /** Optional vehicle registration number. Editable. */
    private String vehicleNumber;

    /** Optional blood group. Editable. */
    private String bloodGroup;

    /** False when the account has been deactivated. Never editable here. */
    private Boolean isActive;

    /** When the account was created. Never editable. */
    private LocalDateTime registeredAt;

    /**
     * Maps an entity to the wire shape.
     *
     * <p>Every value read here is a plain column, so no lazy association is
     * touched. The rule is still stated because {@code Driver} owns two lazy
     * collections and a future field could easily reach one: map inside the
     * service's transaction, where an accidental reach would still work.
     */
    public static DriverProfileResponse from(Driver driver) {
        return DriverProfileResponse.builder()
                .id(driver.getId())
                .name(driver.getName())
                .email(driver.getEmail())
                .phone(driver.getPhone())
                .deviceId(driver.getDeviceId())
                .vehicleNumber(driver.getVehicleNumber())
                .bloodGroup(driver.getBloodGroup())
                .isActive(driver.getIsActive())
                .registeredAt(driver.getRegisteredAt())
                .build();
    }
}
