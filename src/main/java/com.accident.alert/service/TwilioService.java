package com.accident.alert.service;

import com.accident.alert.entity.Accident;
import com.twilio.Twilio;
import com.twilio.rest.api.v2010.account.Call;
import com.twilio.rest.api.v2010.account.Message;
import com.twilio.type.PhoneNumber;
import com.twilio.type.Twiml;
import jakarta.annotation.PostConstruct;
import lombok.extern.slf4j.Slf4j;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Service;

/**
 * Twilio Service
 *
 * Handles two critical functions:
 *   1. Send SMS alert to emergency contacts with accident info + live GPS link
 *   2. Auto-call ambulance (112 / registered number) with voice message
 *
 * Setup:
 *   1. Sign up free at https://www.twilio.com
 *   2. Get Account SID + Auth Token from https://console.twilio.com
 *   3. Get a free Twilio phone number (used as "From" number)
 *   4. Fill in application.properties → twilio.* fields
 *
 * Free Trial Limits:
 *   - Can only SMS/call verified numbers (add them in Twilio console)
 *   - Upgrade to paid plan for unrestricted calling
 */
@Slf4j
@Service
public class TwilioService {

    @Value("${twilio.account-sid}")
    private String accountSid;

    @Value("${twilio.auth-token}")
    private String authToken;

    @Value("${twilio.phone-number}")
    private String twilioFromNumber;

    @Value("${twilio.whatsapp-number}")
    private String twilioWhatsAppNumber;

    @Value("${whatsapp.enabled:true}")
    private boolean whatsAppEnabled;

    @Value("${ambulance.phone-number}")
    private String ambulancePhoneNumber;

    @Value("${ambulance.enabled:true}")
    private boolean ambulanceEnabled;

    /**
     * Initialize Twilio SDK on application startup.
     * Called automatically by Spring after @Value fields are injected.
     */
    @PostConstruct
    public void initTwilio() {
        Twilio.init(accountSid, authToken);
        log.info("✅ Twilio SDK initialized. From number: {}", twilioFromNumber);
    }

    // ================================================================
    //  1a. INFO SMS — Driver said "I am OK"
    //      Contacts are notified about the accident, but told driver is safe.
    // ================================================================

    public void sendInfoSmsAlert(String toPhoneNumber, Accident accident) {
        try {
            String smsBody = buildInfoSmsMessage(accident);
            sendSms(toPhoneNumber, smsBody);
            log.info("📱 Info SMS sent to {}", toPhoneNumber);
        } catch (Exception e) {
            log.error("❌ Failed to send info SMS to {}: {}", toPhoneNumber, e.getMessage());
        }
    }

    // ================================================================
    //  1b. EMERGENCY SMS — No response / driver needs help
    //      Urgent tone. Tells contacts to rush to location.
    // ================================================================

    public void sendEmergencySmsAlert(String toPhoneNumber, Accident accident) {
        try {
            String smsBody = buildEmergencySmsMessage(accident);
            sendSms(toPhoneNumber, smsBody);
            log.info("📱 Emergency SMS sent to {}", toPhoneNumber);
        } catch (Exception e) {
            log.error("❌ Failed to send emergency SMS to {}: {}", toPhoneNumber, e.getMessage());
        }
    }

    /** Internal helper: creates and sends the Twilio message */
    private void sendSms(String toPhoneNumber, String body) {
        String formattedTo = formatIndianNumber(toPhoneNumber);
        Message message = Message.creator(
                new PhoneNumber(formattedTo),
                new PhoneNumber(twilioFromNumber),
                body
        ).create();
        log.info("   Twilio SID: {} | Status: {}", message.getSid(), message.getStatus());
    }

    // ================================================================
    //  1c. WHATSAPP ALERT — same content as SMS, sent over WhatsApp
    // ================================================================

    /** WhatsApp version of the "driver is OK" info message. */
    public void sendInfoWhatsAppAlert(String toPhoneNumber, Accident accident) {
        if (!whatsAppEnabled) {
            log.info("💬 WhatsApp alerts disabled in config. Skipping.");
            return;
        }
        try {
            String body = buildInfoSmsMessage(accident); // same content works fine on WhatsApp
            sendWhatsApp(toPhoneNumber, body);
            log.info("💬 Info WhatsApp sent to {}", toPhoneNumber);
        } catch (Exception e) {
            log.error("❌ Failed to send info WhatsApp to {}: {}", toPhoneNumber, e.getMessage());
        }
    }

