package com.accident.alert.service;

import com.accident.alert.entity.Accident;
import com.accident.alert.entity.Accident.AccidentSeverity;
import com.accident.alert.entity.AlertChannel;
import com.accident.alert.entity.EmergencyContact;
import com.accident.alert.repository.EmergencyContactRepository;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Service;

import java.util.List;
import java.util.function.Supplier;

/**
 * Alert Service — Emergency Dispatcher
 *
 * TWO MODES depending on driver response:
 *
 * ┌──────────────────────────────────────────────────────────────┐
 * │  MODE 1: sendInfoAlertOnly()    → Driver said "I AM OK"      │
 * │    ✅ SMS  to all contacts  (accident info)                   │
 * │    ✅ Email to all contacts (accident info)                   │
 * │    ❌ NO ambulance call                                       │
 * │    ❌ NO voice call to contacts                               │
 * ├──────────────────────────────────────────────────────────────┤
 * │  MODE 2: sendFullEmergencyAlert() → No response / Need help  │
 * │    ✅ SMS  to all contacts  (emergency)                       │
 * │    ✅ Email to all contacts (emergency)                       │
 * │    ✅ Auto-call Ambulance   (voice message)                   │
 * │    ✅ Auto-call top 2 contacts on HIGH severity               │
 * └──────────────────────────────────────────────────────────────┘
 *
 * <h2>Every attempt is checked, then recorded</h2>
 *
 * Each provider call goes through {@link #dispatch}, which does two things the
 * class did not do before Phase 8:
 *
 * * **Asks first.** If this exact contact was already successfully told about
 *   this exact accident on this exact channel, it does not call the provider
 *   again. The dispatch path can run more than once for one accident - a
 *   re-submitted request, a driver response arriving after a timeout already
 *   escalated - and before this check a second run messaged and telephoned
 *   everybody a second time.
 * * **Writes down what happened.** The outcome of every attempt lands in
 *   `alert_deliveries` through {@link AlertDeliveryTracker}, so "did anyone
 *   actually hear about this crash?" has an answer that survives the request.
 *
 * A failed or skipped attempt is written too, and is *not* treated as "already
 * told" - a transient provider outage must not permanently silence a contact.
 * Only a recorded {@code SENT} makes the next dispatch a no-op.
 *
 * Bookkeeping failure never stops an alert. {@link AlertDeliveryTracker} swallows
 * its own errors and returns null; a driver's ambulance call matters far more
 * than the log of it.
 */
@Slf4j
@Service
@RequiredArgsConstructor
public class AlertService {


    private final EmergencyContactRepository contactRepository;
    private final TwilioService twilioService;
    private final EmailAlertService emailAlertService;

    /**
     * The record of what has actually been delivered.
     *
     * Both halves of it are used: the read is the dedupe question ("has this
     * contact heard about this accident?"), the write is the status screen's
     * only source of truth.
     */
    private final AlertDeliveryTracker deliveryTracker;

    @Value("${whatsapp.contacts-count:2}")
    private int whatsAppContactsCount;

    // ================================================================
    //  MODE 1 — DRIVER IS OK → Info only, NO ambulance
    // ================================================================

    /**
     * Driver said "I am OK" — accident still happened,
     * so contacts are notified with info (SMS + Email).
     * Ambulance is NOT called.
     */
    public void sendInfoAlertOnly(Accident accident) {
        log.info("ℹ️  INFO ALERT — Driver is OK. Sending accident info to contacts (no ambulance).");
        log.info("   Accident ID: {} | Driver: {}", accident.getId(), accident.getDriver().getName());

        List<EmergencyContact> contacts = getActiveContacts(accident);
        if (contacts.isEmpty()) {
            log.warn("⚠️  No emergency contacts found for Driver ID: {}", accident.getDriver().getId());
            return;
        }

        // SMS with accident info (clearly states driver is OK)
        sendInfoSmsToAllContacts(contacts, accident);

        // Email with accident info (clearly states driver is OK)
        sendEmailToAllContacts(contacts, accident);

        // WhatsApp to top-priority contacts
        sendInfoWhatsAppToTopContacts(contacts, accident);

        log.info("✅ Info alerts dispatched for Accident ID: {}", accident.getId());
    }

    // ================================================================
    //  MODE 2 — FULL EMERGENCY → SMS + Email + Ambulance Call
    // ================================================================

