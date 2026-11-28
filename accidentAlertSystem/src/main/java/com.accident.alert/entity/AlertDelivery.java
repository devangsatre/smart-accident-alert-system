package com.accident.alert.entity;

import jakarta.persistence.*;
import lombok.*;

import java.time.LocalDateTime;

/**
 * One attempt to deliver one alert, on one channel, to one recipient.
 *
 * This table is the answer to the question the app has to be able to ask after a
 * crash: *who has actually been told, and did it work?* Before this existed the
 * backend logged "EMERGENCY SMS sent to X" and then forgot it, so neither the
 * driver nor an operator could tell whether an ambulance was ever called.
 *
 * Two deliberate design choices:
 *
 * * **No JPA association to {@link Accident}.** The row stores
 *   {@link #accidentId} as a plain column. Accident's own `driver` field is a
 *   lazy `@ManyToOne`, and ANALYSIS.md finding F1 is exactly what happens when
 *   Jackson tries to serialise one of those with the session closed: a 500 after
 *   the work has already been done. A delivery status endpoint that 500s would
 *   repeat that mistake in the one screen that exists to report the truth about
 *   an emergency.
 * * **Uniqueness is enforced by the database.** The constraint on
 *   (accident, channel, recipient) is what makes "never message the same contact
 *   twice about the same crash" a guarantee rather than a check that two
 *   concurrent threads can both pass. {@code AlertDeliveryTracker} still checks
 *   first - that is the cheap path - but the constraint is the real barrier.
 */
@Entity
@Table(
        name = "alert_deliveries",
        uniqueConstraints = @UniqueConstraint(
                name = "uk_alert_delivery_accident_channel_recipient",
                columnNames = {"accident_id", "channel", "recipient"}
        ),
        indexes = @Index(name = "idx_alert_delivery_accident", columnList = "accident_id")
)
@Getter
@Setter
@NoArgsConstructor
@AllArgsConstructor
@Builder
public class AlertDelivery {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    /** The accident this delivery belongs to. A plain id, not an association. */
    @Column(name = "accident_id", nullable = false)
    private Long accidentId;

    /** Which transport was used. */
    @Enumerated(EnumType.STRING)
    @Column(name = "channel", nullable = false, length = 32)
    private AlertChannel channel;

    /**
     * Who it went to.
     *
     * The phone number or email address as sent, or the configured ambulance
     * number for {@link AlertChannel#AMBULANCE_CALL}. Part of the uniqueness key,
     * which is what stops one contact being messaged twice. Stored in full rather
     * than hashed because an operator reading this table during an incident needs
     * to see the number that was dialled.
     */
    @Column(name = "recipient", nullable = false, length = 255)
    private String recipient;

    /** What happened. */
    @Enumerated(EnumType.STRING)
    @Column(name = "outcome", nullable = false, length = 16)
    private AlertDeliveryOutcome outcome;

    /**
     * The provider's reason when it failed, or why nothing was attempted.
     *
     * Null for a plain success. Truncated to fit the column rather than rejected,
     * because losing a status row because its error message was long would hide
     * the failure it was recording.
     */
    @Column(name = "detail", length = 1000)
    private String detail;

    /** When the attempt finished. */
    @Column(name = "attempted_at", nullable = false)
    @Builder.Default
    private LocalDateTime attemptedAt = LocalDateTime.now();
}