    /** WhatsApp version of the urgent emergency message. */
    public void sendEmergencyWhatsAppAlert(String toPhoneNumber, Accident accident) {
        if (!whatsAppEnabled) {
            log.info("💬 WhatsApp alerts disabled in config. Skipping.");
            return;
        }
        try {
            String body = buildEmergencySmsMessage(accident); // same content works fine on WhatsApp
            sendWhatsApp(toPhoneNumber, body);
            log.info("💬 Emergency WhatsApp sent to {}", toPhoneNumber);
        } catch (Exception e) {
            log.error("❌ Failed to send emergency WhatsApp to {}: {}", toPhoneNumber, e.getMessage());
        }
    }

    /**
     * Internal helper: sends via Twilio's WhatsApp channel.
     * Both "from" and "to" numbers must be prefixed with "whatsapp:".
     * On a trial account, "to" must have already joined your WhatsApp Sandbox.
     */
    private void sendWhatsApp(String toPhoneNumber, String body) {
        String formattedTo = "whatsapp:" + formatIndianNumber(toPhoneNumber);
        Message message = Message.creator(
                new PhoneNumber(formattedTo),
                new PhoneNumber(twilioWhatsAppNumber),
                body
        ).create();
        log.info("   Twilio WhatsApp SID: {} | Status: {}", message.getSid(), message.getStatus());
    }

    // ================================================================
    //  2. AUTO-CALL AMBULANCE (Voice Call with TwiML)
    // ================================================================

    /**
     * Automatically calls the registered ambulance number.
     * Plays a pre-recorded voice message with accident details using TwiML.
     *
     * TwiML = Twilio Markup Language (like XML, defines what the call says)
     *
     * The ambulance will hear:
     * "Emergency! A road accident has been detected.
     *  Driver name: [name]. Severity: [HIGH/MEDIUM/LOW].
     *  Location: [address]. Please respond immediately."
     */
    public void callAmbulance(Accident accident) {
        if (!ambulanceEnabled) {
            log.info("🚑 Ambulance call disabled in config. Skipping.");
            return;
        }

        try {
            String voiceMessage = buildVoiceMessage(accident);

            // TwiML: tells Twilio what to say when ambulance picks up
            String twiml = "<Response>" +
                    "<Say voice='alice' language='en-IN'>" + voiceMessage + "</Say>" +
                    "<Pause length='2'/>" +
                    "<Say voice='alice' language='en-IN'>" + voiceMessage + "</Say>" +
                    "</Response>";

            Call call = Call.creator(
                    new PhoneNumber(ambulancePhoneNumber),   // To: Ambulance
                    new PhoneNumber(twilioFromNumber),        // From: Your Twilio number
                    new Twiml(twiml)                          // What to say
            ).create();

            log.warn("🚑 AMBULANCE CALLED → {} | Call SID: {} | Status: {}",
                    ambulancePhoneNumber, call.getSid(), call.getStatus());

        } catch (Exception e) {
            log.error("❌ Failed to call ambulance: {}", e.getMessage());
        }
    }

    /**
     * Auto-call an individual emergency contact (for HIGH severity accidents).
     * Same TwiML voice message mechanism.
     */
    public void callEmergencyContact(String toPhoneNumber, Accident accident) {
        try {
            String formattedTo = formatIndianNumber(toPhoneNumber);

            String voiceMessage = buildContactVoiceMessage(accident);
            String twiml = "<Response>" +
                    "<Say voice='alice' language='en-IN'>" + voiceMessage + "</Say>" +
                    "<Pause length='1'/>" +
                    "<Say voice='alice' language='en-IN'>" + voiceMessage + "</Say>" +
                    "</Response>";

            Call call = Call.creator(
                    new PhoneNumber(formattedTo),
                    new PhoneNumber(twilioFromNumber),
                    new Twiml(twiml)
            ).create();

            log.info("📞 Called contact {} | SID: {} | Status: {}",
                    toPhoneNumber, call.getSid(), call.getStatus());

        } catch (Exception e) {
            log.error("❌ Failed to call contact {}: {}", toPhoneNumber, e.getMessage());
        }
    }

    // ================================================================
    //  3. MESSAGE BUILDERS
    // ================================================================