    /**
     * Full emergency alert — driver did NOT respond or needs help.
     * Sends SMS + Email to all contacts AND calls the ambulance.
     */
    public void sendFullEmergencyAlert(Accident accident) {
        log.warn("==================================================");
        log.warn("🚨 FULL EMERGENCY ALERT");
        log.warn("   Accident ID : {}", accident.getId());
        log.warn("   Driver      : {}", accident.getDriver().getName());
        log.warn("   Phone       : {}", accident.getDriver().getPhone());
        log.warn("   Severity    : {}", accident.getSeverity());
        log.warn("   Impact      : {} m/s²", accident.getImpactMagnitude());
        log.warn("   GPS         : {}, {}", accident.getLatitude(), accident.getLongitude());
        log.warn("==================================================");

        List<EmergencyContact> contacts = getActiveContacts(accident);
        if (contacts.isEmpty()) {
            log.warn("⚠️  No emergency contacts for Driver ID: {}", accident.getDriver().getId());
        }

        // STEP 1: SMS emergency alert to all contacts
        sendEmergencySmsToAllContacts(contacts, accident);

        // STEP 2: Email emergency alert to contacts with email
        sendEmailToAllContacts(contacts, accident);

        // STEP 3: WhatsApp emergency alert to top-priority contacts
        sendEmergencyWhatsAppToTopContacts(contacts, accident);

        // STEP 4: Auto-call ambulance (always on full emergency)
        callAmbulance(accident);

        // STEP 5: Auto-call top 2 contacts if HIGH severity
        if (accident.getSeverity() == AccidentSeverity.HIGH) {
            callTopContacts(contacts, accident);
        }

        log.info("✅ Full emergency alerts dispatched for Accident ID: {}", accident.getId());
    }

    // ================================================================
    //  SMS SENDERS
    // ================================================================

    /**
     * SMS for when driver is OK — informs contacts about the accident
     * but reassures them the driver is safe.
     */
    private void sendInfoSmsToAllContacts(List<EmergencyContact> contacts, Accident accident) {
        log.info("📱 Sending INFO SMS to {} contact(s)...", contacts.size());
        for (EmergencyContact contact : contacts) {
            String phone = contact.getContactPhone();
            log.info("   → Info SMS to: {} ({})", contact.getContactName(), phone);

            dispatch(accident.getId(), AlertChannel.SMS, phone, describe(contact),
                    () -> twilioService.sendInfoSmsAlert(phone, accident));
        }
    }

    /**
     * SMS for full emergency — urgent tone, requests immediate help.
     */
    private void sendEmergencySmsToAllContacts(List<EmergencyContact> contacts, Accident accident) {
        log.info("📱 Sending EMERGENCY SMS to {} contact(s)...", contacts.size());
        for (EmergencyContact contact : contacts) {
            String phone = contact.getContactPhone();
            log.info("   → Emergency SMS to: {} ({})", contact.getContactName(), phone);

            dispatch(accident.getId(), AlertChannel.SMS, phone, describe(contact),
                    () -> twilioService.sendEmergencySmsAlert(phone, accident));
        }
    }

    // ================================================================
    //  WHATSAPP SENDERS — top-priority contacts only (default: 2)
    // ================================================================

    private void sendInfoWhatsAppToTopContacts(List<EmergencyContact> contacts, Accident accident) {
        log.info("💬 Sending INFO WhatsApp to top {} contact(s)...", whatsAppContactsCount);

        contacts.stream().limit(whatsAppContactsCount).forEach(contact -> {
            String phone = contact.getContactPhone();
            log.info("   → Info WhatsApp to: {} ({})", contact.getContactName(), phone);

            dispatch(accident.getId(), AlertChannel.WHATSAPP, phone, describe(contact),
                    () -> twilioService.sendInfoWhatsAppAlert(phone, accident));
        });
    }

    private void sendEmergencyWhatsAppToTopContacts(List<EmergencyContact> contacts, Accident accident) {
        log.info("💬 Sending EMERGENCY WhatsApp to top {} contact(s)...", whatsAppContactsCount);

        contacts.stream().limit(whatsAppContactsCount).forEach(contact -> {
            String phone = contact.getContactPhone();
            log.info("   → Emergency WhatsApp to: {} ({})", contact.getContactName(), phone);

            dispatch(accident.getId(), AlertChannel.WHATSAPP, phone, describe(contact),
                    () -> twilioService.sendEmergencyWhatsAppAlert(phone, accident));
        });
    }

    // ================================================================
    //  EMAIL SENDER (shared — email service handles tone internally)
    // ================================================================

