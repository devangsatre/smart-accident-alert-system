package com.accident.alert.entity;

import jakarta.persistence.*;

import lombok.*;
import java.time.LocalDateTime;

@Entity
@Table(name = "accidents")
@Getter
@Setter
@NoArgsConstructor
@AllArgsConstructor
@Builder
public class Accident {
    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    // Link to the driver involved
    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "driver_id", nullable = false)
    private Driver driver;

    // Raw sensor readings at time of accident
    @Column(name = "accelerometer_x")
    private Double accelerometerX;

    @Column(name = "accelerometer_y")
    private Double accelerometerY;

    @Column(name = "accelerometer_z")
    private Double accelerometerZ;

    @Column(name = "gyroscope_x")
    private Double gyroscopeX;

    @Column(name = "gyroscope_y")
    private Double gyroscopeY;

    @Column(name = "gyroscope_z")
    private Double gyroscopeZ;

    // Impact force magnitude calculated from sensor data
    @Column(name = "impact_magnitude", nullable = false)
    private Double impactMagnitude;

    // SEVERITY: LOW, MEDIUM, HIGH
    @Enumerated(EnumType.STRING)
    @Column(nullable = false)
    private AccidentSeverity severity;

    // STATUS: DETECTED, CONFIRMING, CONFIRMED, CANCELLED, ALERT_SENT
    @Enumerated(EnumType.STRING)
    @Column(nullable = false)
    @Builder.Default
    private AccidentStatus status = AccidentStatus.DETECTED;

    // How many times the system asked the driver "Are you OK?"
    @Column(name = "confirmation_attempts")
    @Builder.Default
    private Integer confirmationAttempts = 0;

    // Driver's response to "Are you OK?"
    @Column(name = "driver_responded")
    @Builder.Default
    private Boolean driverResponded = false;

    // GPS location at time of accident
    @Column(name = "latitude")
    private Double latitude;

    @Column(name = "longitude")
    private Double longitude;

    @Column(name = "location_address")
    private String locationAddress;

    // Was emergency alert successfully sent?
    @Column(name = "alert_sent")
    @Builder.Default
    private Boolean alertSent = false;

    @Column(name = "alert_sent_at")
    private LocalDateTime alertSentAt;

    @Column(name = "detected_at")
    @Builder.Default
    private LocalDateTime detectedAt = LocalDateTime.now();

    @Column(name = "resolved_at")
    private LocalDateTime resolvedAt;

    @Column(name = "notes")
    private String notes;

    // ---- False-positive detection (phone drop/throw vs real crash) ----

    @Column(name = "free_fall_detected")
    private Boolean freeFallDetected;

    @Column(name = "pre_impact_speed_kmh")
    private Double preImpactSpeedKmh;

    @Column(name = "post_impact_speed_kmh")
    private Double postImpactSpeedKmh;

    // True if scoring logic flagged this as a likely dropped/thrown phone rather than a real crash
    @Column(name = "false_positive_suspected")
    @Builder.Default
    private Boolean falsePositiveSuspected = false;

    // Numeric suspicion score (0-110ish depending on weights). Kept alongside the
    // boolean/reason so reports/thesis can show *how* suspicious, not just yes/no.
    @Column(name = "false_positive_score")
    @Builder.Default
    private Integer falsePositiveScore = 0;

    @Column(name = "false_positive_reason")
    private String falsePositiveReason;

    // Attempts allowed for THIS accident. Normally the global default (3),
    // but reduced (e.g. 1) for a suspected-false-positive HIGH-severity case
    // so we still confirm quickly rather than skipping confirmation entirely.
    @Column(name = "max_confirmation_attempts")
    private Integer maxConfirmationAttempts;

    // ---- Server-authoritative confirmation window (ANALYSIS.md F2) ----

    /**
     * When the "Are you OK?" window closes, as decided by the SERVER.
     *
     * <p>Before this field existed the only thing that could escalate a
     * CONFIRMING accident was the phone posting TIMEOUT. If the driver is
     * unconscious, the phone was destroyed in the crash, the OS killed the app
     * or the network dropped - exactly the cases this system exists for - no
     * alert was ever sent. This deadline is what
     * {@code ConfirmationTimeoutSweeper} reads to escalate regardless of
     * whether the client ever calls back.
     *
     * <p>Null means "not in a confirmation window": either the accident never
     * entered CONFIRMING (a HIGH-severity impact that alerted immediately) or
     * it has already been resolved.
     */
    @Column(name = "confirmation_deadline")
    private LocalDateTime confirmationDeadline;

    /**
     * Client-supplied idempotency key, unique across all accidents.
     *
     * <p>A report that is retried - because a 5xx was returned after the alert
     * had already gone out (F1), or because the connection dropped - must not
     * create a second accident row and a second ambulance call. The database
     * unique constraint is the real guarantee; the service checks first so a
     * retry is answered with the original record rather than a constraint
     * violation.
     *
     * <p>Nullable for clients that do not send one, in which case every report
     * is treated as distinct.
     */
    @Column(name = "client_request_id", unique = true, length = 100)
    private String clientRequestId;

    @PrePersist
    protected void onCreate() {
        detectedAt = LocalDateTime.now();
    }

    // ---- Enums ----

    public enum AccidentSeverity {
        LOW,    // Impact < 5G  → Ask driver 3 times
        MEDIUM, // Impact 5–15G → Ask driver, shorter timeout
        HIGH    // Impact > 15G → Immediate alert, no confirmation (unless false-positive suspected)
    }

    public enum AccidentStatus {
        DETECTED,     // Accident just detected by sensors
        CONFIRMING,   // System is asking driver "Are you OK?"
        CONFIRMED,    // Confirmed as real accident (no driver response)
        DRIVER_OK,    // Driver said "I am OK" → info SMS+Email sent, NO ambulance
        CANCELLED,    // Reserved for future use (manual cancel by admin)
        ALERT_SENT    // Full emergency alert dispatched (SMS + Email + Ambulance)
    }
}
