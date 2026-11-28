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
 *
 * <p>This is what the accident endpoints return instead of the JPA entity.
 * Before it was used, the controllers serialised {@code Accident} directly,
 * and the lazy {@code driver} association could not be resolved once the
 * session had closed - the 500-after-the-ambulance-was-called defect recorded
 * as ANALYSIS.md F1. Everything here is a plain value: there are no
 * associations left for Jackson to walk.
 *
 * <p>The driver is flattened to {@link #driverId}, {@link #driverName} and
 * {@link #driverPhone} rather than nested, because those three are the only
 * parts of a driver an accident response needs, and a nested object invites a
 * client to treat it as a full driver record.
 *
 * <p>The raw accelerometer and gyroscope triples are deliberately absent
 * (ANALYSIS.md F7): they are internal sensor detail, not something any client
 * acts on, and the numbers that <em>do</em> matter - the computed magnitude,
 * severity and the false-positive signals - are all here.
 */
@Getter
@Setter
@NoArgsConstructor
@AllArgsConstructor
@Builder
public class AccidentResponse {

    private Long id;

    /** The driver the accident belongs to, flattened. */
    private Long driverId;
    private String driverName;
    private String driverPhone;

    /** The magnitude the server classified, in G-force. */
    private Double impactMagnitude;
    private AccidentSeverity severity;
    private AccidentStatus status;

    private Integer confirmationAttempts;

    /**
     * How many "Are you OK?" prompts this accident allows.
     *
     * <p>Per-accident, not global: the service reduces it to 1 for a
     * HIGH-severity impact that looks like a dropped phone, so a client must
     * read it rather than assume the configured default.
     */
    private Integer maxConfirmationAttempts;

    /**
     * When the SERVER will escalate without the client, while the accident is
     * CONFIRMING. Null once it is resolved or was never in a confirmation
     * window.
     */
    private LocalDateTime confirmationDeadline;

    private Boolean driverResponded;
    private Double latitude;
    private Double longitude;
    private String locationAddress;
    private Boolean alertSent;
    private LocalDateTime alertSentAt;
    private LocalDateTime detectedAt;
    private LocalDateTime resolvedAt;
    private String notes;

    // ---- False-positive signals (phone drop vs real crash) ----

    /** Whether free-fall was detected before the impact. */
    private Boolean freeFallDetected;

    /** Vehicle speed before impact, km/h, when the client reported it. */
    private Double preImpactSpeedKmh;

    /** Vehicle speed after impact, km/h, when the client reported it. */
    private Double postImpactSpeedKmh;

    /** Whether the server's scorer suspected a dropped/thrown phone. */
    private Boolean falsePositiveSuspected;

    /** The suspicion score, so a client can show "how suspicious". */
    private Integer falsePositiveScore;

    /** The server's reason summary, when it suspected a false positive. */
    private String falsePositiveReason;
}