    /**
     * INFO SMS — sent when driver says "I am OK"
     * Tone: informative, reassuring, but still shares location.
     */
    private String buildInfoSmsMessage(Accident accident) {
        String mapsLink = buildMapsLink(accident);
        String vehicle  = nvl(accident.getDriver().getVehicleNumber(), "N/A");
        String blood    = nvl(accident.getDriver().getBloodGroup(), "Unknown");
        String address  = nvl(accident.getLocationAddress(), "Location unavailable");

        return String.format(
                "ℹ️ ACCIDENT INFO — Driver is Safe\n\n" +
                        "Driver: %s has been in a minor accident.\n" +
                        "✅ Driver confirmed they are OK.\n\n" +
                        "Phone: %s\n" +
                        "Vehicle: %s\n" +
                        "Blood Group: %s\n\n" +
                        "Severity: %s | Impact: %.1f m/s²\n" +
                        "Location: %s\n" +
                        "📍 Maps: %s\n\n" +
                        "No ambulance needed. Please check on the driver.\n" +
                        "— Smart Accident Alert System",
                accident.getDriver().getName(),
                accident.getDriver().getPhone(),
                vehicle, blood,
                accident.getSeverity(), accident.getImpactMagnitude(),
                address, mapsLink
        );
    }

    /**
     * EMERGENCY SMS — sent when driver doesn't respond or needs help.
     * Tone: urgent, immediate action required.
     */
    private String buildEmergencySmsMessage(Accident accident) {
        String mapsLink = buildMapsLink(accident);
        String vehicle  = nvl(accident.getDriver().getVehicleNumber(), "N/A");
        String blood    = nvl(accident.getDriver().getBloodGroup(), "Unknown");
        String address  = nvl(accident.getLocationAddress(), "Location unavailable");

        return String.format(
                "🚨 EMERGENCY ACCIDENT ALERT 🚨\n\n" +
                        "Driver: %s is in DANGER!\n" +
                        "❌ Driver did NOT respond. Ambulance called.\n\n" +
                        "Phone: %s\n" +
                        "Vehicle: %s\n" +
                        "Blood Group: %s\n\n" +
                        "Severity: %s | Impact: %.1f m/s²\n" +
                        "Location: %s\n" +
                        "📍 Live Location: %s\n\n" +
                        "⚠️ PLEASE RUSH TO LOCATION IMMEDIATELY!\n" +
                        "Call 112 if ambulance not yet dispatched.\n" +
                        "— Smart Accident Alert System",
                accident.getDriver().getName(),
                accident.getDriver().getPhone(),
                vehicle, blood,
                accident.getSeverity(), accident.getImpactMagnitude(),
                address, mapsLink
        );
    }

    /**
     * Build the voice message read aloud to the ambulance.
     */
    private String buildVoiceMessage(Accident accident) {
        String address = accident.getLocationAddress() != null
                ? accident.getLocationAddress() : "location unavailable";

        return String.format(
                "Emergency! Emergency! A road accident has been automatically detected. " +
                        "Driver name: %s. " +
                        "Accident severity: %s. " +
                        "Impact force: %.0f meters per second squared. " +
                        "Location: %s. " +
                        "Please send an ambulance immediately. " +
                        "I repeat. Please send an ambulance immediately.",
                accident.getDriver().getName(),
                accident.getSeverity().toString().toLowerCase(),
                accident.getImpactMagnitude(),
                address
        );
    }

    /**
     * Build the voice message for emergency contacts.
     */
    private String buildContactVoiceMessage(Accident accident) {
        return String.format(
                "This is an emergency call from Smart Accident Alert System. " +
                        "%s has been in a road accident. " +
                        "The accident severity is %s. " +
                        "Please check the SMS we sent you for the live location. " +
                        "Please respond immediately.",
                accident.getDriver().getName(),
                accident.getSeverity().toString().toLowerCase()
        );
    }

    // ================================================================
    //  4. HELPERS
    // ================================================================

    /** Build Google Maps link from accident coordinates. */
    private String buildMapsLink(Accident accident) {
        return String.format("https://maps.google.com/?q=%s,%s",
                accident.getLatitude(), accident.getLongitude());
    }

    /** Null-safe value helper. */
    private String nvl(String value, String fallback) {
        return (value != null && !value.isBlank()) ? value : fallback;
    }

    /**
     * Format a 10-digit Indian number to E.164 format (+91XXXXXXXXXX).
     * Twilio requires E.164 format for all phone numbers.
     */
    private String formatIndianNumber(String phone) {
        if (phone.startsWith("+")) return phone;
        if (phone.startsWith("91") && phone.length() == 12) return "+" + phone;
        if (phone.length() == 10) return "+91" + phone;
        return phone;
    }
}
