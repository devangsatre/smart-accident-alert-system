package com.accident.alert.entity;

/**
 * One transport the emergency alert can leave the backend on.
 *
 * The names are the wire contract: {@link AlertDelivery} stores the value as a
 * string ({@code @Enumerated(EnumType.STRING)}), and the Flutter client maps
 * these exact words back to its own enum. Renaming a constant therefore breaks a
 * shipped client - add a constant instead.
 *
 * The set is deliberately the *transports*, not the messages. An accident sends
 * an info SMS when the driver says they are OK and an emergency SMS otherwise,
 * but both are {@link #SMS}; what varies is recorded separately on the delivery
 * row. Splitting by tone here would double every channel and make "did every
 * contact hear about this?" a two-enum question for no gain.
 */
public enum AlertChannel {

    /** Twilio SMS to an emergency contact. */
    SMS,

    /** Twilio WhatsApp message to an emergency contact. */
    WHATSAPP,

    /** HTML email to an emergency contact, sent asynchronously. */
    EMAIL,

    /** Twilio voice call placed to the configured ambulance number. */
    AMBULANCE_CALL,

    /** Twilio voice call placed to an emergency contact (HIGH severity only). */
    CONTACT_CALL;

    /**
     * The name written to the database and read by the client.
     *
     * Spelled out rather than relying on `name()` so a constant can be renamed
     * in Java without silently changing the wire contract - the method pins the
     * string.
     */
    public String wireName() {
        return switch (this) {
            case SMS -> "SMS";
            case WHATSAPP -> "WHATSAPP";
            case EMAIL -> "EMAIL";
            case AMBULANCE_CALL -> "AMBULANCE_CALL";
            case CONTACT_CALL -> "CONTACT_CALL";
        };
    }
}
