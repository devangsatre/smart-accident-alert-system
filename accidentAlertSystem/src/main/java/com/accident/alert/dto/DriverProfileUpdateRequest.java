package com.accident.alert.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;
import lombok.AllArgsConstructor;
import lombok.Getter;
import lombok.NoArgsConstructor;
import lombok.Setter;

/**
 * Body of {@code PUT /api/driver/me} - the fields a driver may change about
 * their own profile.
 *
 * <h2>What is deliberately absent</h2>
 *
 * {@code id}, {@code email}, {@code password}, {@code deviceId},
 * {@code isActive} and {@code registeredAt} have no setter here, so they
 * cannot be changed through this endpoint even by a client that sends them:
 * Jackson has nowhere to put those values.
 *
 * <ul>
 *   <li><b>id</b> - comes from the verified token, never from the body
 *       (ANALYSIS.md F5).</li>
 *   <li><b>email</b> - it is the JWT subject and the login identity. Changing
 *       it would invalidate outstanding tokens and needs its own
 *       re-authentication flow, not a profile form.</li>
 *   <li><b>password</b> - a security-sensitive change that must require the
 *       current password. Exposing it here would let a stolen token take the
 *       account over permanently.</li>
 *   <li><b>deviceId</b> - the app's registration binding; letting one handset
 *       claim another's identity from a profile form would be a way around
 *       registration's uniqueness rule.</li>
 * </ul>
 *
 * <h2>Put semantics</h2>
 *
 * This is a full replacement of the editable fields, not a patch: every field
 * the client wants to keep must be sent back. The Flutter edit form pre-fills
 * all of them from the current profile, so in practice it always does. A
 * {@code null} or blank {@code vehicleNumber}/{@code bloodGroup} clears the
 * value, which is how a driver removes a detail they no longer want stored.
 */
@Getter
@Setter
@NoArgsConstructor
@AllArgsConstructor
public class DriverProfileUpdateRequest {

    /**
     * Full name. Required - a profile without one is not a profile, and the
     * alert messages address the driver by it.
     */
    @NotBlank(message = "Name is required")
    @Size(max = 120, message = "Name must be 120 characters or fewer")
    private String name;

    /**
     * 10-digit mobile number. Required, and checked against the same pattern
     * the entity and the registration form enforce, because it is unique
     * across drivers and is the SMS delivery address for emergency alerts.
     */
    @NotBlank(message = "Phone number is required")
    @Pattern(regexp = "^[0-9]{10}$", message = "Phone must be exactly 10 digits")
    private String phone;

    /** Optional vehicle registration number, or null to clear it. */
    @Size(max = 32, message = "Vehicle number must be 32 characters or fewer")
    private String vehicleNumber;

    /**
     * Optional blood group, or blank to clear it.
     *
     * <h2>Why the pattern accepts the empty string</h2>
     *
     * {@code @Pattern} treats {@code null} as valid but {@code ""} as a
     * non-match, and bean validation runs <em>before</em> the service gets a
     * chance to normalise anything. The Flutter edit form sends {@code ""} to
     * mean "clear this field" - it always includes the key, so a driver who
     * removes their blood group sends exactly that - so a pattern of
     * {@code ^(A|B|AB|O)[+-]$} alone rejected the one request that means
     * "delete this detail" with a 400. The empty branch is what makes clearing
     * a field a valid request instead of a validation failure.
     */
    @Pattern(
            regexp = "^$|^(A|B|AB|O)[+-]$",
            message = "Blood group must be one of A+, A-, B+, B-, AB+, AB-, O+, O-")
    private String bloodGroup;
}
