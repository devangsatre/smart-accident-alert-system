package com.accident.alert.dto;

import com.accident.alert.entity.Accident;
import com.accident.alert.entity.Driver;
import org.springframework.stereotype.Component;

/**
 * Maps an {@link Accident} entity to the {@link AccidentResponse} the API
 * returns.
 *
 * <p><strong>Why this exists (ANALYSIS.md F1).</strong> The controllers used to
 * return the JPA entity inside {@code ApiResponse<T>}. Jackson walks every
 * getter, including the lazy {@code driver} association; with
 * {@code spring.jpa.open-in-view=false} the session has already closed by the
 * time serialisation runs, so the response failed with
 * {@code could not initialize proxy [Driver#1] - no Session}. Critically, that
 * failure happened <em>after</em> the accident row was committed and
 * <em>after</em> the emergency alert had been dispatched - so the client saw a
 * 500 for a crash the ambulance had already been called for.
 *
 * <p>Mapping here, inside the service's transaction, reads the driver's name
 * and phone while the session is still open and returns a flat object with no
 * associations left to resolve. That also closes F7: the API's shape stops
 * being the database's shape, and the raw accelerometer/gyroscope triples are
 * no longer on the wire.
 *
 * <p>Every method tolerates a null entity or a null driver. A mapping helper
 * that throws would reintroduce exactly the failure it exists to prevent.
 */
@Component
public class AccidentMapper {

    /**
     * The response for {@code accident}, or null when it is null.
     *
     * <p>Deliberately lenient: this is called from inside a transaction on rows
     * that have just been written, and an entity with no driver would be a
     * database integrity problem, not a reason to fail the caller's response.
     */
    public AccidentResponse toResponse(Accident accident) {
        if (accident == null) {
            return null;
        }

        Driver driver = accident.getDriver();

        return AccidentResponse.builder()
                .id(accident.getId())
                .driverId(driver == null ? null : driver.getId())
                .driverName(driver == null ? null : driver.getName())
                .driverPhone(driver == null ? null : driver.getPhone())
                .impactMagnitude(accident.getImpactMagnitude())
                .severity(accident.getSeverity())
                .status(accident.getStatus())
                .confirmationAttempts(accident.getConfirmationAttempts())
                .maxConfirmationAttempts(accident.getMaxConfirmationAttempts())
                .confirmationDeadline(accident.getConfirmationDeadline())
                .driverResponded(accident.getDriverResponded())
                .latitude(accident.getLatitude())
                .longitude(accident.getLongitude())
                .locationAddress(accident.getLocationAddress())
                .alertSent(accident.getAlertSent())
                .alertSentAt(accident.getAlertSentAt())
                .detectedAt(accident.getDetectedAt())
                .resolvedAt(accident.getResolvedAt())
                .notes(accident.getNotes())
                // The false-positive signals the app shows the driver why an
                // alert was or was not raised. Plain numbers, not the raw
                // sensor triples, which stay server-side.
                .freeFallDetected(accident.getFreeFallDetected())
                .preImpactSpeedKmh(accident.getPreImpactSpeedKmh())
                .postImpactSpeedKmh(accident.getPostImpactSpeedKmh())
                .falsePositiveSuspected(accident.getFalsePositiveSuspected())
                .falsePositiveScore(accident.getFalsePositiveScore())
                .falsePositiveReason(accident.getFalsePositiveReason())
                .build();
    }
}
