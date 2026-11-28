package com.accident.alert.service;

import com.accident.alert.entity.AlertDeliveryOutcome;

/**
 * What one provider call did, as the dispatcher sees it.
 *
 * This is the value object that travels between the three layers of an alert
 * attempt and keeps them honest:
 *
 * <pre>
 *   AlertService  ──asks──▶  TwilioService / EmailAlertService
 *                      ◀──returns── DeliveryOutcome
 *                      ──records──▶ AlertDeliveryTracker
 * </pre>
 *
 * It exists because the provider services used to answer nothing. They logged
 * their own success or failure and returned {@code void}, so nobody above them
 * could tell a sent SMS from a refused one, and the app could not show a driver
 * who had actually been told. A return value is the smallest change that makes
 * the outcome knowable.
 *
 * Deliberately separate from the {@link com.accident.alert.entity.AlertDelivery}
 * entity: the entity is a stored row with an accident id, a channel and a
 * recipient, and most of that identity belongs to the caller, not to the
 * provider. A provider only knows whether its own call worked, and why not -
 * which is exactly {@code (outcome, detail)}.
 *
 * The detail is written for a human reading the status screen: an operator
 * during an incident needs "Twilio refused it: unverified number", not a stack
 * trace.
 *
 * @param outcome what happened
 * @param detail  why, in the provider's own words; null for a plain success
 */
public record DeliveryOutcome(AlertDeliveryOutcome outcome, String detail) {

    /** The provider accepted the message or call. */
    public static DeliveryOutcome sent() {
        return new DeliveryOutcome(AlertDeliveryOutcome.SENT, null);
    }

    /**
     * The provider accepted it, and said something worth keeping.
     *
     * Used for the provider's own reference - a Twilio SID or message status -
     * so a delivery row can be matched back to the provider's log when someone
     * is investigating why a contact says they were never told.
     */
    public static DeliveryOutcome sent(String providerReference) {
        return new DeliveryOutcome(AlertDeliveryOutcome.SENT, providerReference);
    }

    /** The provider refused it, or the attempt threw. Always carries a reason. */
    public static DeliveryOutcome failed(String reason) {
        String text = (reason == null || reason.isBlank())
                ? "The provider refused the message and gave no reason."
                : reason.trim();
        return new DeliveryOutcome(AlertDeliveryOutcome.FAILED, text);
    }

    /**
     * Nothing was attempted, for the reason given.
     *
     * Configuration disabled the channel, or the recipient has no address for
     * it. Distinct from {@link #failed} on purpose: a skipped channel is not an
     * outage, and showing it to a driver as a failure would be a lie that sends
     * them looking for a problem that does not exist.
     */
    public static DeliveryOutcome skipped(String reason) {
        String text = (reason == null || reason.isBlank())
                ? "Nothing was attempted on this channel."
                : reason.trim();
        return new DeliveryOutcome(AlertDeliveryOutcome.SKIPPED, text);
    }

    /** Whether the provider accepted this attempt. */
    public boolean wasSent() {
        return outcome == AlertDeliveryOutcome.SENT;
    }

    /** Whether the provider refused this attempt. */
    public boolean didFail() {
        return outcome == AlertDeliveryOutcome.FAILED;
    }

    /** Whether nothing was attempted. */
    public boolean wasSkipped() {
        return outcome == AlertDeliveryOutcome.SKIPPED;
    }
}
