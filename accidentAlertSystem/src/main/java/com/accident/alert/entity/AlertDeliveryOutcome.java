package com.accident.alert.entity;

/**
 * What happened when the backend tried to deliver one alert on one channel.
 *
 * Three outcomes, and each one has to be distinguishable on the app's status
 * screen, because they mean very different things to someone who may be waiting
 * for help:
 *
 * * {@link #SENT} - the provider accepted it. Not proof of delivery to the
 *   handset, but proof that the backend did its part.
 * * {@link #FAILED} - the provider refused it, or the attempt threw.
 * * {@link #SKIPPED} - nothing was attempted: the channel is disabled in
 *   configuration, the contact has no address for it, or the same message was
 *   already sent to that recipient for this accident.
 *
 * A {@link #FAILED} row is kept rather than deleted on retry, so the history of
 * what was attempted survives. {@code AlertDeliveryTracker} decides whether a
 * fresh attempt is allowed; these rows are the record of what happened.
 */
public enum AlertDeliveryOutcome {

    /** The provider accepted the message or call. */
    SENT,

    /** The provider refused it, or the attempt threw. */
    FAILED,

    /** Nothing was attempted, for the reason recorded in the detail. */
    SKIPPED;

    /** The name written to the database and read by the client. */
    public String wireName() {
        return switch (this) {
            case SENT -> "SENT";
            case FAILED -> "FAILED";
            case SKIPPED -> "SKIPPED";
        };
    }
}
