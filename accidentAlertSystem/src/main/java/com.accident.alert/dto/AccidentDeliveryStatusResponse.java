package com.accident.alert.dto;

import com.accident.alert.entity.Accident;
import com.accident.alert.entity.AlertDelivery;
import com.accident.alert.entity.AlertDeliveryOutcome;
import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Getter;
import lombok.NoArgsConstructor;
import lombok.Setter;

import java.time.LocalDateTime;
import java.util.List;

/**
 * Everything known about what was actually delivered for one accident.
 *
 * This is the answer to the question the app could not previously ask: after a
 * crash, *who has been told, and did it work?* The accident row itself only
 * carries a single `alertSent` boolean, which cannot distinguish "every contact
 * got the SMS" from "the ambulance call was placed but Twilio refused every
 * number". The per-channel rows in {@link #deliveries} are what make that
 * distinction visible.
 *
 * <h2>Why the counts are computed here</h2>
 *
 * {@link #sentCount}, {@link #failedCount} and {@link #skippedCount} could be
 * derived by the client from {@link #deliveries}, and the client does derive
 * presentation from the list. They are included anyway because the counts are
 * the machine-readable part of the contract: a client that shows a warning when
 * `failedCount > 0` should not have to re-implement the outcome classification,
 * and two clients doing so could disagree.
 *
 * <h2>What is deliberately absent</h2>
 *
 * No contact names. The delivery row stores the address that was dialled, not
 * who owns it, because that is the only thing the delivery path actually knows -
 * see {@link AlertDelivery#getRecipient()}. Names belong to the contact list,
 * which the app already has; duplicating them here would let this endpoint show
 * a name for an address that no longer matches a contact.
 */
@Getter
@Setter
@NoArgsConstructor
@AllArgsConstructor
@Builder
public class AccidentDeliveryStatusResponse {

    /** The accident these attempts belong to. */
    private Long accidentId;

    /** The accident's current status, as {@code AccidentStatus.name()}. */
    private String accidentStatus;

    /**
     * Whether the accident row itself records the full alert as dispatched.
     *
     * Kept alongside the per-channel rows rather than instead of them, because
     * the two can legitimately disagree for a moment: `alertSent` is set after
     * `AlertService.sendFullEmergencyAlert` returns, while the last delivery row
     * may still be being written by the asynchronous email thread. A driver
     * looking at this screen deserves to see both facts.
     */
    private Boolean alertSent;

    /** When the backend recorded the alert as dispatched, if it has. */
    private LocalDateTime alertSentAt;

    /** One entry per (channel, recipient) attempt, oldest first. */
    private List<AlertDeliveryResponse> deliveries;

    /** How many attempts the provider accepted. */
    private int sentCount;

    /** How many attempts the provider refused or that threw. */
    private int failedCount;

    /** How many channels were not attempted, for the recorded reason. */
    private int skippedCount;

    /**
     * Whether something was attempted at all.
     *
     * An empty list means the accident was recorded but nothing has been
     * dispatched yet - for example a LOW-severity accident still waiting on the
     * driver. The app says exactly that rather than showing an empty table,
     * because "nothing sent yet" and "everything failed" are different.
     */
    private boolean hasAttempts;

    /**
     * Builds the response from the accident row and its recorded attempts.
     *
     * Counting is done in one pass over [deliveries] rather than three streams,
     * so the counts cannot disagree with each other if the list is ever large.
     *
     * @param accident   the accident being described, already loaded
     * @param deliveries its recorded attempts, in attempt order
     */
    public static AccidentDeliveryStatusResponse from(
            Accident accident,
            List<AlertDelivery> deliveries
    ) {
        List<AlertDelivery> rows = deliveries == null ? List.of() : deliveries;

        int sent = 0;
        int failed = 0;
        int skipped = 0;

        for (AlertDelivery row : rows) {
            AlertDeliveryOutcome outcome = row.getOutcome();
            if (outcome == null) {
                continue;
            }
            switch (outcome) {
                case SENT -> sent++;
                case FAILED -> failed++;
                case SKIPPED -> skipped++;
            }
        }

        return AccidentDeliveryStatusResponse.builder()
                .accidentId(accident == null ? null : accident.getId())
                .accidentStatus(accident == null || accident.getStatus() == null
                        ? null
                        : accident.getStatus().name())
                .alertSent(accident == null ? null : accident.getAlertSent())
                .alertSentAt(accident == null ? null : accident.getAlertSentAt())
                .deliveries(rows.stream().map(AlertDeliveryResponse::from).toList())
                .sentCount(sent)
                .failedCount(failed)
                .skippedCount(skipped)
                .hasAttempts(!rows.isEmpty())
                .build();
    }
}
