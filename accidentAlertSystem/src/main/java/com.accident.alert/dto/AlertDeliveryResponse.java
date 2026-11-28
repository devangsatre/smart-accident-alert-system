package com.accident.alert.dto;

import com.accident.alert.entity.AlertDelivery;
import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Getter;
import lombok.NoArgsConstructor;
import lombok.Setter;

import java.time.LocalDateTime;

/**
 * One recorded delivery attempt, as the app's status screen reads it.
 *
 * The point of this DTO is that the app must never be handed the JPA entity.
 * {@link AlertDelivery} has no association to load, so serialising it would in
 * fact work today - but ANALYSIS.md finding F1 is exactly the lesson that a
 * status endpoint which returns an entity is one annotation away from a 500
 * after the work has already been done. A DTO that spells out every field it
 * will ever expose cannot acquire that problem.
 *
 * [channel] and [outcome] are {@code String}, not the enums, on purpose.
 * {@code AlertChannel.wireName()} and {@code AlertDeliveryOutcome.wireName()}
 * are documented as the wire contract; going through them means renaming a Java
 * constant cannot silently change the words a shipped client parses.
 */
@Getter
@Setter
@NoArgsConstructor
@AllArgsConstructor
@Builder
public class AlertDeliveryResponse {

    /** Row id, so a duplicate attempt on the same triple is visible. */
    private Long id;

    /** Which transport was used: SMS, WHATSAPP, EMAIL, AMBULANCE_CALL, CONTACT_CALL. */
    private String channel;

    /** The phone number or email address that was addressed. */
    private String recipient;

    /** SENT, FAILED or SKIPPED. */
    private String outcome;

    /** The provider's reason when it failed, or why nothing was attempted. */
    private String detail;

    /** When the attempt finished. */
    private LocalDateTime attemptedAt;

    /**
     * Projects a stored row onto this DTO.
     *
     * Returns null for a null row so a caller can {@code map} a list without a
     * null check at every element.
     */
    public static AlertDeliveryResponse from(AlertDelivery delivery) {
        if (delivery == null) {
            return null;
        }

        return AlertDeliveryResponse.builder()
                .id(delivery.getId())
                .channel(delivery.getChannel() == null ? null : delivery.getChannel().wireName())
                .recipient(delivery.getRecipient())
                .outcome(delivery.getOutcome() == null ? null : delivery.getOutcome().wireName())
                .detail(delivery.getDetail())
                .attemptedAt(delivery.getAttemptedAt())
                .build();
    }
}
