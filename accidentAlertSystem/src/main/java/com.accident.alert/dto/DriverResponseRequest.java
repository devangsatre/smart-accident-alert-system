package com.accident.alert.dto;

import jakarta.validation.constraints.NotNull;
import lombok.AllArgsConstructor;
import lombok.Getter;
import lombok.NoArgsConstructor;
import lombok.Setter;


/**
 * Driver Response Request DTO
 * Used for: POST /api/accident/respond
 *
 * Mobile app sends this after asking driver "Are you OK?".
 *
 * PREFERRED (new): set `response` to OK / NEED_HELP / TIMEOUT.
 *   - OK        → driver tapped "I am OK"
 *   - NEED_HELP → driver tapped "I need help" → escalates immediately,
 *                 regardless of remaining confirmation attempts
 *   - TIMEOUT   → driver did not respond before the confirmation timer
 *                 expired → counts as one used attempt; escalates only
 *                 once all allowed attempts are exhausted
 *
 * LEGACY (still supported): `driverIsOk` boolean.
 *   - true  → treated as OK
 *   - false → treated as NEED_HELP (cannot distinguish an explicit
 *             "need help" tap from a timeout — this is exactly the
 *             ambiguity `response` was added to remove)
 *   Ignored whenever `response` is provided.
 *
 * At least one of `response` or `driverIsOk` must be provided.
 */
@Getter
@Setter
@NoArgsConstructor
@AllArgsConstructor
public class DriverResponseRequest {

    @NotNull(message = "Accident ID is required")
    private Long accidentId;

    // Preferred field going forward.
    private DriverResponse response;

    // Legacy field, kept for backward compatibility. Ignored if `response` is set.
    private Boolean driverIsOk;

    /**
     * Resolves the effective driver response, preferring the new `response`
     * field and falling back to the legacy `driverIsOk` boolean.
     * Returns null if neither was provided (caller should reject that).
     */
    public DriverResponse resolveResponse() {
        if (response != null) {
            return response;
        }
        if (driverIsOk != null) {
            return driverIsOk ? DriverResponse.OK : DriverResponse.NEED_HELP;
        }
        return null;
    }
}
