package com.accident.alert.service;

import com.accident.alert.entity.Accident;
import com.twilio.Twilio;
import com.twilio.exception.ApiException;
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
 *
 * <h2>Three outcomes, and why they must not be confused</h2>
 *
 * A channel here can be in three states, and the app's status screen shows a
 * different thing for each:
 *
 * * <b>Disabled</b> - the credentials are missing or obviously placeholder, or
 *   the operator switched the channel off. Nothing is attempted, so the call
 *   returns {@link DeliveryOutcome#skipped}. A skipped channel is not an
 *   outage; painting it red would send a driver hunting for a fault that does
 *   not exist.
 * * <b>Rejected</b> - credentials were sent but Twilio refused them (HTTP 401 /
 *   error 20003). That is {@link DeliveryOutcome#failed}, with a message naming
 *   the actual cause, so an operator knows to fix the secrets and not the phone
 *   numbers.
 * * <b>Accepted</b> - {@link DeliveryOutcome#sent}, with the provider SID.
 *
 * <h2>The authentication failure that motivated this</h2>
 *
 * The integration run failed every Twilio call with an authentication error.
 * The cause is the credentials themselves: {@code Twilio.init} receives
 * whatever {@code TWILIO_ACCOUNT_SID} / {@code TWILIO_AUTH_TOKEN} resolve to,
 * and Twilio answered 401 to every request made with them. This class cannot
 * fix that - no code can invent a valid Account SID or Auth Token, and
 * hardcoding one would be both a secret leak and a lie about what was tested.
 *
 * <p>What it does instead:
 * <ul>
 *   <li>{@link #initTwilio} refuses to start with credentials that are missing,
 *       unresolved ({@code ${...}}) or the wrong shape, and reports every
 *       Twilio channel as <b>skipped-with-reason</b> rather than letting a live
 *       accident fail on an unexplained 401.</li>
 *   <li>{@link #attempt} checks that state before calling the provider, so a
 *       known-bad configuration costs no network round trip during an
 *       emergency.</li>
 *   <li>{@link #explain} recognises a 401 / error 20003 and says so explicitly,
 *       separately from a trial-account restriction on the recipient - two
 *       failures that need completely different fixes.</li>
 * </ul>
 */
@Slf4j
@Service
public class TwilioService {

    /** A real Twilio Account SID starts with "AC" and is 34 characters long. */
    private static final int ACCOUNT_SID_LENGTH = 34;
    private static final String ACCOUNT_SID_PREFIX = "AC";

    /** A real Auth Token is 32 characters long. */
    private static final int AUTH_TOKEN_LENGTH = 32;

    /** Twilio's error code for "authenticate": bad Account SID / Auth Token pair. */
    private static final int TWILIO_AUTH_ERROR_CODE = 20003;

    /** Twilio's codes for trial-account recipient restrictions. */
    private static final int TWILIO_UNVERIFIED_NUMBER = 21608;
    private static final int TWILIO_SANDBOX_NOT_JOINED = 21610;

    @Value("${twilio.account-sid:}")
    private String accountSid;

    @Value("${twilio.auth-token:}")
    private String authToken;

    @Value("${twilio.phone-number:}")
    private String twilioFromNumber;

    @Value("${twilio.whatsapp-number:}")
    private String twilioWhatsAppNumber;

    @Value("${whatsapp.enabled:true}")
    private boolean whatsAppEnabled;

    @Value("${ambulance.phone-number:}")
    private String ambulancePhoneNumber;

    @Value("${ambulance.enabled:true}")
    private boolean ambulanceEnabled;

    /** Whether {@link Twilio#init} was called with usable-looking credentials. */
    private boolean credentialsUsable;

    /**
     * Why the Twilio channels are unavailable, or null when they are usable.
     *
     * Set once at startup and read on every attempt, so no accident report pays
     * for a provider round trip that is certain to be rejected.
     */
    private String configurationProblem;

    /**
     * Initialise the Twilio SDK, or say plainly why it could not be.
     *
     * <p>An unusable configuration does <b>not</b> stop the application. An
     * accident must still be recorded, and a driver whose SMS credentials were
     * never provisioned is far better served by a delivery row saying "SMS was
     * not attempted because the credentials are not configured" than by a
     * service that refuses to start and tells nobody at all.
     */
    @PostConstruct
    public void initTwilio() {
        String problem = diagnoseCredentials();

        if (problem != null) {
            credentialsUsable = false;
            configurationProblem = problem;

            log.error("==============================================================");
            log.error("📵 TWILIO DISABLED — SMS, WhatsApp and phone calls will NOT be sent.");
            log.error("   Reason: {}", problem);
            log.error("   Set TWILIO_ACCOUNT_SID, TWILIO_AUTH_TOKEN and TWILIO_PHONE_NUMBER");
            log.error("   in the environment. Until then every Twilio channel reports");
            log.error("   SKIPPED on the app's delivery status screen — never SENT.");
            log.error("==============================================================");
            return;
        }

        Twilio.init(accountSid, authToken);
        credentialsUsable = true;
        configurationProblem = null;

        log.info("✅ Twilio SDK initialised. From number: {}", twilioFromNumber);
    }

    /**
     * The reason the credentials cannot be used, or null when they look usable.
     *
     * <p>Shape-checking only: this is not authentication. Only Twilio can decide
     * whether an Account SID and Auth Token belong together. What it catches is
     * the failure actually observed - an unresolved {@code ${...}} placeholder,
     * an empty value, or a truncated paste - because those are certainly wrong
     * and cost nothing to spot here. A well-shaped but revoked pair passes this
     * check and is then reported honestly as an authentication failure by
     * {@link #explain}.
     */
    private String diagnoseCredentials() {
        if (isAbsent(accountSid)) {
            return "twilio.account-sid is not set.";
        }
        if (accountSid.startsWith("${")) {
            return "twilio.account-sid was not resolved; the environment variable "
                    + "TWILIO_ACCOUNT_SID is missing.";
        }
        if (isAbsent(authToken)) {
            return "twilio.auth-token is not set.";
        }
        if (authToken.startsWith("${")) {
            return "twilio.auth-token was not resolved; the environment variable "
                    + "TWILIO_AUTH_TOKEN is missing.";
        }
        if (isAbsent(twilioFromNumber) || twilioFromNumber.startsWith("${")) {
            return "twilio.phone-number is not set, so there is no 'from' number to send with.";
        }
        if (!accountSid.startsWith(ACCOUNT_SID_PREFIX)
                || accountSid.length() != ACCOUNT_SID_LENGTH) {
            return "twilio.account-sid is malformed: a Twilio Account SID starts with '"
                    + ACCOUNT_SID_PREFIX + "' and is " + ACCOUNT_SID_LENGTH
                    + " characters long, but this one is " + accountSid.length() + ".";
        }
        if (authToken.length() != AUTH_TOKEN_LENGTH) {
            return "twilio.auth-token is malformed: a Twilio Auth Token is "
                    + AUTH_TOKEN_LENGTH + " characters long, but this one is "
                    + authToken.length() + ".";
        }
        return null;
    }

    private static boolean isAbsent(String value) {
        return value == null || value.isBlank();
    }

    // ================================================================
    //  1a. INFO SMS — Driver said "I am OK"
    //      Contacts are notified about the accident, but told driver is safe.
    // ================================================================

    /**
     * Sends the reassuring "driver is OK" SMS and reports what Twilio did.
     *
     * Returns a {@link DeliveryOutcome} rather than {@code void} so the caller
     * can record the attempt and the app can show the driver who was actually
     * told. A refusal is returned, not thrown: the dispatcher is mid-emergency
     * and still has other contacts and other channels to reach, so an exception
     * here would abandon the people who have not been messaged yet.
     */
    public DeliveryOutcome sendInfoSmsAlert(String toPhoneNumber, Accident accident) {
        return attempt("info SMS to " + toPhoneNumber,
                () -> sendSms(toPhoneNumber, buildInfoSmsMessage(accident)));
    }

    // ================================================================
    //  1b. EMERGENCY SMS — No response / driver needs help
    //      Urgent tone. Tells contacts to rush to location.
    // ================================================================

    /** Sends the urgent SMS. See {@link #sendInfoSmsAlert} for the return contract. */
    public DeliveryOutcome sendEmergencySmsAlert(String toPhoneNumber, Accident accident) {
        return attempt("emergency SMS to " + toPhoneNumber,
                () -> sendSms(toPhoneNumber, buildEmergencySmsMessage(accident)));
    }

    /** Internal helper: creates and sends the Twilio message. */
    private Message sendSms(String toPhoneNumber, String body) {
        String formattedTo = formatIndianNumber(toPhoneNumber);
        Message message = Message.creator(
                new PhoneNumber(formattedTo),
                new PhoneNumber(twilioFromNumber),
                body
        ).create();
        log.info("   Twilio SID: {} | Status: {}", message.getSid(), message.getStatus());
        return message;
    }

    /**
     * A short provider reference for a message, kept on the delivery row.
     *
     * The SID is what lets an operator match a row in the app's status screen
     * to the provider's log when a contact insists they were never told. The
     * status is added because Twilio answers {@code queued} for something it has
     * accepted but not yet delivered, and that distinction matters during an
     * incident.
     */
    private static String describe(Message message) {
        return "Twilio accepted it (SID " + message.getSid()
                + ", status " + message.getStatus() + ").";
    }

    // ================================================================
    //  1c. WHATSAPP ALERT — same content as SMS, sent over WhatsApp
    // ================================================================

    /** WhatsApp version of the "driver is OK" info message. */
    public DeliveryOutcome sendInfoWhatsAppAlert(String toPhoneNumber, Accident accident) {
        if (!whatsAppEnabled) {
            log.info("💬 WhatsApp alerts disabled in config. Skipping.");
            return DeliveryOutcome.skipped(
                    "WhatsApp alerts are switched off in the backend configuration.");
        }

        return attempt("info WhatsApp to " + toPhoneNumber,
                () -> sendWhatsApp(toPhoneNumber, buildInfoSmsMessage(accident)));
    }

    /** WhatsApp version of the urgent emergency message. */
    public DeliveryOutcome sendEmergencyWhatsAppAlert(String toPhoneNumber, Accident accident) {
        if (!whatsAppEnabled) {
            log.info("💬 WhatsApp alerts disabled in config. Skipping.");
            return DeliveryOutcome.skipped(
                    "WhatsApp alerts are switched off in the backend configuration.");
        }

        return attempt("emergency WhatsApp to " + toPhoneNumber,
                () -> sendWhatsApp(toPhoneNumber, buildEmergencySmsMessage(accident)));
    }

    /**
     * Internal helper: sends via Twilio's WhatsApp channel.
     * Both "from" and "to" numbers must be prefixed with "whatsapp:".
     * On a trial account, "to" must have already joined your WhatsApp Sandbox.
     */
    private Message sendWhatsApp(String toPhoneNumber, String body) {
        String formattedTo = "whatsapp:" + formatIndianNumber(toPhoneNumber);
        Message message = Message.creator(
                new PhoneNumber(formattedTo),
                new PhoneNumber(twilioWhatsAppNumber),
                body
        ).create();
        log.info("   Twilio WhatsApp SID: {} | Status: {}", message.getSid(), message.getStatus());
        return message;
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
    public DeliveryOutcome callAmbulance(Accident accident) {
        if (!ambulanceEnabled) {
            log.info("🚑 Ambulance call disabled in config. Skipping.");
            return DeliveryOutcome.skipped(
                    "Ambulance calling is switched off in the backend configuration.");
        }

        return attempt("ambulance call to " + ambulancePhoneNumber, () -> {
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

            return call;
        });
    }

    /**
     * Auto-call an individual emergency contact (for HIGH severity accidents).
     * Same TwiML voice message mechanism.
     */
    public DeliveryOutcome callEmergencyContact(String toPhoneNumber, Accident accident) {
        return attempt("call to " + toPhoneNumber, () -> {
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

            return call;
        });
    }

    /**
     * The number an ambulance call is placed to.
     *
     * Exposed so the dispatcher can record who was dialled on the delivery row.
     * The provider method only knows that it made a call, not which incident it
     * belongs to, and "an ambulance was called" without a number is not
     * something an operator can check against the service's own records.
     */
    public String ambulanceNumber() {
        return ambulancePhoneNumber;
    }

    // ================================================================
    //  3. ONE PLACE THAT CALLS TWILIO, ONE PLACE THAT EXPLAINS FAILURE
    // ================================================================

    /**
     * Runs one provider call, or explains why it was not made.
     *
     * <p>Every public method above goes through here, which is what makes the
     * disabled / rejected / accepted distinction impossible to forget: a channel
     * added later inherits it by construction.
     *
     * <p>The configuration is checked <em>before</em> the call. A request made
     * with unusable credentials costs a round trip and returns 401; during an
     * accident that is dead time the dispatcher cannot afford. Answering
     * {@link DeliveryOutcome#skipped} immediately leaves the other contacts and
     * channels their full chance.
     */
    private DeliveryOutcome attempt(String what, TwilioCall action) {
        if (!credentialsUsable) {
            log.warn("📵 Not attempting {}: {}", what, configurationProblem);
            return DeliveryOutcome.skipped(
                    "Twilio is not configured, so nothing was sent. " + configurationProblem);
        }

        try {
            return DeliveryOutcome.sent(describeAccepted(action.run()));
        } catch (ApiException e) {
            return DeliveryOutcome.failed(explain(e, what));
        } catch (Exception e) {
            log.error("❌ Twilio call failed for {}: {}", what, e.getMessage());
            return DeliveryOutcome.failed(
                    "The Twilio call for " + what + " threw: " + e.getMessage());
        }
    }

    /**
     * Turns a Twilio exception into a sentence an operator can act on.
     *
     * <p>The observed defect was an authentication failure reported as a generic
     * message, indistinguishable from a bad phone number or a sandbox
     * restriction. Those three need completely different fixes - check the
     * secrets, correct the recipient, or onboard the contact to the sandbox - so
     * they are separated here by Twilio's own status and error code.
     *
     * <p>No credential, and no part of one, is ever placed in this string:
     * delivery rows are readable by the driver in the app.
     */
    private String explain(ApiException e, String what) {
        int status = e.getStatusCode() == null ? 0 : e.getStatusCode();
        Integer code = e.getCode();
        String moreInfo = e.getMoreInfo();
        String details = e.getDetails() == null ? null : e.getDetails().toString();

        if (status == 401 || Integer.valueOf(TWILIO_AUTH_ERROR_CODE).equals(code)) {
            log.error("🔑 Twilio REJECTED THE CREDENTIALS while sending {}. Account SID / "
                            + "Auth Token are invalid, revoked, or belong to different accounts. "
                            + "HTTP {}, code {}, moreInfo {}, details {}, message {}",
                    what, status, code, moreInfo, details, e.getMessage());

            return "Twilio rejected the backend's credentials (HTTP " + status
                    + ", error " + code + "). The Account SID and Auth Token in the server "
                    + "configuration are invalid, expired, or do not belong together. This is "
                    + "a server configuration fault, not a problem with the recipient."
                    + reference(moreInfo);
        }

        if (Integer.valueOf(TWILIO_UNVERIFIED_NUMBER).equals(code)
                || Integer.valueOf(TWILIO_SANDBOX_NOT_JOINED).equals(code)) {
            return "Twilio refused the recipient: on a trial account only verified numbers "
                    + "and sandbox-joined WhatsApp contacts can be reached. Add this number "
                    + "in the Twilio console, or upgrade the account.";
        }

        log.error("❌ Twilio refused {} (HTTP {}, code {}): {}",
                what, status, code, e.getMessage());

        return "Twilio refused it (HTTP " + status + ", error " + code
                + "): " + e.getMessage()
                + (details == null ? "" : " (" + details + ")")
                + reference(moreInfo);
    }

    /**
     * Twilio's own reference for a refusal, ready to append to a sentence.
     *
     * <p>{@code moreInfo} is the documentation link Twilio returns alongside an
     * error code. Putting it in the operator-facing text turns "Twilio refused
     * it" into something actionable without a second round of searching.
     *
     * <p>Never contains a credential, which matters because delivery rows are
     * readable by the driver in the app.
     */
    private static String reference(String moreInfo) {
        return moreInfo == null || moreInfo.isBlank()
                ? ""
                : " Twilio's reference: " + moreInfo;
    }

    /** A provider call, whose accepted result is described uniformly. */
    @FunctionalInterface
    private interface TwilioCall {
        /** Sends the message or places the call, returning what Twilio accepted. */
        Object run();
    }

    /** A Twilio message and a Twilio call share only this much. */
    private static String describeAccepted(Object accepted) {
        if (accepted instanceof Message message) {
            return describe(message);
        }
        if (accepted instanceof Call call) {
            return "Twilio placed the call (SID " + call.getSid()
                    + ", status " + call.getStatus() + ").";
        }
        return "Twilio accepted it.";
    }

    // ================================================================
    //  4. MESSAGE BUILDERS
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
    //  5. HELPERS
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