    /**
     * Emails every contact that has an address.
     *
     * The recording for this channel happens inside `EmailAlertService`, because
     * the send is asynchronous: this method hands the work off and returns long
     * before the mail server answers, so it cannot record a result it never
     * sees. It still performs the dedupe check here, because that is what stops
     * a repeated dispatch from queueing a second email at all.
     *
     * A contact with no address is skipped without a delivery row: there is no
     * recipient to key one on, and "no email address" is visible on the contact
     * itself rather than being a fact about this accident.
     */
    private void sendEmailToAllContacts(List<EmergencyContact> contacts, Accident accident) {
        Long accidentId = accident.getId();
        long count = contacts.stream()
                .filter(c -> c.getContactEmail() != null && !c.getContactEmail().isBlank())
                .count();
        log.info("📧 Sending email to {} contact(s)...", count);

        for (EmergencyContact contact : contacts) {
            String email = contact.getContactEmail();
            if (email == null || email.isBlank()) {
                continue;
            }

            if (deliveryTracker.hasBeenSent(accidentId, AlertChannel.EMAIL, email)) {
                log.info("   ↩️ Email to {} ({}) already sent for this accident - not sending again.",
                        contact.getContactName(), email);
                continue;
            }

            log.info("   → Email to: {} ({})", contact.getContactName(), email);
            emailAlertService.sendEmailAlertAndRecord(accidentId, contact, accident); // @Async background
        }
    }

    // ================================================================
    //  AMBULANCE + CONTACT CALLS
    // ================================================================

    /**
     * Calls the configured ambulance number.
     *
     * Recorded like any other channel, under {@link AlertChannel#AMBULANCE_CALL}
     * keyed on the number dialled. This is the one delivery row a driver is most
     * likely to go looking for, and before Phase 8 the only trace of it was a
     * log line on the server.
     */
    private void callAmbulance(Accident accident) {
        log.warn("🚑 Auto-calling ambulance number...");

        String number = twilioService.ambulanceNumber();
        dispatch(accident.getId(), AlertChannel.AMBULANCE_CALL, number, "the ambulance line",
                () -> twilioService.callAmbulance(accident));
    }

    private void callTopContacts(List<EmergencyContact> contacts, Accident accident) {
        log.warn("📞 HIGH severity — calling top 2 emergency contacts...");

        contacts.stream().limit(2).forEach(contact -> {
            String phone = contact.getContactPhone();
            log.info("   → Calling: {} ({})", contact.getContactName(), phone);

            dispatch(accident.getId(), AlertChannel.CONTACT_CALL, phone, describe(contact),
                    () -> twilioService.callEmergencyContact(phone, accident));
        });
    }

    // ================================================================
    //  DEDUPE + RECORDING
    // ================================================================

    /**
     * Runs one channel attempt, unless this recipient already succeeded on it,
     * and records the outcome.
     *
     * The order matters and is the whole point: ask the tracker first, so a
     * repeat dispatch is refused *before* a provider is called and before an
     * ambulance phone rings twice. The database's unique constraint on
     * (accident, channel, recipient) is the backstop for two threads that ask
     * the same question in the same instant.
     *
     * [label] is only for the log - the row stores the address, the operator
     * reads the name.
     */
    private void dispatch(
            Long accidentId,
            AlertChannel channel,
            String recipient,
            String label,
            Supplier<DeliveryOutcome> attempt
    ) {
        if (recipient == null || recipient.isBlank()) {
            log.warn("⚠️  Cannot send {} to {}: no address for this channel.", channel, label);
            return;
        }

        if (deliveryTracker.hasBeenSent(accidentId, channel, recipient)) {
            log.info("   ↩️ {} to {} already succeeded for accident {} - not sending again.",
                    channel, label, accidentId);
            return;
        }

        DeliveryOutcome outcome = attempt.get();
        deliveryTracker.recordAttempt(accidentId, channel, recipient, outcome);
    }

    /** A contact as the log should name them: name plus relationship, when known. */
    private static String describe(EmergencyContact contact) {
        String name = contact.getContactName();
        String relationship = contact.getRelationship();

        if (name == null || name.isBlank()) {
            return relationship == null || relationship.isBlank()
                    ? "an unnamed contact"
                    : "the contact's " + relationship;
        }

        return relationship == null || relationship.isBlank()
                ? name
                : name + " (" + relationship + ")";
    }

    // ================================================================
    //  HELPER
    // ================================================================

    private List<EmergencyContact> getActiveContacts(Accident accident) {
        return contactRepository
                .findByDriverIdAndIsActiveTrueOrderByPriorityAsc(accident.getDriver().getId());
    }
}
